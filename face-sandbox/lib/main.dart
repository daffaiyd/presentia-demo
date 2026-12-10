import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/theme.dart';
import 'data/sandbox_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  final theme = ThemeController();
  await theme.load();

  final store = SandboxStore();
  await store.load();

  runApp(FaceSandboxApp(theme: theme, store: store));
}
