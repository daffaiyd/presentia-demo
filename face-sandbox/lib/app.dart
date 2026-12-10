import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'core/theme.dart';
import 'data/sandbox_store.dart';
import 'screens/main_shell.dart';

class FaceSandboxApp extends StatelessWidget {
  final ThemeController theme;
  final SandboxStore store;
  final int initialTab;

  const FaceSandboxApp({
    super.key,
    required this.theme,
    required this.store,
    this.initialTab = 0,
  });

  @override
  Widget build(BuildContext context) => MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeController>.value(value: theme),
          ChangeNotifierProvider<SandboxStore>.value(value: store),
        ],
        child: Consumer<ThemeController>(
          builder: (context, tc, _) => MaterialApp(
            title: 'Presentia Face Sandbox',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: tc.mode,
            builder: (context, child) {
              final dark = Theme.of(context).brightness == Brightness.dark;
              AppColors.setDark(dark);
              SystemChrome.setSystemUIOverlayStyle(AppTheme.overlayStyle(dark));
              return child ?? const SizedBox.shrink();
            },
            home: MainShell(initialTab: initialTab),
          ),
        ),
      );
}
