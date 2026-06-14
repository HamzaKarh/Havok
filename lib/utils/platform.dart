import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

final bool isDesktopPlatform =
    !kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS);
