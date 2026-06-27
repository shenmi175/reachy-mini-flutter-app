import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'src/app/reachy_mini_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (!kIsWeb && Platform.isWindows) {
    await windowManager.ensureInitialized();
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(
        size: Size(1440, 980),
        center: true,
        backgroundColor: Colors.transparent,
        skipTaskbar: false,
        titleBarStyle: TitleBarStyle.normal,
      ),
      () async {
        await windowManager.setTitle('Reachy Mini Control');
        await windowManager.setMinimumSize(const Size(1080, 720));
        await windowManager.show();
        await windowManager.focus();
      },
    );
  }

  runApp(const ReachyMiniApp());
}
