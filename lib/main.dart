import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:havok/screens/homeserver_selection.dart';
import 'package:havok/utils/audio_trim.dart';
import 'package:havok/utils/platform.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:flutter_vodozemac/flutter_vodozemac.dart' as vod;
import 'package:window_manager/window_manager.dart';


Future<void> main() async {
  // Initialize FFI
  WidgetsFlutterBinding.ensureInitialized();

  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  await vod.init();
  await configureAudioSession();

  if (isDesktopPlatform) {
    await windowManager.ensureInitialized();
    await windowManager.setPreventClose(true);
  }

  // Warm ffmpeg/ffprobe detection so the soundboard UI can render its
  // status without a per-open subprocess spawn. Result is cached for the
  // life of the process.
  unawaited(AudioTrim.toolsAvailable().then((ok) {
    if (!ok) {
      debugPrint(
        '[Havok] ffmpeg/ffprobe not available — soundboard features '
        'will be disabled. Drop binaries into assets/bin/ or install '
        'system ffmpeg.',
      );
    }
  }));

  runApp(const HavokApp());
}

class HavokApp extends StatelessWidget {
  const HavokApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: AppColors.background,
        useMaterial3: true,
        fontFamily: "Inter",
      ),
      home: const HomeserverSelectionPage(),
    );
  }
}

Future<void> configureAudioSession() async {
  final session = await AudioSession.instance;
  await session.configure(AudioSessionConfiguration(
    avAudioSessionCategory: AVAudioSessionCategory.playAndRecord,
    avAudioSessionCategoryOptions:
    AVAudioSessionCategoryOptions.allowBluetooth |
    AVAudioSessionCategoryOptions.defaultToSpeaker,
    avAudioSessionMode: AVAudioSessionMode.voiceChat,
    avAudioSessionRouteSharingPolicy:
    AVAudioSessionRouteSharingPolicy.defaultPolicy,
    avAudioSessionSetActiveOptions: AVAudioSessionSetActiveOptions.none,
    androidAudioAttributes: AndroidAudioAttributes(
      contentType: AndroidAudioContentType.speech,
      flags: AndroidAudioFlags.none,
      usage: AndroidAudioUsage.voiceCommunication,
    ),
    androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
    androidWillPauseWhenDucked: true,
  ));
}

class AppColors {
  static const background = Color(0xFF1E1F22);
  static const sidebar = Color(0xFF2A2C31);
  static const chatBackground = Color(0xFF323439);
  static const inputBackground = Color(0xFF3A3C42);
  static const inputField = Color(0xFF42444B);
  static const accent = Color(0xFF8B1A1A);
  static const textPrimary = Colors.white;
  static const textSecondary = Colors.grey;
  static const hoverBackground = Color(0xFF35373C);
  static const surfaceDark = Color(0xFF232428);
  static const cardBackground = Color(0xFF36393F);
  static const deepBackground = Color(0xFF111214);
  static const speakingIndicator = Color(0xFF43B581);
  static final pingGood = Colors.green.shade400;
  static final pingWarn = Colors.yellow.shade600;
  static final pingBad = Colors.red.shade400;
}

/// Default button style for dialogs/popups that should show a click cursor on
/// hover. Reused across soundboard dialogs and any future similar surfaces.
const ButtonStyle kClickCursorStyle = ButtonStyle(
  mouseCursor: WidgetStatePropertyAll(SystemMouseCursors.click),
);