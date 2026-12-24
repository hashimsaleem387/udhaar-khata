import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../core/config/app_config.dart';
import '../../core/net/internet_check.dart';
import '../../core/utils/safe_log.dart';
import '../../core/utils/save_problem.dart';
import '../../data/app_database.dart';
import '../../data/data_changes.dart';
import '../../data/khata_merge.dart';
import '../../data/khata_registry.dart';
import '../../data/sync_store.dart';
import '../../firebase_options.dart';
import '../../models/app_settings.dart';
import '../../models/shop_info.dart';
import '../notification_service.dart';
import '../reminder_scheduler.dart';
import '../settings_controller.dart';
import 'cloud_problem.dart';
import 'sign_in_service.dart';
import 'sync_retry.dart';

/// A person in the shop: the owner or a staff member.
class ShopMember {
  final String uid;
  final String name;
  final String? email;

  /// 'owner' or 'member' (shown as "Staff").
  final String role;

  const ShopMember({
    required this.uid,
    required this.name,
    this.email,
    this.role = 'member',
  });

  bool get isOwner => role == 'owner';
  String get roleLabel => isOwner ? 'Owner' : 'Staff';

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

/// The signed-in account, its shops, which khata is open, and live sync
/// with the other phones of the open shop.
///
/// Each shop has its own database file (see KhataRegistry). Opening
/// another shop closes one file and opens the other, so two khatas can
/// never be mixed.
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
  final KhataRegistry _registry = KhataRegistry.instance;

  /// Firebase is set up for Android and the web (not iOS or desktop).
  bool get isSupported =>
      kIsWeb || defaultTargetPlatform == TargetPlatform.android;

  bool _ready = false;
  bool get isReady => _ready;

  User? get user => _ready ? FirebaseAuth.instance.currentUser : null;
  bool get isSignedIn => user != null;

  // ---- The open khata ----

  /// The open shop, or null = the phone khata (not in any shop).
  ShopInfo? _shop;
  ShopInfo? get shop => _shop;
  String? get shopId => _shop?.id;
  bool get inShop => _shop != null && isSignedIn;
  String? get shopName => _shop?.name;
  String? get joinCode => _shop?.joinCode;

  /// The longest an online step may take before it stops with "Retry".
  static const Duration _limit = Duration(seconds: 15);

  /// Is this phone's person the owner of the open shop?
  bool get isOwner => inShop && _shop!.ownerUid == user?.uid;

  /// True once [prepare] / [start] have run.
  bool _prepared = false;
  bool get isPrepared => _prepared;

  /// The khata on this phone could not be opened (e.g. storage full). The
  /// app then says so: it must not look as if there was no khata.
  Object? _openProblem;
  Object? get openProblem => _openProblem;

  bool _started = false;
  bool get isStarted => _started;

  /// True while one khata is being closed and another opened.
  bool _switching = false;
  bool get isSwitching => _switching;

  /// Goes up each time another khata opens. Answers from the cloud that
  /// belong to an earlier khata are recognised by it, and ignored.
  int _session = 0;
  int get session => _session;

  /// Has the whole khata of this shop arrived on this phone once?
  bool _loaded = true;
  bool get isLoaded => _loaded;

  /// The phone khata has customers, so it can be opened without a shop.
  bool _phoneHasKhata = false;
  bool get phoneHasKhata => _phoneHasKhata;

  /// This shop is open and the phone also has a khata of its own: ask
  /// what to do with it.
  bool _askMove = false;
  bool get askMove => _askMove;

  /// A new, empty shop: show how to add the first customer.
  bool _showGuide = false;
  bool get showGuide => _showGuide;

  /// The shops of the signed-in account.
  List<ShopInfo> _shops = [];
  List<ShopInfo> get shops => [
    for (final ShopInfo s in _shops)
      if (!s.isDeleted) s,
  ];

  /// Shops I deleted, which can still be brought back.
  List<ShopInfo> get deletedShops => [
    for (final ShopInfo s in _shops)
      if (s.isDeleted && s.isOwner) s,
  ];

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
      return 'Cloud not reached yet: changes are safe on the phone';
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
      } catch (error, stack) {
        logError('Sync: could not count waiting changes', error, stack);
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
    // The caller gets (and reports) the error; the next job in the queue
    // must simply not be stopped by it.
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  FirebaseFirestore get _fs => FirebaseFirestore.instance;
  DocumentReference<Map<String, dynamic>> _shopDoc(String id) =>
      _fs.collection('shops').doc(id);
  DocumentReference<Map<String, dynamic>> get _shopRef => _shopDoc(_shop!.id);

  /// "My shops": a list only this account can read.
  CollectionReference<Map<String, dynamic>> _myShops(String uid) =>
      _fs.collection('users').doc(uid).collection('shops');

  // --------------------------------------------------------------- start

  /// Before the first frame, without Firebase or internet: which khata is
  /// open, and does this phone have one of its own?
  Future<void> prepare() async {
    try {
      await _adoptOldShop();
      final open = await _registry.active();
      if (open != null) {
        _shops = await _registry.shopsOf(open.uid);
        _shop = _shops.where((s) => s.id == open.shopId).firstOrNull;
        if (_shop == null) await _registry.openLocal();
      }
      await _keepOldShopName();
      await _readKhataState();
      _openProblem = null;
    } catch (error, stack) {
      _openProblem = error;
      logError('Could not read the list of khatas', error, stack);
    }
    _prepared = true;
    notifyListeners();
  }

  /// "Retry" after the khata could not be opened.
  Future<void> reopen() async {
    await prepare();
    await SettingsController.instance.load();
    if (_openProblem == null) {
      if (_ready) {
        await _resumeAccount();
      } else {
        await _tryFirebase();
      }
      DataChanges.instance.notify();
    }
    notifyListeners();
    final Object? problem = _openProblem;
    if (problem != null) {
      throw ShopSyncException(
        saveProblem(
          problem,
          'It still could not be opened. Nothing was deleted.',
        ),
      );
    }
  }

  /// An earlier version kept a shop in the phone's one file. That file
  /// simply becomes that shop's own file.
  Future<void> _adoptOldShop() async {
    if (await _registry.active() != null ||
        await _registry.localFile() != KhataRegistry.firstLocalFile) {
      return;
    }
    final String? id = await _store.meta('shopId');
    final String? uid = await _store.actor();
    if (id == null || uid == null) return;
    final String? ownerUid = await _store.meta('ownerUid');
    await _registry.saveShop(
      uid,
      ShopInfo(
        id: id,
        name: await _store.meta('shopName') ?? 'Shop',
        joinCode: await _store.meta('joinCode') ?? '',
        ownerUid: ownerUid ?? '',
        isOwner: ownerUid == uid,
      ),
      file: KhataRegistry.firstLocalFile,
    );
    await _registry.openShop(id, uid);
    await _registry.retireLocalFile(KhataRegistry.firstLocalFile);
    await _store.setMeta('loaded', '1');
  }

  /// The app used to be made for one shop, whose name was the default. A
  /// khata from then keeps that name; new users start without it.
  Future<void> _keepOldShopName() async {
    // Only once, at the first start of this version.
    if (await _registry.note('oldNameKept') != null) return;
    await _registry.setNote('oldNameKept', '1');
    if (_shop != null) return;
    if (await _store.hasCustomers() && !await _store.hasSetting('shopName')) {
      await _store.addSetting('shopName', 'Kohasar Mart');
      await SettingsController.instance.load();
    }
  }

  /// Reads what the first screen needs to know about the open khata.
  Future<void> _readKhataState() async {
    final ShopInfo? shop = _shop;
    if (shop == null) {
      _phoneHasKhata = await _store.hasCustomers();
      _loaded = true;
      _askMove = false;
      _showGuide = false;
      return;
    }
    final AppDatabase phone = AppDatabase.file(await _registry.localFile());
    try {
      _phoneHasKhata = await SyncStore(phone).hasCustomers();
    } finally {
      await phone.close();
    }
    _loaded = await _store.meta('loaded') != null;
    _askMove = _phoneHasKhata && await _store.meta('moveAnswered') == null;
    _showGuide =
        await _store.meta('guide') != null && !await _store.hasCustomers();
  }

  /// Starts Firebase (works offline) and, if a shop is open, starts
  /// syncing. Safe to call when Firebase is not set up: the app then
  /// simply works on its own, like before.
  Future<void> start() async {
    if (_started) return;
    if (!_prepared) await prepare();
    // Even without a shop, waiting changes become entry history.
    DataChanges.instance.addListener(_scheduleFlush);
    DataChanges.instance.addListener(_recount);
    unawaited(flushNow());
    await _tryFirebase();
    _started = true;
    notifyListeners();
  }

  Future<void> _tryFirebase() async {
    try {
      if (isSupported) await _startFirebase();
    } catch (error, stack) {
      logError('Firebase not available', error, stack);
    }
  }

  /// "Try again" when Firebase could not start.
  Future<void> retryStart() async {
    if (!_ready) await _tryFirebase();
    notifyListeners();
    if (!_ready) {
      throw const ShopSyncException(
        'Sign-in could not start. Check that Google Play services is on and '
        'up to date.',
      );
    }
  }

  /// After a failed try Firestore waits longer and longer before it
  /// connects again. "Retry" must not wait for that: connect now.
  bool _cloudFailed = false;
  Future<void> _wakeCloud() async {
    if (!_cloudFailed) return;
    _cloudFailed = false;
    try {
      await _fs.disableNetwork().timeout(const Duration(seconds: 3));
      await _fs.enableNetwork().timeout(const Duration(seconds: 3));
    } catch (error, stack) {
      logError('Could not reconnect', error, stack);
    }
  }

  /// "Retry" for the sync itself, e.g. when a khata does not arrive.
  Future<void> retrySync() async {
    _requireReady();
    _cloudFailed = true;
    _needsRecovery = false;
    await _wakeCloud();
    await _startListening();
    if (_waiting == 0) await _resendUnconfirmed();
    notifyListeners();
  }

  /// "Sync now": sends what is waiting, also what was refused before.
  /// After a problem it connects again first.
  Future<void> syncNow() async {
    await flushNow();
    if (_needsRecovery || _status == SyncStatus.error) return retrySync();
    if (_waiting == 0) await _resendUnconfirmed();
  }

  /// After a problem, sync tries again by itself: Firestore ends a
  /// listener for good when it reports an error, and never sends a
  /// refused change a second time.
  late final SyncRetry _retry = SyncRetry(_recover);

  /// True from a problem until the next try. Kept apart from [status]:
  /// an upload that works must not hide a listener that has stopped.
  bool _needsRecovery = false;

  void _planRecovery() {
    _needsRecovery = true;
    _retry.failed();
  }

  Future<void> _recover() async {
    if (!inShop || _switching || !_needsRecovery) return;
    debugPrint('Sync: trying again after a problem');
    _needsRecovery = false;
    try {
      await _startListening();
      if (_waiting == 0) await _resendUnconfirmed();
    } catch (error, stack) {
      logError('Sync retry', error, stack);
      _planRecovery();
    }
  }

  /// Runs an online step: connects first if the last one failed, and
  /// never waits longer than [_limit].
  ///
  /// Just after a break, Firestore can say "offline" at once although the
  /// internet is back. So it is tried again until the time is up, unless
  /// there really is no internet. (Every step here is safe to repeat.)
  Future<T> _online<T>(Future<T> Function() step) async {
    final Stopwatch watch = Stopwatch()..start();
    while (true) {
      await _wakeCloud();
      try {
        final Duration left = _limit - watch.elapsed;
        return await step().timeout(left.isNegative ? Duration.zero : left);
      } catch (error) {
        if (mayBeNetwork(error)) _cloudFailed = true;
        if (cloudErrorCode(error) != 'unavailable' ||
            watch.elapsed > _limit - const Duration(seconds: 2) ||
            !await hasInternet()) {
          rethrow;
        }
        debugPrint('Cloud not reached, connecting again');
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
  }

  Future<void> _startFirebase() async {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    const String emulator = AppConfig.firebaseEmulator;
    final bool testing = !kReleaseMode && emulator.isNotEmpty;
    if (testing) {
      await FirebaseAuth.instance.useAuthEmulator(
        emulator,
        9099,
        automaticHostMapping: false,
      );
      _fs.useFirestoreEmulator(emulator, 8080, automaticHostMapping: false);
    }
    // Keep a full copy on the phone, so the app works for hours (or days)
    // without internet.
    _fs.settings = _fs.settings.copyWith(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      // Web: the app may be open in two tabs at once.
      webPersistentTabManager: const WebPersistentMultipleTabManager(),
    );
    _ready = true;
    await _resumeAccount();
  }

  /// Carries on as the person who is signed in, with their open shop.
  Future<void> _resumeAccount() async {
    final String? uid = user?.uid;
    // A shop is only ever open for the account it belongs to.
    if (_shop != null && (await _registry.active())?.uid != uid) {
      await _switchTo(null);
    }
    await _store.setActor(uid);
    if (uid != null) _shops = await _registry.shopsOf(uid);

    // Back to the app (e.g. after the internet came back): send anything
    // still waiting.
    _lifecycle ??= AppLifecycleListener(
      onResume: () {
        if (_needsRecovery) {
          unawaited(_recover());
        } else if (inShop && _waiting == 0) {
          unawaited(_resendUnconfirmed());
        }
      },
    );
    if (inShop) {
      await _readShopMeta();
      await _startListening();
      // Anything not confirmed last time (app closed while sending):
      // send it again now.
      unawaited(_resendUnconfirmed());
      _recount();
    }
    await _resumeJoin();
  }

  Future<void> _readShopMeta() async {
    _members = _decodeMembers(await _store.meta('members'));
    _knownNames = _decodeNames(await _store.meta('knownNames'));
  }

  // -------------------------------------------------- open another khata

  /// Opens one of my shops.
  Future<void> openShop(ShopInfo shop) => _switchTo(shop);

  /// Closes the open khata file and opens another: a shop's, or the phone
  /// khata (null). [beforeUse] can prepare the new khata before any
  /// screen sees it.
  Future<void> _switchTo(
    ShopInfo? shop, {
    Future<void> Function()? beforeUse,
  }) async {
    _switching = true;
    notifyListeners();
    // Let the screens of the old khata close first.
    await Future<void>.delayed(const Duration(milliseconds: 150));
    try {
      await _locked(() async {
        // Hand over what is still waiting to the shop it belongs to.
        try {
          _push(await _store.drainOutbox(inShop: inShop));
        } catch (error, stack) {
          logError('Sync: could not send before switching', error, stack);
        }
        _session++;
        _needsRecovery = false;
        _retry.worked(); // the plan was for the khata that closes now
        await _stopListening();
        _waiting = 0;
        _unsent = 0;
        _failedThisRound = false;
        _newestConfirmed = null;
        _lastError = null;
        _members = {};
        _knownNames = {};
        _joinRequests = [];
        _status = SyncStatus.off;
        _lastSyncedAt = null;

        final AppSettings before = SettingsController.instance.settings;
        final String? uid = user?.uid;
        if (shop != null && uid != null) {
          await _registry.saveShop(uid, shop);
          await _registry.openShop(shop.id, uid);
          // This shop is safely here: the next "Create shop" is a new one.
          if (await _registry.note(_creatingKey(uid)) == shop.id) {
            await _registry.setNote(_creatingKey(uid), null);
          }
          _shops = await _registry.shopsOf(uid);
        } else {
          await _registry.openLocal();
        }
        _shop = uid == null ? null : shop;
        await AppDatabase.instance.close(); // the next use opens the new one
        await _store.setActor(uid);
        await beforeUse?.call();
        if (_shop != null) await _readShopMeta();
        // The lock, hidden amounts and look belong to the phone, not to
        // one khata: switching must never quietly turn the app lock off.
        await SettingsController.instance.load();
        final AppSettings now = SettingsController.instance.settings;
        await SettingsController.instance.update(
          (_shop == null
                  ? now
                  : now.copyWith(
                      shopName: _shop!.name,
                      shopPhone: _shop!.phone,
                    ))
              .withPhoneSettingsOf(before),
        );
        await _readKhataState();
      });
      // Notifications of the other khata must not open here.
      await NotificationService.instance.cancelEverything();
      unawaited(ReminderScheduler.instance.sync());
      if (inShop) {
        await _startListening();
        unawaited(_resendUnconfirmed());
      }
    } finally {
      _switching = false;
      DataChanges.instance.notify();
      notifyListeners();
    }
  }

  // ------------------------------------------------------------- sign in

  /// Signs in (Google, or a phone code when that is switched on), then
  /// finds this account's shops. Returns false if cancelled.
  Future<bool> signIn(Future<bool> Function(SignInService) how) async {
    _requireReady();
    if (!await how(SignInService.instance)) return false;
    await _store.setActor(user?.uid);
    notifyListeners();
    await afterSignIn();
    return true;
  }

  /// Finds my shops and, if there is exactly one, opens it.
  Future<void> afterSignIn() async {
    await refreshShops();
    await _resumeJoin();
    if (_shop == null && shops.length == 1) await openShop(shops.single);
  }

  /// True when the list of shops could not be fetched (no internet).
  bool _shopsUnknown = false;
  bool get shopsUnknown => _shopsUnknown;

  /// Reads "my shops" from the cloud. Without internet, the shops already
  /// on this phone stay in the list.
  /// Two screens asking at the same time share one answer.
  Future<void> refreshShops() =>
      _refreshing ??= _refreshShops().whenComplete(() {
        _refreshing = null;
        notifyListeners();
      });

  Future<void>? _refreshing;

  /// The list of shops is on its way. Until it is here, "Create my shop"
  /// waits: someone with a new phone may already have a shop.
  bool get isFindingShops => _refreshing != null;

  /// Why the list could not be fetched, in plain words.
  String? _shopsProblem;
  String? get shopsProblem => _shopsProblem;

  Future<void> _refreshShops() async {
    final String? uid = user?.uid;
    if (uid == null) return;
    _shops = await _registry.shopsOf(uid);
    notifyListeners();
    try {
      final list = await _online(
        () => _myShops(uid).get(const GetOptions(source: Source.server)),
      );
      // All at the same time, not one after the other.
      final List<(String, ShopInfo?)> found = await _online(
        () => Future.wait([
          for (final entry in list.docs)
            _fetchShop(entry.id).then((info) => (entry.id, info)),
        ]),
      );
      for (final (String id, ShopInfo? info) in found) {
        if (info == null) {
          await _registry.markRemoved(id, uid);
        } else {
          await _registry.saveShop(uid, info);
        }
      }
      _shopsUnknown = false;
      _shopsProblem = null;
    } catch (error, stack) {
      logError('My shops (${cloudErrorCode(error)})', error, stack);
      _shopsProblem = await explainCloudError(error);
      _shopsUnknown = true;
    }
    _shops = await _registry.shopsOf(uid);
  }

  /// A shop I am a member of, or null if I am not (any more).
  Future<ShopInfo?> _fetchShop(String shopId) async {
    try {
      final snap = await _shopDoc(
        shopId,
      ).get(const GetOptions(source: Source.server));
      final Map<String, dynamic>? data = snap.data();
      return data == null
          ? null
          : ShopInfo.fromCloud(shopId, data, me: user!.uid);
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') return null;
      rethrow;
    }
  }

  /// The name shown for this person ("added by Ali"). Defaults to the
  /// first word of their Google name.
  String get _defaultName {
    final String full = user?.displayName?.trim() ?? '';
    return full.isEmpty ? 'Me' : full.split(RegExp(r'\s+')).first;
  }

  // ---------------------------------------------------- create / join

  /// Makes a new, empty shop and opens it. Needs internet (to get a join
  /// code nobody else has). Nothing on the phone is moved: that is asked
  /// afterwards, on its own screen.
  ///
  /// Safe to repeat: the shop's id is written down BEFORE it is sent, and
  /// every new try uses the same id until the shop is open. So a try whose
  /// answer got lost (or that arrives late) can never make a second shop.
  Future<void> createShop(ShopInfo details) async {
    _requireReady();
    final User me = user!;
    final String? earlier = await _registry.note(_creatingKey(me.uid));
    ShopInfo? shop;
    if (earlier != null) {
      shop = await _online(() => _fetchShop(earlier));
      if (shop != null) shop = await _withNewDetails(shop, details);
    }
    if (shop == null) {
      final String id = earlier ?? _fs.collection('shops').doc().id;
      await _registry.setNote(_creatingKey(me.uid), id);
      shop = await _makeShop(id, details, me);
    }
    await _switchTo(
      shop,
      beforeUse: () async {
        await _store.setMeta('loaded', '1'); // nothing to download
        await _store.setMeta('guide', '1');
      },
    );
  }

  /// Remembers the id of the shop being made, per account.
  static String _creatingKey(String uid) => 'creating.$uid';

  /// The earlier try did make the shop, but the form may have been
  /// changed since: what is typed now counts.
  Future<ShopInfo> _withNewDetails(ShopInfo made, ShopInfo typed) async {
    final ShopInfo wanted = made.copyWith(
      name: typed.name,
      ownerName: typed.ownerName,
      phone: typed.phone,
      city: typed.city,
      logo: typed.logo,
    );
    if (mapEquals(made.toCloudDetails(), wanted.toCloudDetails())) return made;
    await _online(() => _shopDoc(made.id).update(wanted.toCloudDetails()));
    return wanted;
  }

  Future<ShopInfo> _makeShop(String shopId, ShopInfo details, User me) async {
    // A code that is already taken makes the whole step fail: then try
    // again with a new code.
    for (int attempt = 0; ; attempt++) {
      final String code = _newJoinCode();
      try {
        // A transaction (not a batch): without internet it fails now,
        // instead of quietly making the shop some hours later.
        await _online(
          () => _fs.runTransaction((tx) async {
            tx.set(_shopDoc(shopId), {
              ...details.toCloudDetails(),
              'ownerUid': me.uid,
              'joinCode': code,
              'createdAt': FieldValue.serverTimestamp(),
            });
            tx.set(_shopDoc(shopId).collection('members').doc(me.uid), {
              'name': details.ownerName.isEmpty
                  ? _defaultName
                  : _short(details.ownerName),
              'email': me.email,
              'role': 'owner',
              'joinedAt': FieldValue.serverTimestamp(),
              'addedBy': me.uid,
            });
            tx.set(_fs.collection('joinCodes').doc(code), {'shopId': shopId});
            tx.set(_myShops(me.uid).doc(shopId), {
              'at': FieldValue.serverTimestamp(),
            });
          }),
        );
      } on FirebaseException catch (error) {
        if (error.code != 'permission-denied') rethrow;
        // Refused because an earlier, late try has made it after all?
        final ShopInfo? made = await _online(() => _fetchShop(shopId));
        if (made != null) return _withNewDetails(made, details);
        if (attempt < 1) continue; // or the code was taken
        rethrow;
      }
      return ShopInfo(
        id: shopId,
        name: details.name,
        ownerName: details.ownerName,
        phone: details.phone,
        city: details.city,
        logo: details.logo,
        ownerUid: me.uid,
        joinCode: code,
        isOwner: true,
      );
    }
  }

  /// Member names are at most 40 letters.
  static String _short(String name) =>
      name.length <= 40 ? name : name.substring(0, 40);

  /// Asks to join a shop with the code from its owner, who must then
  /// press "Allow". Nothing on this phone changes: the shop gets its own
  /// file, and what to do with this phone's khata is asked later.
  Future<void> joinShop(String rawCode) async {
    _requireReady();
    final User me = user!;
    final String code = rawCode.trim().toUpperCase();
    final DocumentSnapshot<Map<String, dynamic>> codeDoc = await _online(
      () => _fs
          .collection('joinCodes')
          .doc(code)
          .get(const GetOptions(source: Source.server)),
    );
    final String? shopId = codeDoc.data()?['shopId'] as String?;
    if (shopId == null) {
      throw const ShopSyncException(
        'No shop has this code. Check the code with the shop owner.',
      );
    }
    // Already a member (e.g. after reinstalling)? Then go straight in.
    final ShopInfo? mine = await _online(() => _fetchShop(shopId));
    if (mine != null) return _enterJoinedShop(mine);

    await _shopDoc(shopId)
        .collection('joinRequests')
        .doc(me.uid)
        .set({
          'name': _short(_defaultName),
          'email': me.email,
          'joinCode': code,
          'status': 'waiting',
          'at': FieldValue.serverTimestamp(),
        })
        .timeout(const Duration(seconds: 20));
    _pendingShopId = shopId;
    await _registry.setNote(_pendingKey, shopId);
    _listenForApproval(shopId);
    notifyListeners();
  }

  /// Kept per account, so another account never continues it.
  String get _pendingKey => 'joining.${user?.uid}';

  /// Goes on waiting for the owner after the app was closed.
  Future<void> _resumeJoin() async {
    if (!isSignedIn) return;
    _pendingShopId = await _registry.note(_pendingKey);
    if (_pendingShopId != null) _listenForApproval(_pendingShopId!);
  }

  /// Stops waiting for the owner.
  Future<void> cancelJoin() async {
    await _myRequestSub?.cancel();
    _myRequestSub = null;
    _pendingShopId = null;
    await _registry.setNote(_pendingKey, null);
    notifyListeners();
  }

  /// Waits (even across app restarts) for the owner's answer.
  void _listenForApproval(String shopId) {
    _myRequestSub?.cancel();
    _myRequestSub = _shopDoc(shopId)
        .collection('joinRequests')
        .doc(user!.uid)
        .snapshots()
        .listen((snap) {
          final Object? status = snap.data()?['status'];
          if (status == 'approved') {
            unawaited(_finishJoin(shopId));
          } else if (status == 'refused') {
            _notice = 'The owner did not allow you to join.';
            unawaited(cancelJoin());
          }
        }, onError: (Object error) => logError('Join request', error));
  }

  bool _finishing = false;

  Future<void> _finishJoin(String shopId) async {
    if (_finishing) return;
    _finishing = true;
    try {
      final ShopInfo? shop = await _fetchShop(shopId);
      if (shop == null) return;
      await _enterJoinedShop(shop);
      await cancelJoin();
      _notice = 'You are now in ${shop.name}.';
    } catch (error, stack) {
      // Tried again at the next start (the request is still approved).
      logError('Could not finish joining', error, stack);
      _lastError = '$error';
    } finally {
      _finishing = false;
      notifyListeners();
    }
  }

  Future<void> _enterJoinedShop(ShopInfo shop) async {
    await _myShops(user!.uid)
        .doc(shop.id)
        .set({'at': FieldValue.serverTimestamp()})
        .timeout(const Duration(seconds: 20));
    await _switchTo(shop);
  }

  // ------------------------------------------- add a khata to this shop

  /// Adds a khata (the phone's own, or a backup file) to the open shop.
  /// Throws, with nothing changed, if the numbers don't match.
  Future<KhataMergeResult> addKhata(KhataSource source) async {
    if (!inShop) throw const ShopSyncException('Open a shop first.');
    if (!_loaded) {
      throw const ShopSyncException(
        'Please wait until the shop\'s khata has arrived on this phone.',
      );
    }
    final KhataMergeResult result = await _locked(() async {
      _push(await _store.drainOutbox(inShop: true));
      return mergeKhata(
        AppDatabase.instance,
        source: source,
        me: user!.uid,
        knownPeople: _knownNames.keys.toSet(),
      );
    });
    await SettingsController.instance.load();
    DataChanges.instance.notify();
    await _resendUnconfirmed();
    _recount();
    return result;
  }

  /// The question about the phone's own khata was answered.
  Future<void> moveAnswered({required bool moved}) async {
    await _store.setMeta('moveAnswered', moved ? 'moved' : 'separate');
    await _readKhataState();
    notifyListeners();
  }

  /// Asks the question again (from "My shops").
  Future<void> askMoveAgain() async {
    await _store.setMeta('moveAnswered', null);
    await _readKhataState();
    notifyListeners();
  }

  /// Closes the guide if the shop has a customer now.
  Future<void> closeGuideIfUsed() async {
    if (await _store.hasCustomers()) await closeGuide();
  }

  Future<void> closeGuide() async {
    await _store.setMeta('guide', null);
    _showGuide = false;
    notifyListeners();
  }

  /// Reads this shop back FROM THE CLOUD into an empty database, to prove
  /// that everything arrived there.
  Future<void> downloadInto(SyncStore empty) async {
    const GetOptions server = GetOptions(source: Source.server);
    Future<List<(String, Map<String, Object?>)>> read(String name) async => [
      for (final doc in (await _shopRef.collection(name).get(server)).docs)
        (doc.id, doc.data()),
    ];
    final customers = await read(CloudCollections.customers);
    await empty.applyBatch(
      customers: customers,
      promises: await read(CloudCollections.promises),
      versions: await read(CloudCollections.entryVersions),
      deletedCustomers: {
        for (final (String uid, Map<String, Object?> data) in customers)
          if (data['deleted'] == true) uid,
      },
    );
  }

  // --------------------------------------------------- owner: the shop

  /// Changes the shop's name, phone, city or logo (owner only).
  Future<void> updateShop(ShopInfo details) async {
    _requireOwner();
    await _shopRef
        .update(details.toCloudDetails())
        .timeout(const Duration(seconds: 20));
    await _saveShopInfo(details);
  }

  /// Deletes the open shop for everyone (owner only). Staff lose access
  /// at once. The khata itself is kept in the cloud, so the owner can
  /// bring the shop back.
  Future<void> deleteShop() async {
    _requireOwner();
    final ShopInfo shop = _shop!;
    await _closeShop(shop);
    await _registry.saveShop(user!.uid, shop.copyWith(isDeleted: true));
    await _switchTo(null);
    _shops = await _registry.shopsOf(user!.uid);
    notifyListeners();
  }

  /// In the cloud: marks the shop deleted, and takes the staff and the
  /// join code away.
  Future<void> _closeShop(ShopInfo shop) async {
    final members = await _shopDoc(shop.id)
        .collection('members')
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 20));
    await _fs
        .runTransaction((tx) async {
          tx.update(_shopDoc(shop.id), {
            'deletedAt': FieldValue.serverTimestamp(),
          });
          for (final member in members.docs) {
            if (member.id != shop.ownerUid) tx.delete(member.reference);
          }
          tx.delete(_fs.collection('joinCodes').doc(shop.joinCode));
        })
        .timeout(const Duration(seconds: 20));
  }

  /// Brings a deleted shop back (owner only). Staff must join again.
  Future<void> restoreShop(ShopInfo shop) async {
    _requireReady();
    await _fs
        .runTransaction((tx) async {
          tx.update(_shopDoc(shop.id), {'deletedAt': FieldValue.delete()});
          tx.set(_fs.collection('joinCodes').doc(shop.joinCode), {
            'shopId': shop.id,
          });
        })
        .timeout(const Duration(seconds: 20));
    await _switchTo(shop.copyWith(isDeleted: false));
  }

  void _requireOwner() {
    if (!isOwner) {
      throw const ShopSyncException('Only the shop owner can do this.');
    }
  }

  /// New details of the open shop: keep them on the phone, and use the
  /// name and phone in reminder messages.
  Future<void> _saveShopInfo(ShopInfo info) async {
    final int session = _session;
    _shop = info;
    await _registry.saveShop(user!.uid, info);
    _shops = await _registry.shopsOf(user!.uid);
    if (session != _session) return;
    final AppSettings s = SettingsController.instance.settings;
    if (s.shopName != info.name || s.shopPhone != info.phone) {
      await SettingsController.instance.update(
        s.copyWith(shopName: info.name, shopPhone: info.phone),
      );
    }
    notifyListeners();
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

  /// Changes how your name is shown to the others ("Bhai", "Ali").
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
          .catchError((Object e) => logError('Rename', e)),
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

  /// Signs out. The shop's khata closes: nobody can open it on this phone
  /// until this account signs in again. Changes not sent yet stay safe in
  /// its file and are sent then.
  Future<void> signOut() async {
    await _myRequestSub?.cancel();
    _myRequestSub = null;
    _pendingShopId = null;
    await _switchTo(null);
    await SignInService.instance.signOut();
    await _store.setActor(null);
    _shops = [];
    notifyListeners();
  }

  // ------------------------------------------------------ delete account

  /// Erases this account for good: every shop it owns (with the whole
  /// khata, for the staff too), its place in other people's shops, its
  /// shop files on this phone, and the sign-in itself.
  ///
  /// [confirm] asks who it is once more. False = cancelled, and nothing
  /// was erased. Safe to repeat if it was cut off half-way: the sign-in
  /// goes last, so the rest can always be finished.
  Future<bool> deleteAccount({Future<bool> Function()? confirm}) async {
    _requireReady();
    final User me = user!;
    if (!await (confirm ?? SignInService.instance.confirmIdentity)()) {
      return false;
    }
    const GetOptions server = GetOptions(source: Source.server);
    final list = await _online(() => _myShops(me.uid).get(server));
    if (_shop != null) await _switchTo(null);
    // Nothing may still be on its way to a shop that is being erased.
    await _online(_fs.waitForPendingWrites);
    for (final link in list.docs) {
      final ShopInfo? shop = await _online(() => _fetchShop(link.id));
      if (shop != null && shop.isOwner) {
        await _eraseShop(shop);
      } else if (shop != null) {
        final ref = _shopDoc(shop.id);
        await _online(
          () =>
              (_fs.batch()
                    ..delete(ref.collection('joinRequests').doc(me.uid))
                    ..delete(ref.collection('members').doc(me.uid)))
                  .commit(),
        );
      }
      await _online(link.reference.delete);
    }
    await _online(me.delete);
    await cancelJoin();
    for (final String file in await _registry.forgetAccount(me.uid)) {
      await AppDatabase.file(file).deleteFile();
    }
    await signOut();
    return true;
  }

  /// Erases one shop of mine: first closed for everyone, then its khata,
  /// and the shop itself last.
  Future<void> _eraseShop(ShopInfo shop) async {
    if (!shop.isDeleted) await _closeShop(shop);
    final DocumentReference<Map<String, dynamic>> ref = _shopDoc(shop.id);
    for (final String name in [
      CloudCollections.entryVersions,
      CloudCollections.promises,
      CloudCollections.customers,
      'joinRequests',
    ]) {
      while (true) {
        final page = await _online(
          () => ref
              .collection(name)
              .limit(300)
              .get(const GetOptions(source: Source.server)),
        );
        if (page.docs.isEmpty) break;
        final WriteBatch batch = _fs.batch();
        for (final doc in page.docs) {
          batch.delete(doc.reference);
        }
        await _online(batch.commit);
      }
    }
    await _online(
      () =>
          (_fs.batch()
                ..delete(ref.collection('members').doc(shop.ownerUid))
                ..delete(ref))
              .commit(),
    );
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
      await _store.drainOutbox(inShop: inShop, onPart: _push);
    } catch (error, stack) {
      logError('Sync: could not send changes', error, stack);
    }
  });

  /// Sends again everything the cloud has not confirmed yet.
  Future<void> _resendUnconfirmed() => _locked(() async {
    if (!inShop) return;
    try {
      _push(await _store.unsentWrites(user!.uid));
    } catch (error, stack) {
      logError('Sync: could not resend', error, stack);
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
    final int session = _session;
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
            (_) => _confirmed(write, session),
            onError: (Object error) =>
                _notConfirmed(ref, write, error, session),
          );
    }
    _status = SyncStatus.pending;
    notifyListeners();
  }

  /// The cloud has this document now.
  Future<void> _confirmed(CloudWrite write, int session) async {
    // Another khata is open now. This one checks again when it opens.
    if (session != _session) return;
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
  Future<void> _notConfirmed(
    DocumentReference<Map<String, dynamic>> ref,
    CloudWrite write,
    Object error,
    int session,
  ) async {
    // Refused although it IS in the cloud: either the other phone's NEWER
    // change is there (the newer one wins on both phones), or someone
    // else already sent this very version. Nothing is lost.
    final bool alreadyThere =
        error is FirebaseException &&
        error.code == 'permission-denied' &&
        await _isInCloud(ref);
    if (session != _session) return;
    if (alreadyThere) {
      await _confirmed(write, session);
      return;
    }
    logError('Sync: ${write.collection} refused', error);
    _failedThisRound = true;
    _lastError = '$error';
    _status = SyncStatus.error;
    _planRecovery();
    await _oneLessWaiting();
  }

  Future<bool> _isInCloud(DocumentReference<Map<String, dynamic>> ref) async {
    try {
      return (await ref.get(const GetOptions(source: Source.server))).exists;
    } catch (error, stack) {
      logError('Sync: is it in the cloud?', error, stack);
      return false;
    }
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
      if (!_failedThisRound && !_needsRecovery) _retry.worked();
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
    final int run = ++_listenRun;
    await _stopListening();
    if (!inShop || run != _listenRun) return;
    final int session = _session;
    _status = _waiting > 0 ? SyncStatus.pending : SyncStatus.synced;

    _subscriptions.add(
      _shopRef
          .collection('members')
          .snapshots()
          .listen(
            (snap) {
              if (session != _session) return;
              // Removed by the owner? (Only trust the server, not the cache.)
              if (!snap.metadata.isFromCache &&
                  !snap.docs.any((doc) => doc.id == user?.uid)) {
                _removedFromShop(session);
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
              unawaited(_saveMembers(session));
              notifyListeners();
            },
            onError: (Object error) {
              // Not a member any more: the cloud refuses to show the members.
              if (error is FirebaseException &&
                  error.code == 'permission-denied') {
                _removedFromShop(session);
              } else {
                _onListenError(error);
              }
            },
          ),
    );
    _subscriptions.add(
      _shopRef.snapshots().listen((snap) {
        final Map<String, dynamic>? data = snap.data();
        if (data == null || session != _session) return;
        final ShopInfo info = ShopInfo.fromCloud(snap.id, data, me: user!.uid);
        // Deleted on the owner's other phone.
        if (info.isDeleted && !snap.metadata.isFromCache) {
          unawaited(_closeDeletedShop(info, session));
          return;
        }
        unawaited(_saveShopInfo(info));
        _listenForRequestsIfOwner();
      }, onError: _onListenError),
    );
    _listenForRequestsIfOwner();
    unawaited(_listenToKhata(session, run));
  }

  /// Goes up each time listening starts again, so an earlier start that
  /// is still busy stops instead of listening twice.
  int _listenRun = 0;

  /// Saved in the lock, so it can only land in this shop's own file.
  Future<void> _saveMembers(int session) => _locked(() async {
    if (session != _session) return;
    await _store.setMeta(
      'members',
      jsonEncode([for (final m in _members.values) m.toJson()]),
    );
    await _store.setMeta('knownNames', jsonEncode(_knownNames));
  });

  /// Listens for customers, promises and entries. The first time on this
  /// phone they are fetched one after the other (an entry needs its
  /// customer), and the khata opens when all have arrived.
  Future<void> _listenToKhata(int session, int run) async {
    try {
      for (final String collection in [
        CloudCollections.customers,
        CloudCollections.promises,
        CloudCollections.entryVersions,
      ]) {
        final int cursor =
            int.tryParse(await _store.meta('cursor.$collection') ?? '') ?? 0;
        if (session != _session || run != _listenRun) return;
        final bool firstTime = !_loaded;
        final Completer<void> arrived = Completer();
        _subscriptions.add(
          _shopRef
              .collection(collection)
              .where(
                'server_at',
                isGreaterThanOrEqualTo: Timestamp.fromMillisecondsSinceEpoch(
                  cursor,
                ),
              )
              // The first time we must also hear "that was everything".
              .snapshots(includeMetadataChanges: firstTime)
              .listen((snap) async {
                final bool saved = await _onSnapshot(collection, snap, session);
                if (saved && !snap.metadata.isFromCache) {
                  if (!arrived.isCompleted) arrived.complete();
                  if (_waiting == 0 && !_needsRecovery) _retry.worked();
                }
              }, onError: _onListenError),
        );
        if (firstTime) await arrived.future;
        if (session != _session || run != _listenRun) return;
      }
      if (!_loaded) {
        await _locked(() async {
          if (session != _session) return;
          await _store.setMeta('loaded', '1');
          await _readKhataState();
        });
        DataChanges.instance.notify();
        notifyListeners();
      }
    } catch (error) {
      _onListenError(error);
    }
  }

  void _removedFromShop(int session) {
    if (session != _session || _switching) return;
    final ShopInfo shop = _shop!;
    _notice = 'You are no longer in ${shop.name}.';
    unawaited(() async {
      await _registry.markRemoved(shop.id, user!.uid);
      await _switchTo(null);
      _shops = await _registry.shopsOf(user!.uid);
      notifyListeners();
    }());
  }

  Future<void> _closeDeletedShop(ShopInfo info, int session) async {
    if (session != _session || _switching) return;
    _notice = '${info.name} was deleted.';
    await _registry.saveShop(user!.uid, info);
    await _switchTo(null);
    _shops = await _registry.shopsOf(user!.uid);
    notifyListeners();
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
        }, onError: (Object e) => logError('Join requests', e));
  }

  void _onListenError(Object error) {
    logError('Sync listener', error);
    _lastError = '$error';
    _status = SyncStatus.error;
    _planRecovery();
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

  /// Saves what arrived. False if it could not be saved.
  Future<bool> _onSnapshot(
    String collection,
    QuerySnapshot<Map<String, dynamic>> snap,
    int session,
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
    if (docs.isEmpty) return true;

    return _locked(() async {
      if (session != _session) return false;
      try {
        // Send this phone's own waiting changes first.
        final List<CloudWrite> mine = await _store.drainOutbox(inShop: true);
        _push(mine);

        ApplyResult result = await _apply(collection, docs);
        if (result.missingCustomers.isNotEmpty) {
          // An entry arrived before its customer: fetch the customer.
          final Set<String> deleted = await _fetchCustomers(
            result.missingCustomers,
          );
          result = await _apply(collection, docs, deleted: deleted);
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
        return true;
      } catch (error, stack) {
        // Not lost: the place we got to is not moved, so listening again
        // brings the same changes once more.
        logError('Sync: save changes from the cloud', error, stack);
        _lastError = '$error';
        _status = SyncStatus.error;
        _planRecovery();
        notifyListeners();
        return false;
      }
    });
  }

  Future<ApplyResult> _apply(
    String collection,
    List<(String, Map<String, Object?>, int)> docs, {
    Set<String> deleted = const {},
  }) {
    final List<(String, Map<String, Object?>)> items = [
      for (final (String id, Map<String, Object?> data, _) in docs) (id, data),
    ];
    switch (collection) {
      case CloudCollections.customers:
        return _store.applyBatch(customers: items);
      case CloudCollections.promises:
        return _store.applyBatch(promises: items, deletedCustomers: deleted);
      default:
        return _store.applyBatch(versions: items, deletedCustomers: deleted);
    }
  }

  /// Fetches customers an entry needs. Returns the ones that are deleted.
  Future<Set<String>> _fetchCustomers(Set<String> uids) async {
    final Set<String> deleted = {};
    final List<(String, Map<String, Object?>)> found = [];
    for (final String uid in uids) {
      try {
        final DocumentSnapshot<Map<String, dynamic>> doc = await _shopRef
            .collection(CloudCollections.customers)
            .doc(uid)
            .get();
        final Map<String, dynamic>? data = doc.data();
        if (data?['deleted'] == true) deleted.add(uid);
        if (data != null) found.add((uid, data));
      } catch (error, stack) {
        logError('Sync: customer not available yet', error, stack);
      }
    }
    if (found.isNotEmpty) await _store.applyBatch(customers: found);
    return deleted;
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
    } catch (error, stack) {
      logError('Read the saved members', error, stack);
      return {};
    }
  }

  Map<String, String> _decodeNames(String? json) {
    if (json == null) return {};
    try {
      return (jsonDecode(json) as Map<String, dynamic>).map(
        (uid, name) => MapEntry(uid, '$name'),
      );
    } catch (error, stack) {
      logError('Read the saved names', error, stack);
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
