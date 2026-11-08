import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/theme.dart';
import 'data/session.dart';
import 'screens/demo_settings_screen.dart';
import 'screens/face_enroll_screen.dart';
import 'screens/main_shell.dart';
import 'widgets/common.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();

class PresentiaApp extends StatelessWidget {
  const PresentiaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Presentia Demo',
      debugShowCheckedModeBanner: false,
      navigatorKey: rootNavigatorKey,
      theme: AppTheme.light(),
      home: const _RootGate(),
    );
  }
}

/// Memilih layar utama sesuai tahap sesi.
///
/// Pergantian tahap sengaja tanpa animasi: layar lama harus langsung dilepas. Dengan transisi,
/// layar lama ikut dibangun ulang setelah data sesi dikosongkan (mis. sesudah keluar) dan gagal.
class _RootGate extends StatefulWidget {
  const _RootGate();

  @override
  State<_RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<_RootGate> {
  AppStage? _last;

  @override
  Widget build(BuildContext context) {
    final stage = context.select<Session, AppStage>((s) => s.stage);
    if (_last == AppStage.ready && stage != AppStage.ready) {
      // Tutup layar yang dibuka di atas beranda (scan, detail, dll.) milik sesi sebelumnya.
      WidgetsBinding.instance.addPostFrameCallback((_) => rootNavigatorKey.currentState?.popUntil((r) => r.isFirst));
    }
    _last = stage;
    final Widget child = switch (stage) {
      AppStage.loading => const _Splash(),
      AppStage.signedOut => const DemoSettingsScreen(),
      AppStage.needsFace => const FaceEnrollScreen(),
      AppStage.ready => const MainShell(),
    };
    return KeyedSubtree(key: ValueKey(stage), child: child);
  }
}

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  Widget build(BuildContext context) => const Scaffold(
        backgroundColor: AppColors.bg,
        body: Center(child: PresentiaLogo()),
      );
}
