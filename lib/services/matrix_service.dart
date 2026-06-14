import 'package:flutter/foundation.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' show join;

import '../utils/voice_participants.dart' show kCallMemberEventType;

class MatrixService {
  MatrixService._internal();

  static final MatrixService instance = MatrixService._internal();

  late final Client client;
  LiveKitBackend? liveKit;
  bool _livekitInitialized = false;
  bool _initialized = false;

  /// Bump to notify listeners that the user's own profile (avatar, display name) changed.
  final profileChanged = ValueNotifier<int>(0);
  void notifyProfileChanged() => profileChanged.value++;

  Future<void> init() async {
    if (_initialized) {
      return;
    }
    // Get app documents directory
    final dir = await getApplicationDocumentsDirectory();
    final dbPath = join(dir.path, "havok_matrix.db");

    // Open sqflite database
    final sqfliteDatabase = await openDatabase(dbPath, version: 1);
    // Initialize Matrix database
    final database = await MatrixSdkDatabase.init(
      "Havok",
      database: sqfliteDatabase,
    );
    client = Client("Havok", database: database);
    _initialized = true;

    // DEBUG: instrument MSC3401 call.member flow so we can see whether the
    // server delivers remote-user state events in sync and whether the SDK
    // actually stores them in room.states.
    if (kDebugMode) {
      client.onSync.stream.listen((sync) {
        final joined = sync.rooms?.join;
        if (joined == null) return;
        for (final entry in joined.entries) {
          final state = entry.value.state ?? const <MatrixEvent>[];
          final timeline =
              entry.value.timeline?.events ?? const <MatrixEvent>[];
          final msc = [
            ...state
                .where((e) => e.type == kCallMemberEventType)
                .map((e) => ('state', e)),
            ...timeline
                .where((e) => e.type == kCallMemberEventType)
                .map((e) => ('timeline', e)),
          ];
          if (msc.isEmpty) continue;
          final room = client.getRoomById(entry.key);
          debugPrint(
            '[voice-debug] SYNC room=${entry.key} partial=${room?.partial} '
            'msc3401_events=${msc.length}',
          );
          for (final (bucket, ev) in msc) {
            debugPrint(
              '[voice-debug]   from=$bucket stateKey=${ev.stateKey} '
              'sender=${ev.senderId} content=${ev.content}',
            );
          }
        }
      });
      client.onRoomState.stream.listen((e) {
        if (e.state.type != kCallMemberEventType) return;
        final room = client.getRoomById(e.roomId);
        final stateMap = room?.states[kCallMemberEventType];
        debugPrint(
          '[voice-debug] STORED room=${e.roomId} stateKey=${e.state.stateKey} '
          'partial=${room?.partial} stateMapSize=${stateMap?.length} '
          'keys=${stateMap?.keys.toList()}',
        );
      });
    }
  }

  Future<void> connectToHomeserver(String homeserverUrl) async {
    await init();
    await client.checkHomeserver(Uri.parse(homeserverUrl));
  }

  Future<void> registerUser({
    required String username,
    required String password,
    AuthenticationData? auth,
  }) async {
    // Register with inhibit_login so the server only creates the account
    // and does not try to return a session. Some servers don't include
    // access_token/device_id in the registration response for token-based
    // flows, which makes the SDK's Client.register() wrapper throw
    // "Registered but token, device ID, user ID or homeserver is null"
    // even though the account was created. Doing an explicit login right
    // after sidesteps that entirely.
    try {
      await client.register(
        username: username,
        password: password,
        auth: auth,
        inhibitLogin: true,
        initialDeviceDisplayName: 'Havok',
      );
    } on Exception catch (e) {
      if (!e.toString().contains('Registered but')) rethrow;
    }
    await loginWithPassword(username: username, password: password);
  }

  // Start sync FIRST so accountData gets populated before crypto ops
  Future<void> loginWithPassword({
    required String username,
    required String password,
  }) async {
    await client.login(
      LoginType.mLoginPassword,
      identifier: AuthenticationUserIdentifier(user: username),
      password: password,
    );
    client.backgroundSync = true;
    // Encryption setup runs in background after first sync completes
    _setupEncryptionAfterSync(password: password);
    // LiveKit failure shouldn't prevent sync from working
    try {
      await initLiveKit();
    } catch (e) {
      debugPrint('LiveKit initialization failed: $e');
    }
  }

  Future<bool> restoreSession() async {
    await init();
    await client.init();
    if (client.isLogged()) {
      client.backgroundSync = true;
      _setupEncryptionAfterSync();
      try {
        await initLiveKit();
      } catch (e) {
        debugPrint('LiveKit initialization failed: $e');
      }
      return true;
    }
    return false;
  }

  Future<void> logout() async {
    await client.logout();
  }

  // Fix #10: Check for null URL before creating LiveKitBackend
  Future<void> initLiveKit() async {
    if (_livekitInitialized) return;

    final liveKitURL = await getLiveKitURL();
    if (liveKitURL == null) {
      debugPrint('No LiveKit URL found, voice features will be unavailable');
      return;
    }
    liveKit = LiveKitBackend(
      livekitServiceUrl: liveKitURL,
      livekitAlias: 'livekit',
    );
    _livekitInitialized = true;
  }

  /// Resets LiveKit state only. Database/client remain initialized.
  void reset() {
    liveKit = null;
    _livekitInitialized = false;
  }

  // Fix #8: Wrap getWellknown in try-catch
  Future<String?> getLiveKitURL() async {
    try {
      final wellKnown = await client.getWellknown();
      final rtcFoci = wellKnown.additionalProperties.tryGet(
        "org.matrix.msc4143.rtc_foci",
      );
      if (rtcFoci is List && rtcFoci.isNotEmpty) {
        final liveKitEntry = rtcFoci.firstWhere(
          (e) => e['type'] == 'livekit',
          orElse: () => null,
        );

        if (liveKitEntry != null) {
          return liveKitEntry['livekit_service_url'] as String?;
        } else {
          debugPrint('No LiveKit entry found in well-known');
        }
      } else {
        debugPrint('RTC foci is empty or missing in well-known');
      }
    } catch (e) {
      debugPrint('Failed to fetch well-known: $e');
    }
    return null;
  }

  void _setupEncryptionAfterSync({String? password}) {
    _doEncryptionSetup(password: password).catchError((e) {
      debugPrint('Background encryption setup failed: $e');
    });
  }

  Future<void> _doEncryptionSetup({String? password}) async {
    // Wait for first sync (accountData must be populated before crypto ops)
    debugPrint('Waiting for first sync before encryption setup...');
    await client.onSyncStatus.stream
        .firstWhere((s) => s.status == SyncStatus.finished)
        .timeout(const Duration(seconds: 30));
    debugPrint('First sync finished, setting up encryption...');

    try {
      await client.updateUserDeviceKeys();
    } catch (e) {
      debugPrint('updateUserDeviceKeys failed: $e');
    }

    await _bootstrapCrossSigning(password: password);
  }

  Future<void> _bootstrapCrossSigning({String? password}) async {
    try {
      final state = await client.getCryptoIdentityState();
      debugPrint('Crypto identity state: initialized=${state.initialized}, connected=${state.connected}');

      if (!state.initialized) {
        // Listen for UIA requests and auto-complete with password
        final uiaSub = client.onUiaRequest.stream.listen((uia) {
          if (password != null && uia.nextStages.contains(AuthenticationTypes.password)) {
            uia.completeStage(AuthenticationPassword(
              session: uia.session,
              password: password,
              identifier: AuthenticationUserIdentifier(user: client.userID!),
            ));
          } else {
            debugPrint('UIA requested but no password available or unsupported stage: ${uia.nextStages}');
            uia.cancel();
          }
        });

        try {
          await client.initCryptoIdentity(
            setupMasterKey: true,
            setupSelfSigningKey: true,
            setupUserSigningKey: true,
            setupOnlineKeyBackup: false,
          );
          debugPrint('Cross-signing bootstrapped and device self-signed');
        } finally {
          await uiaSub.cancel();
        }
      } else if (!state.connected) {
        debugPrint('Cross-signing initialized but device not connected — needs verification from another device or recovery key');
      }
    } catch (e) {
      debugPrint('Cross-signing setup failed: $e');
    }
  }

  bool get isLoggedIn => client.isLogged();
  bool get encryptionEnabled => client.encryptionEnabled;
}
