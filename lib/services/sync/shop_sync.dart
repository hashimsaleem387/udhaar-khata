import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../data/backup_repository.dart';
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

  bool get isOwner => role == 'owner';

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

/// Someone who asked to join the shop (only the owner sees these).
class JoinRequest {
  final String uid;
  final String name;
  final String? email;

  const JoinRequest({required this.uid, required this.name, this.email});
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

/// Sign-in, the shared shop, and live sync with the other phone.
///
/// Every screen keeps reading the phone's own database (fast, works
/// offline). This class only:
///   * sends this phone's changes to Firestore (Firestore keeps them on
///     the phone until there is internet, even if the app is closed),
///   * listens for the other phone's changes and writes them in.
///
/// Nothing is marked "sent" until the cloud has confirmed it. If the app
/// is closed half-way, the rest is sent at the next start. Every
/// document has a fixed id, so sending one twice never makes a copy.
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

  String? _ownerUid;

  /// Is this phone's person the owner of the shop?
  bool get isOwner => inShop && _ownerUid != null && _ownerUid == user?.uid;

  Map<String, ShopMember> _members = {};
  List<ShopMember> get members => _members.values.toList();

  /// Every name ever seen in the shop, so old entries still show who
  /// made them after someone was removed.
  Map<String, String> _knownNames = {};

  List<JoinRequest> _joinRequests = [];

  /// People waiting for the owner to let them in.
  List<JoinRequest> get joinRequests => List.unmodifiable(_joinRequests);

  /// Asked to join a shop and waiting for the owner (shop id), or null.
  String? _pendingShopId;
  bool get waitingForApproval => _pendingShopId != null;

  SyncStatus _status = SyncStatus.off;
  SyncStatus get status => _status;

  DateTime? _lastSyncedAt;
  DateTime? get lastSyncedAt => _lastSyncedAt;

  String? _lastError;
  String? get lastError => _lastError;

  /// A message for the person (e.g. "the owner said no"), shown once.
  String? _notice;
  String? takeNotice() {
    final String? notice = _notice;
    _notice = null;
    return notice;
  }

  /// How many changes are sent but not yet confirmed by the cloud.
  int _waiting = 0;

  /// How many changes on this phone the cloud has not confirmed yet
  /// (counted from the phone's database, so it survives a restart).
  int _unsent = 0;
  int get waitingCount => max(_waiting, _unsent);

  /// The small status in simple words: "Saved on phone", "3 changes
  /// waiting", "Synced", or the problem.
  String get statusText {
    if (!inShop) return 'Saved on phone';
    if (_status == SyncStatus.error) return friendlyProblem(_lastError);
    final int n = waitingCount;
    if (n > 0) return '$n ${n == 1 ? 'change' : 'changes'} waiting';
    return 'Synced';
  }

  /// A sync problem in words a shopkeeper understands.
  static String friendlyProblem(String? error) {
    final String text = error ?? '';
    if (text.contains('permission-denied')) {
      return 'Not allowed: this phone may no longer be in the shop';
    }
    if (text.contains('unavailable') || text.contains('network')) {
      return 'No internet: changes are safe on the phone';
    }
    if (text.contains('unauthenticated')) return 'Please sign in again';
    if (text.contains('resource-exhausted')) {
      return 'Too many changes today: they will be sent tomorrow';
    }
    return 'Sync problem: changes are safe on the phone';
  }

  Timer? _countTimer;

  /// Recounts the waiting changes (a moment later, so many quick changes
  /// only count once).
  void _recount() {
    _countTimer?.cancel();
    _countTimer = Timer(const Duration(milliseconds: 500), () async {
      try {
        _unsent = inShop ? await _store.unsentCount(user?.uid) : 0;
        notifyListeners();
      } catch (error) {
        debugPrint('Sync: could not count waiting changes: $error');
      }
    });
  }

  AppLifecycleListener? _lifecycle;

  final List<StreamSubscription<Object?>> _subscriptions = [];
  StreamSubscription<Object?>? _requestsSub;
  StreamSubscription<Object?>? _myRequestSub;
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
  DocumentReference<Map<String, dynamic>> _shop(String id) =>
      _fs.collection('shops').doc(id);
  DocumentReference<Map<String, dynamic>> get _shopRef => _shop(_shopId!);

  // --------------------------------------------------------------- start

  /// Starts Firebase (works offline) and, if this phone is already in a
  /// shop, starts syncing. Safe to call when Firebase is not set up: the
  /// app then simply works on its own, like before.
  Future<void> start() async {
    // Even without a shop, waiting changes become entry history.
    DataChanges.instance.addListener(_scheduleFlush);
    DataChanges.instance.addListener(_recount);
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
    _ownerUid = await _store.meta('ownerUid');
    _members = _decodeMembers(await _store.meta('members'));
    _knownNames = _decodeNames(await _store.meta('knownNames'));
    _pendingShopId = await _store.meta('pendingShopId');
    await _store.setActor(user?.uid);
    // Back to the app (e.g. after the internet came back): send anything
    // still waiting.
    _lifecycle ??= AppLifecycleListener(
      onResume: () {
        if (inShop && _waiting == 0) unawaited(_resendUnconfirmed());
      },
    );
    if (inShop) {
      await _startListening();
      // Anything not confirmed last time (app closed while sending):
      // send it again now.
      unawaited(_resendUnconfirmed());
      _recount();
    } else if (isSignedIn && _pendingShopId != null) {
      _listenForApproval(_pendingShopId!);
    }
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

  /// Goes back into a shop this person is already a member of.
  /// Returns false if they are not (or no longer) a member.
  Future<bool> _rejoin(String shopId) async {
    try {
      final DocumentSnapshot<Map<String, dynamic>> member = await _shop(
        shopId,
      ).collection('members').doc(user!.uid).get();
      if (!member.exists) return false;
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') return false;
      rethrow;
    }
    final DocumentSnapshot<Map<String, dynamic>> shop = await _shop(
      shopId,
    ).get();
    await _enterShop(
      shopId,
      name: shop.data()?['name'] as String?,
      code: shop.data()?['joinCode'] as String?,
      ownerUid: shop.data()?['ownerUid'] as String?,
      uploadLocal: true,
    );
    return true;
  }

  /// The name shown for this person ("added by Bhai"). Defaults to the
  /// first word of their Google name.
  String get _defaultName {
    final String full = user?.displayName?.trim() ?? '';
    return full.isEmpty ? 'Me' : full.split(RegExp(r'\s+')).first;
  }

  // ---------------------------------------------------- create / join

  /// Makes a new shared shop with this phone's khata in it. Needs
  /// internet (to get a join code nobody else has). A full backup is
  /// saved on the phone before anything is uploaded.
  Future<void> createShop(String name) async {
    _requireReady();
    final User me = user!;
    final String shopId = _fs.collection('shops').doc().id;
    await _backupBeforeUpload();
    // A code that is already taken makes the whole step fail: then try
    // again with a new code.
    for (int attempt = 0; ; attempt++) {
      final String code = _newJoinCode();
      final WriteBatch batch = _fs.batch();
      batch.set(_shop(shopId), {
        'name': name,
        'ownerUid': me.uid,
        'joinCode': code,
        'createdAt': FieldValue.serverTimestamp(),
      });
      batch.set(_shop(shopId).collection('members').doc(me.uid), {
        'name': _defaultName,
        'email': me.email,
        'role': 'owner',
        'joinedAt': FieldValue.serverTimestamp(),
        'addedBy': me.uid,
      });
      batch.set(_fs.collection('joinCodes').doc(code), {'shopId': shopId});
      batch.set(_fs.collection('users').doc(me.uid), {'shopId': shopId});
      try {
        await batch.commit().timeout(const Duration(seconds: 20));
      } on FirebaseException catch (error) {
        if (error.code == 'permission-denied' && attempt < 3) continue;
        rethrow;
      }
      await _enterShop(
        shopId,
        name: name,
        code: code,
        ownerUid: me.uid,
        uploadLocal: true,
      );
      return;
    }
  }

  /// Asks to join your brother's shop with the code shown on his phone.
  /// His phone must then press "Allow". `keepLocal` = also add this
  /// phone's own customers to the shop; otherwise this phone shows only
  /// the shop's khata (a backup of this phone's data is saved first).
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
    // Already a member (e.g. after reinstalling)? Then go straight in.
    await _store.setMeta('pendingKeepLocal', keepLocal ? '1' : '0');
    if (await _rejoin(shopId)) return;

    await _shop(shopId)
        .collection('joinRequests')
        .doc(me.uid)
        .set({
          'name': _defaultName,
          'email': me.email,
          'joinCode': code,
          'status': 'waiting',
          'at': FieldValue.serverTimestamp(),
        })
        .timeout(const Duration(seconds: 20));
    _pendingShopId = shopId;
    await _store.setMeta('pendingShopId', shopId);
    _listenForApproval(shopId);
    notifyListeners();
  }

  /// Stops waiting for the owner.
  Future<void> cancelJoin() async {
    await _myRequestSub?.cancel();
    _myRequestSub = null;
    _pendingShopId = null;
    await _store.setMeta('pendingShopId', null);
    notifyListeners();
  }

  /// Waits (even across app restarts) for the owner's answer.
  void _listenForApproval(String shopId) {
    _myRequestSub?.cancel();
    _myRequestSub = _shop(shopId)
        .collection('joinRequests')
        .doc(user!.uid)
        .snapshots()
        .listen((snap) {
          final Object? status = snap.data()?['status'];
          if (status == 'approved') {
            unawaited(_finishJoin(shopId));
          } else if (status == 'refused') {
            _notice = 'The owner did not allow this phone to join.';
            unawaited(cancelJoin());
          }
        }, onError: (Object error) => debugPrint('Join request: $error'));
  }

  bool _finishing = false;

  Future<void> _finishJoin(String shopId) async {
    if (_finishing || inShop) return;
    _finishing = true;
    try {
      await _myRequestSub?.cancel();
      _myRequestSub = null;
      final bool keepLocal = await _store.meta('pendingKeepLocal') == '1';
      await _fs.collection('users').doc(user!.uid).set({'shopId': shopId});
      final DocumentSnapshot<Map<String, dynamic>> shop = await _shop(
        shopId,
      ).get();
      await _backupBeforeUpload();
      if (!keepLocal) await _store.clearSharedData();
      _pendingShopId = null;
      await _store.setMeta('pendingShopId', null);
      await _enterShop(
        shopId,
        name: shop.data()?['name'] as String?,
        code: shop.data()?['joinCode'] as String?,
        ownerUid: shop.data()?['ownerUid'] as String?,
        uploadLocal: keepLocal,
      );
      _notice = 'You are in! This phone now shares the khata.';
    } catch (error) {
      debugPrint('Could not finish joining: $error');
      _lastError = '$error';
    } finally {
      _finishing = false;
      notifyListeners();
    }
  }

  Future<void> _enterShop(
    String shopId, {
    String? name,
    String? code,
    String? ownerUid,
    required bool uploadLocal,
  }) async {
    _shopId = shopId;
    _shopName = name;
    _joinCode = code;
    _ownerUid = ownerUid;
    await _store.setMeta('shopId', shopId);
    await _store.setMeta('shopName', name);
    await _store.setMeta('joinCode', code);
    await _store.setMeta('ownerUid', ownerUid);
    await _startListening();
    if (uploadLocal) await _resendUnconfirmed();
    notifyListeners();
  }

  /// A full backup on the phone (backup file + database copy), made once,
  /// before this phone's khata is uploaded for the first time.
  Future<void> _backupBeforeUpload() async {
    if (await _store.firstUploadBackupAt() != null) return;
    final String json = await BackupRepository.instance.exportJson();
    await _store.backupBeforeFirstUpload(json);
  }

  // -------------------------------------------------- owner: members

  /// Lets someone who asked into the shop (owner only).
  Future<void> approve(JoinRequest request) async {
    final WriteBatch batch = _fs.batch();
    batch.set(_shopRef.collection('members').doc(request.uid), {
      'name': request.name,
      'email': request.email,
      'role': 'member',
      'joinedAt': FieldValue.serverTimestamp(),
      'addedBy': user!.uid,
    });
    batch.update(_shopRef.collection('joinRequests').doc(request.uid), {
      'status': 'approved',
    });
    await batch.commit().timeout(const Duration(seconds: 20));
  }

  /// Says no to someone who asked (owner only).
  Future<void> refuse(JoinRequest request) => _shopRef
      .collection('joinRequests')
      .doc(request.uid)
      .update({'status': 'refused'})
      .timeout(const Duration(seconds: 20));

  /// Takes someone out of the shop (owner only). Their entries stay,
  /// with their name; they just can't see or change the khata any more.
  Future<void> removeMember(String uid) => _shopRef
      .collection('members')
      .doc(uid)
      .delete()
      .timeout(const Duration(seconds: 20));

  /// Changes how your name is shown to the others ("Bhai", "Hashim").
  Future<void> rename(String name) async {
    if (!inShop) return;
    final String trimmed = name.trim();
    if (trimmed.isEmpty) return;
    // Not awaited: works offline, sent when the internet is back.
    unawaited(
      _shopRef
          .collection('members')
          .doc(user!.uid)
          .update({'name': trimmed})
          .catchError((Object e) => debugPrint('Rename: $e')),
    );
    final ShopMember? old = _members[user!.uid];
    _members[user!.uid] = ShopMember(
      uid: user!.uid,
      name: trimmed,
      email: old?.email,
      role: old?.role ?? 'member',
    );
    _knownNames[user!.uid] = trimmed;
    notifyListeners();
  }

  /// Stops syncing and signs out. The khata stays on this phone.
  Future<void> signOut() async {
    await _leaveShopHere();
    await _myRequestSub?.cancel();
    _myRequestSub = null;
    _pendingShopId = null;
    await _store.setMeta('pendingShopId', null);
    await _store.setActor(null);
    try {
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
    await FirebaseAuth.instance.signOut();
    notifyListeners();
  }

  /// Forgets the shop on this phone only (the khata stays here).
  Future<void> _leaveShopHere() async {
    await _stopListening();
    _shopId = null;
    _shopName = null;
    _joinCode = null;
    _ownerUid = null;
    _members = {};
    _joinRequests = [];
    _status = SyncStatus.off;
    for (final String key in [
      'shopId',
      'shopName',
      'joinCode',
      'ownerUid',
      'members',
      'cursor.customers',
      'cursor.entryVersions',
      'cursor.promises',
    ]) {
      await _store.setMeta(key, null);
    }
    // In another shop everything must be sent again.
    await _store.forgetUploads();
  }

  // ------------------------------------------------------------- names

  /// "you", the member's name ("Bhai"), or null if unknown.
  String? nameFor(String? uid) {
    if (uid == null) return null;
    if (uid == user?.uid) return 'you';
    return _members[uid]?.name ?? _knownNames[uid];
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
      final List<CloudWrite> writes = await _store.drainOutbox(inShop: inShop);
      if (writes.isNotEmpty) _push(writes);
    } catch (error) {
      debugPrint('Sync: could not send changes: $error');
    }
  });

  /// Sends again everything the cloud has not confirmed yet.
  Future<void> _resendUnconfirmed() => _locked(() async {
    if (!inShop) return;
    try {
      _push(await _store.unsentWrites(user!.uid));
    } catch (error) {
      debugPrint('Sync: could not resend: $error');
    }
  });

  bool _failedThisRound = false;
  String? _newestConfirmed;

  /// Hands the writes to Firestore, one document at a time (so one
  /// refused document never holds back the others). Firestore saves them
  /// on the phone at once and sends them when there is internet, so this
  /// never waits.
  void _push(List<CloudWrite> writes) {
    if (!inShop || writes.isEmpty) return;
    for (final CloudWrite write in writes) {
      final DocumentReference<Map<String, dynamic>> ref = _shopRef
          .collection(write.collection)
          .doc(write.id);
      _waiting++;
      ref
          .set({
            ...write.data,
            'server_at': FieldValue.serverTimestamp(),
          }, SetOptions(merge: write.merge))
          .then(
            (_) => _confirmed(write),
            onError: (Object error) => _notConfirmed(write, error),
          );
    }
    _status = SyncStatus.pending;
    notifyListeners();
  }

  /// The cloud has this document now.
  Future<void> _confirmed(CloudWrite write) async {
    try {
      if (write.collection == CloudCollections.entryVersions) {
        await _store.markUploaded([write.id]);
      } else {
        _noteConfirmed(write);
      }
    } finally {
      await _oneLessWaiting();
    }
  }

  /// The cloud refused this document.
  Future<void> _notConfirmed(CloudWrite write, Object error) async {
    // A customer or promise change is refused when the other phone's
    // NEWER change of it is already in the cloud: then nothing is lost
    // (the newer one wins on both phones).
    final bool olderEdit =
        write.collection != CloudCollections.entryVersions &&
        error is FirebaseException &&
        error.code == 'permission-denied';
    if (olderEdit) {
      _noteConfirmed(write);
    } else {
      debugPrint('Sync: ${write.collection}/${write.id} refused: $error');
      _failedThisRound = true;
      _lastError = '$error';
      _status = SyncStatus.error;
    }
    await _oneLessWaiting();
  }

  void _noteConfirmed(CloudWrite write) {
    final Object? at = write.data['updated_at'];
    if (at is String &&
        (_newestConfirmed == null || at.compareTo(_newestConfirmed!) > 0)) {
      _newestConfirmed = at;
    }
  }

  Future<void> _oneLessWaiting() async {
    _waiting = max(0, _waiting - 1);
    if (_waiting == 0) {
      // Everything sent so far is in the cloud: remember up to where, so
      // the next start doesn't send it again. (If something was refused,
      // keep the old mark: it is all sent again next start.)
      final String? newest = _newestConfirmed;
      if (!_failedThisRound && newest != null) {
        await _store.confirmUpTo(newest);
      }
      _newestConfirmed = null;
      _failedThisRound = false;
      if (_status == SyncStatus.pending) _status = SyncStatus.synced;
      _lastSyncedAt = DateTime.now();
      _recount();
    }
    notifyListeners();
  }

  // -------------------------------------------------------- receiving

  Future<void> _startListening() async {
    await _stopListening();
    if (!inShop) return;
    _status = _waiting > 0 ? SyncStatus.pending : SyncStatus.synced;

    _subscriptions.add(
      _shopRef
          .collection('members')
          .snapshots()
          .listen(
            (snap) {
              // Removed by the owner? (Only trust the server, not the cache.)
              if (!snap.metadata.isFromCache &&
                  !snap.docs.any((doc) => doc.id == user?.uid)) {
                _removedFromShop();
                return;
              }
              _members = {
                for (final doc in snap.docs)
                  doc.id: ShopMember(
                    uid: doc.id,
                    name: (doc.data()['name'] as String?) ?? 'Someone',
                    email: doc.data()['email'] as String?,
                    role: (doc.data()['role'] as String?) ?? 'member',
                  ),
              };
              for (final ShopMember m in _members.values) {
                _knownNames[m.uid] = m.name;
              }
              unawaited(
                _store.setMeta(
                  'members',
                  jsonEncode([for (final m in _members.values) m.toJson()]),
                ),
              );
              unawaited(_store.setMeta('knownNames', jsonEncode(_knownNames)));
              notifyListeners();
            },
            onError: (Object error) {
              // Not a member any more: the cloud refuses to show the members.
              if (error is FirebaseException &&
                  error.code == 'permission-denied') {
                _removedFromShop();
              } else {
                _onListenError(error);
              }
            },
          ),
    );
    _subscriptions.add(
      _shopRef.snapshots().listen((snap) {
        _shopName = snap.data()?['name'] as String? ?? _shopName;
        _joinCode = snap.data()?['joinCode'] as String? ?? _joinCode;
        _ownerUid = snap.data()?['ownerUid'] as String? ?? _ownerUid;
        unawaited(_store.setMeta('ownerUid', _ownerUid));
        _listenForRequestsIfOwner();
        notifyListeners();
      }, onError: _onListenError),
    );
    _listenForRequestsIfOwner();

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

  void _removedFromShop() {
    _notice =
        'The owner removed this phone from the shop. The khata stays on '
        'this phone.';
    unawaited(_leaveShopHere().then((_) => notifyListeners()));
  }

  /// The owner's phone shows who is asking to join.
  void _listenForRequestsIfOwner() {
    if (!isOwner || _requestsSub != null) return;
    _requestsSub = _shopRef
        .collection('joinRequests')
        .where('status', isEqualTo: 'waiting')
        .snapshots()
        .listen((snap) {
          _joinRequests = [
            for (final doc in snap.docs)
              JoinRequest(
                uid: doc.id,
                name: (doc.data()['name'] as String?) ?? 'Someone',
                email: doc.data()['email'] as String?,
              ),
          ];
          notifyListeners();
        }, onError: (Object e) => debugPrint('Join requests: $e'));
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
    await _requestsSub?.cancel();
    _requestsSub = null;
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
      throw const ShopSyncException('Sync is not available on this phone yet.');
    }
  }

  /// A 6-letter code without look-alike letters (no 0/O, 1/I/L).
  String _newJoinCode() {
    const String letters = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    final Random random = Random.secure();
    return List.generate(
      6,
      (_) => letters[random.nextInt(letters.length)],
    ).join();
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

  Map<String, String> _decodeNames(String? json) {
    if (json == null) return {};
    try {
      return (jsonDecode(json) as Map<String, dynamic>).map(
        (uid, name) => MapEntry(uid, '$name'),
      );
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
