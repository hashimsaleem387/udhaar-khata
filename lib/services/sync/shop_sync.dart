import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../data/data_changes.dart';
import '../../data/sync_store.dart';
import '../../firebase_options.dart';

/// A person in the shop (you, your brother...).
class ShopMember {
  final String uid;
  final String name;
  final String? email;
  final String role; // 'owner' or 'member'

  const ShopMember({
    required this.uid,
    required this.name,
    this.email,
    this.role = 'member',
  });

  Map<String, Object?> toJson() => {
    'uid': uid,
    'name': name,
    'email': email,
    'role': role,
  };

  factory ShopMember.fromJson(Map<String, dynamic> json) => ShopMember(
    uid: json['uid'] as String,
    name: (json['name'] as String?) ?? 'Someone',
    email: json['email'] as String?,
    role: (json['role'] as String?) ?? 'member',
  );
}

/// How far the sync has got, for the little cloud icon.
enum SyncStatus {
  /// Sync is not set up on this phone (no shop).
  off,

  /// Changes are saved on the phone and waiting for internet.
  pending,

  /// Everything on this phone is also in the cloud.
  synced,

  /// Something went wrong (e.g. the shop was not found).
  error,
}

/// Sign-in, the shared shop, and live sync with the other phones.
///
/// Every screen keeps reading the phone's own database (fast, works
/// offline). This class only:
///   * sends this phone's changes to Firestore (Firestore keeps them on
///     the phone until there is internet, even if the app is closed),
///   * listens for the other phone's changes and writes them in.
class ShopSync extends ChangeNotifier {
  ShopSync._();

  static final ShopSync instance = ShopSync._();

  final SyncStore _store = SyncStore.instance;

  /// Firebase is only set up for Android (not the web/desktop builds).
  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool _ready = false;
  bool get isReady => _ready;

  User? get user => _ready ? FirebaseAuth.instance.currentUser : null;
  bool get isSignedIn => user != null;

  String? _shopId;
  String? get shopId => _shopId;
  bool get inShop => _shopId != null && isSignedIn;

  String? _shopName;
  String? get shopName => _shopName;

  String? _joinCode;
  String? get joinCode => _joinCode;

  Map<String, ShopMember> _members = {};
  List<ShopMember> get members => _members.values.toList();

  SyncStatus _status = SyncStatus.off;
  SyncStatus get status => _status;

  DateTime? _lastSyncedAt;
  DateTime? get lastSyncedAt => _lastSyncedAt;

  String? _lastError;
  String? get lastError => _lastError;

  final List<StreamSubscription<Object?>> _subscriptions = [];
  Timer? _flushTimer;

  /// Only one sync job runs at a time (send OR receive), so a change
  /// from this phone and one from the other phone never get mixed up.
  Future<void> _queue = Future.value();
  Future<T> _locked<T>(Future<T> Function() job) {
    final Future<T> result = _queue.then((_) => job());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  FirebaseFirestore get _fs => FirebaseFirestore.instance;
  DocumentReference<Map<String, dynamic>> get _shopRef =>
      _fs.collection('shops').doc(_shopId);

  // --------------------------------------------------------------- start

  /// Starts Firebase (works offline) and, if this phone is already in a
  /// shop, starts syncing. Safe to call when Firebase is not set up: the
  /// app then simply works on its own, like before.
  Future<void> start() async {
    // Even without a shop, waiting changes become entry history.
    DataChanges.instance.addListener(_scheduleFlush);
    unawaited(flushNow());
    if (!isSupported) return;
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      // Keep a full copy on the phone, so the app works for hours (or
      // days) without internet.
      _fs.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );
      _ready = true;
    } catch (error) {
      debugPrint('Firebase not available: $error');
      return;
    }

    _shopId = await _store.meta('shopId');
    _shopName = await _store.meta('shopName');
    _joinCode = await _store.meta('joinCode');
    _members = _decodeMembers(await _store.meta('members'));
    await _store.setActor(user?.uid);
    if (inShop) await _startListening();
    notifyListeners();
  }

  // ------------------------------------------------------------- sign in

  bool _googleReady = false;

  /// Opens the Google account picker. Returns false if cancelled.
  Future<bool> signIn() async {
    _requireReady();
    final GoogleSignIn google = GoogleSignIn.instance;
    if (!_googleReady) {
      await google.initialize();
      _googleReady = true;
    }
    final GoogleSignInAccount account;
    try {
      account = await google.authenticate();
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return false;
      rethrow;
    }
    final String? idToken = account.authentication.idToken;
    await FirebaseAuth.instance.signInWithCredential(
      GoogleAuthProvider.credential(idToken: idToken),
    );
    await _store.setActor(user?.uid);

    // Signed in before on another phone / before reinstalling? Rejoin
    // the same shop automatically.
    try {
      final DocumentSnapshot<Map<String, dynamic>> me = await _fs
          .collection('users')
          .doc(user!.uid)
          .get()
          .timeout(const Duration(seconds: 15));
      final String? shopId = me.data()?['shopId'] as String?;
      if (shopId != null) await _rejoin(shopId);
    } catch (error) {
      debugPrint('Could not look up an earlier shop: $error');
    }
    notifyListeners();
    return true;
  }

  Future<void> _rejoin(String shopId) async {
    final DocumentSnapshot<Map<String, dynamic>> member = await _fs
        .collection('shops')
        .doc(shopId)
        .collection('members')
        .doc(user!.uid)
        .get();
    if (!member.exists) return;
    final DocumentSnapshot<Map<String, dynamic>> shop = await _fs
        .collection('shops')
        .doc(shopId)
        .get();
    await _enterShop(
      shopId,
      name: shop.data()?['name'] as String?,
      code: shop.data()?['joinCode'] as String?,
      uploadLocal: true,
    );
  }

  /// The name shown for this person ("added by Bhai"). Defaults to the
  /// first word of their Google name.
  String get _defaultName {
    final String full = user?.displayName?.trim() ?? '';
    return full.isEmpty ? 'Me' : full.split(RegExp(r'\s+')).first;
  }

  // ---------------------------------------------------- create / join

  /// Makes a new shared shop with this phone's khata in it. Needs
  /// internet (to get a join code nobody else has).
  Future<void> createShop(String name) async {
    _requireReady();
    final User me = user!;
    final String shopId = _fs.collection('shops').doc().id;
    final String code = _newJoinCode();
    final WriteBatch batch = _fs.batch();
    batch.set(_fs.collection('shops').doc(shopId), {
      'name': name,
      'ownerUid': me.uid,
      'joinCode': code,
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch.set(
      _fs.collection('shops').doc(shopId).collection('members').doc(me.uid),
      {
        'name': _defaultName,
        'email': me.email,
        'role': 'owner',
        'joinCode': code,
        'joinedAt': FieldValue.serverTimestamp(),
      },
    );
    batch.set(_fs.collection('joinCodes').doc(code), {'shopId': shopId});
    batch.set(_fs.collection('users').doc(me.uid), {'shopId': shopId});
    await batch.commit().timeout(const Duration(seconds: 20));
    await _enterShop(shopId, name: name, code: code, uploadLocal: true);
  }

  /// Joins your brother's shop with the code shown on his phone.
  /// `keepLocal` = also add this phone's own customers to the shop;
  /// otherwise this phone's khata is replaced by the shop's.
  Future<void> joinShop(String rawCode, {required bool keepLocal}) async {
    _requireReady();
    final User me = user!;
    final String code = rawCode.trim().toUpperCase();
    final DocumentSnapshot<Map<String, dynamic>> codeDoc = await _fs
        .collection('joinCodes')
        .doc(code)
        .get()
        .timeout(const Duration(seconds: 20));
    final String? shopId = codeDoc.data()?['shopId'] as String?;
    if (shopId == null) {
      throw const ShopSyncException(
        'No shop has this code. Check the code on the other phone.',
      );
    }
    final WriteBatch batch = _fs.batch();
    batch.set(
      _fs.collection('shops').doc(shopId).collection('members').doc(me.uid),
      {
        'name': _defaultName,
        'email': me.email,
        'role': 'member',
        'joinCode': code,
        'joinedAt': FieldValue.serverTimestamp(),
      },
    );
    batch.set(_fs.collection('users').doc(me.uid), {'shopId': shopId});
    await batch.commit().timeout(const Duration(seconds: 20));

    final DocumentSnapshot<Map<String, dynamic>> shop = await _fs
        .collection('shops')
        .doc(shopId)
        .get();
    if (!keepLocal) await _store.clearSharedData();
    await _enterShop(
      shopId,
      name: shop.data()?['name'] as String?,
      code: code,
      uploadLocal: keepLocal,
    );
  }

  Future<void> _enterShop(
    String shopId, {
    String? name,
    String? code,
    required bool uploadLocal,
  }) async {
    _shopId = shopId;
    _shopName = name;
    _joinCode = code;
    await _store.setMeta('shopId', shopId);
    await _store.setMeta('shopName', name);
    await _store.setMeta('joinCode', code);
    if (uploadLocal) {
      await _locked(() async {
        _push(await _store.everythingForUpload(user!.uid));
      });
    }
    await _startListening();
    notifyListeners();
  }

  /// Changes how your name is shown to the others ("Bhai", "Hashim").
  Future<void> rename(String name) async {
    if (!inShop) return;
    final String trimmed = name.trim();
    if (trimmed.isEmpty) return;
    // Not awaited: works offline, sent when the internet is back.
    unawaited(
      _shopRef.collection('members').doc(user!.uid).update({'name': trimmed}),
    );
    final ShopMember? old = _members[user!.uid];
    _members[user!.uid] = ShopMember(
      uid: user!.uid,
      name: trimmed,
      email: old?.email,
      role: old?.role ?? 'member',
    );
    notifyListeners();
  }

  /// Stops syncing and signs out. The khata stays on this phone.
  Future<void> signOut() async {
    await _stopListening();
    _shopId = null;
    _shopName = null;
    _joinCode = null;
    _members = {};
    _status = SyncStatus.off;
    for (final String key in [
      'shopId',
      'shopName',
      'joinCode',
      'members',
      'cursor.customers',
      'cursor.entryVersions',
      'cursor.promises',
    ]) {
      await _store.setMeta(key, null);
    }
    await _store.setActor(null);
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
    await FirebaseAuth.instance.signOut();
    notifyListeners();
  }

  // ------------------------------------------------------------- names

  /// "you", the member's name ("Bhai"), or null if unknown.
  String? nameFor(String? uid) {
    if (uid == null) return null;
    if (uid == user?.uid) return 'you';
    return _members[uid]?.name;
  }

  String? get myName => user == null ? null : _members[user!.uid]?.name;

  // ---------------------------------------------------------- sending

  /// After every change on this phone: wait a moment (many quick changes
  /// are sent together), then send.
  void _scheduleFlush() {
    _flushTimer?.cancel();
    _flushTimer = Timer(const Duration(milliseconds: 300), flushNow);
  }

  /// Sends this phone's waiting changes now.
  Future<void> flushNow() => _locked(() async {
    try {
      final List<CloudWrite> writes = await _store.drainOutbox(
        inShop: inShop,
      );
      if (writes.isNotEmpty) _push(writes);
    } catch (error) {
      debugPrint('Sync: could not send changes: $error');
    }
  });

  /// Hands the writes to Firestore. Firestore saves them on the phone at
  /// once and sends them when there is internet, so this never waits.
  void _push(List<CloudWrite> writes) {
    if (!inShop || writes.isEmpty) return;
    for (int start = 0; start < writes.length; start += 400) {
      final WriteBatch batch = _fs.batch();
      for (final CloudWrite write in writes.skip(start).take(400)) {
        final DocumentReference<Map<String, dynamic>> ref = _shopRef
            .collection(write.collection)
            .doc(write.id);
        final Map<String, Object?> data = {
          ...write.data,
          'server_at': FieldValue.serverTimestamp(),
        };
        batch.set(ref, data, SetOptions(merge: write.merge));
      }
      batch.commit().catchError((Object error) {
        _lastError = '$error';
        _status = SyncStatus.error;
        notifyListeners();
      });
    }
    _status = SyncStatus.pending;
    notifyListeners();
    _watchPending();
  }

  bool _watching = false;

  /// Turns the cloud icon to "synced" once Firestore has sent everything.
  void _watchPending() {
    if (_watching) return;
    _watching = true;
    _fs.waitForPendingWrites().then((_) {
      _watching = false;
      if (_status == SyncStatus.pending) _status = SyncStatus.synced;
      _lastSyncedAt = DateTime.now();
      notifyListeners();
    }, onError: (_) => _watching = false);
  }

  // -------------------------------------------------------- receiving

  Future<void> _startListening() async {
    await _stopListening();
    if (!inShop) return;
    _status = SyncStatus.pending;
    _watchPending();

    _subscriptions.add(
      _shopRef.collection('members').snapshots().listen((snap) {
        _members = {
          for (final doc in snap.docs)
            doc.id: ShopMember(
              uid: doc.id,
              name: (doc.data()['name'] as String?) ?? 'Someone',
              email: doc.data()['email'] as String?,
              role: (doc.data()['role'] as String?) ?? 'member',
            ),
        };
        unawaited(
          _store.setMeta(
            'members',
            jsonEncode([for (final m in _members.values) m.toJson()]),
          ),
        );
        notifyListeners();
      }, onError: _onListenError),
    );
    _subscriptions.add(
      _shopRef.snapshots().listen((snap) {
        _shopName = snap.data()?['name'] as String? ?? _shopName;
        _joinCode = snap.data()?['joinCode'] as String? ?? _joinCode;
        notifyListeners();
      }, onError: _onListenError),
    );

    for (final String collection in [
      CloudCollections.customers,
      CloudCollections.promises,
      CloudCollections.entryVersions,
    ]) {
      final int cursor =
          int.tryParse(await _store.meta('cursor.$collection') ?? '') ?? 0;
      _subscriptions.add(
        _shopRef
            .collection(collection)
            .where(
              'server_at',
              isGreaterThanOrEqualTo: Timestamp.fromMillisecondsSinceEpoch(
                cursor,
              ),
            )
            .snapshots()
            .listen(
              (snap) => _onSnapshot(collection, snap),
              onError: _onListenError,
            ),
      );
    }
  }

  void _onListenError(Object error) {
    debugPrint('Sync listen error: $error');
    _lastError = '$error';
    _status = SyncStatus.error;
    notifyListeners();
  }

  Future<void> _stopListening() async {
    for (final StreamSubscription<Object?> s in _subscriptions) {
      await s.cancel();
    }
    _subscriptions.clear();
  }

  Future<void> _onSnapshot(
    String collection,
    QuerySnapshot<Map<String, dynamic>> snap,
  ) async {
    final List<(String, Map<String, Object?>, int)> docs = [];
    for (final DocumentChange<Map<String, dynamic>> change in snap.docChanges) {
      if (change.type == DocumentChangeType.removed) continue;
      final DocumentSnapshot<Map<String, dynamic>> doc = change.doc;
      // This phone's own change, not yet in the cloud: already here.
      if (doc.metadata.hasPendingWrites) continue;
      final Map<String, dynamic>? data = doc.data();
      if (data == null) continue;
      final Object? serverAt = data['server_at'];
      docs.add((
        doc.id,
        data,
        serverAt is Timestamp ? serverAt.millisecondsSinceEpoch : 0,
      ));
    }
    if (docs.isEmpty) return;

    await _locked(() async {
      try {
        // Send this phone's own waiting changes first.
        final List<CloudWrite> mine = await _store.drainOutbox(inShop: true);
        _push(mine);

        ApplyResult result = await _apply(collection, docs);
        if (result.missingCustomers.isNotEmpty) {
          // An entry arrived before its customer: fetch the customer.
          await _fetchCustomers(result.missingCustomers);
          result = await _apply(collection, docs);
        }

        // Remember how far we got, so next time only newer changes are
        // read (saves internet and Firebase reads). Never move past a
        // document that still couldn't be saved.
        int cursor = 0;
        for (final (_, _, int at) in docs) {
          cursor = max(cursor, at);
        }
        for (final (_, Map<String, Object?> data, int at) in docs) {
          final Object? customerUid = data['customer_uid'];
          if (result.missingCustomers.contains(customerUid)) {
            cursor = min(cursor, at);
          }
        }
        final int old =
            int.tryParse(await _store.meta('cursor.$collection') ?? '') ?? 0;
        if (cursor > old) {
          await _store.setMeta('cursor.$collection', '$cursor');
        }
        if (result.changedCustomers.isNotEmpty) DataChanges.instance.notify();
        _lastSyncedAt = DateTime.now();
        if (_status != SyncStatus.pending) _status = SyncStatus.synced;
        notifyListeners();
      } catch (error) {
        debugPrint('Sync: could not save changes from the cloud: $error');
      }
    });
  }

  Future<ApplyResult> _apply(
    String collection,
    List<(String, Map<String, Object?>, int)> docs,
  ) {
    final List<(String, Map<String, Object?>)> items = [
      for (final (String id, Map<String, Object?> data, _) in docs) (id, data),
    ];
    switch (collection) {
      case CloudCollections.customers:
        return _store.applyBatch(customers: items);
      case CloudCollections.promises:
        return _store.applyBatch(promises: items);
      default:
        return _store.applyBatch(versions: items);
    }
  }

  Future<void> _fetchCustomers(Set<String> uids) async {
    final List<(String, Map<String, Object?>)> found = [];
    for (final String uid in uids) {
      try {
        final DocumentSnapshot<Map<String, dynamic>> doc = await _shopRef
            .collection(CloudCollections.customers)
            .doc(uid)
            .get();
        final Map<String, dynamic>? data = doc.data();
        if (data != null) found.add((uid, data));
      } catch (error) {
        debugPrint('Sync: customer $uid not available yet: $error');
      }
    }
    if (found.isNotEmpty) await _store.applyBatch(customers: found);
  }

  // ------------------------------------------------------------ helpers

  void _requireReady() {
    if (!_ready) {
      throw const ShopSyncException(
        'Sync is not available on this phone yet.',
      );
    }
  }

  /// A 6-letter code without look-alike letters (no 0/O, 1/I/L).
  String _newJoinCode() {
    const String letters = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    final Random random = Random.secure();
    return List.generate(6, (_) => letters[random.nextInt(letters.length)])
        .join();
  }

  Map<String, ShopMember> _decodeMembers(String? json) {
    if (json == null) return {};
    try {
      return {
        for (final Object? item in jsonDecode(json) as List)
          (item as Map<String, dynamic>)['uid'] as String: ShopMember.fromJson(
            item,
          ),
      };
    } catch (_) {
      return {};
    }
  }
}

/// A problem to show the user in plain words.
class ShopSyncException implements Exception {
  final String message;
  const ShopSyncException(this.message);

  @override
  String toString() => message;
}
