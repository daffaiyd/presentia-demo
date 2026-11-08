import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../data/session.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'emergency_screen.dart';
import 'face_scan_screen.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'profile_screen.dart';
import 'request_status_screen.dart';

/// Memulai presensi (masuk / pindah / pulang). Tanpa [action], memakai aksi utama saat ini.
void startAttendance(BuildContext context, [AttendanceAction? action]) {
  final s = context.read<Session>();
  final a = action ?? s.nextAction;
  if (a == null) {
    showSnack(context, s.blockReason ?? 'Presensi belum bisa dilakukan.');
    return;
  }
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => FaceScanScreen(action: a)));
}

void startEmergency(BuildContext context) {
  final s = context.read<Session>();
  final pending = s.pendingEmergencyToday;
  if (pending != null) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => RequestStatusScreen(request: pending)));
    return;
  }
  final e = s.employee;
  if (e == null) return;
  if (e.policy == AttendancePolicy.none) {
    showSnack(context, 'Presensi tidak diwajibkan untuk Anda.');
    return;
  }
  if (e.policy == AttendancePolicy.flexible) {
    showSnack(context, 'Kebijakan presensi Anda fleksibel: absen biasa bisa dilakukan dari mana saja.');
    return;
  }
  if (s.leaveToday != null) {
    showSnack(context, 'Anda tercatat ${s.leaveToday!.title.toLowerCase()} hari ini.');
    return;
  }
  if (s.currentShift == null && s.todayShift != null) {
    showSnack(context, 'Presensi hari ini sudah lengkap.');
    return;
  }
  if (s.locState != LocState.ok || s.position == null) {
    showSnack(context, 'Lokasi Anda dibutuhkan untuk Absen Darurat.');
    return;
  }
  if (s.projectHere() != null) {
    showSnack(context, 'Anda berada dalam radius lokasi kerja. Gunakan presensi biasa.');
    return;
  }
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => EmergencyScreen(kind: s.emergencyKind)));
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  int _tab = 0; // 0 beranda, 1 riwayat, 2 profil (presensi dimulai dari tombol di Beranda)

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) context.read<Session>().onResume();
  }

  @override
  Widget build(BuildContext context) {
    final badge = context.select<Session, int>((s) => s.pendingApprovals);
    return Scaffold(
      body: IndexedStack(index: _tab, children: [
        HomeScreen(onOpenProfile: () => setState(() => _tab = 2)),
        const HistoryScreen(),
        const ProfileScreen(),
      ]),
      bottomNavigationBar: _BottomBar(current: _tab, onTap: (i) => setState(() => _tab = i), profileBadge: badge),
    );
  }
}

class _BottomBar extends StatelessWidget {
  final int current;
  final ValueChanged<int> onTap;
  final int profileBadge;
  const _BottomBar({required this.current, required this.onTap, this.profileBadge = 0});

  static const _icons = [
    (Icons.home_outlined, Icons.home_rounded, 'Beranda'),
    (Icons.insert_chart_outlined_rounded, Icons.insert_chart_rounded, 'Riwayat'),
    (Icons.person_outline_rounded, Icons.person_rounded, 'Profil'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: AppColors.border))),
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom),
      height: 62 + MediaQuery.of(context).padding.bottom,
      child: Row(children: [
        for (var i = 0; i < _icons.length; i++)
          Expanded(
            child: Semantics(
              label: _icons[i].$3,
              button: true,
              child: InkWell(
                onTap: () => onTap(i),
                child: Center(
                  child: Stack(clipBehavior: Clip.none, children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 48,
                      height: 34,
                      decoration: BoxDecoration(
                        color: current == i ? AppColors.primarySoft : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        current == i ? _icons[i].$2 : _icons[i].$1,
                        size: 22,
                        color: current == i ? AppColors.primary : AppColors.textFaint,
                      ),
                    ),
                    if (i == 2 && profileBadge > 0)
                      Positioned(
                        right: 4,
                        top: -2,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(color: AppColors.amber, borderRadius: BorderRadius.circular(9), border: Border.all(color: Colors.white, width: 1.5)),
                          child: Text('$profileBadge', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white)),
                        ),
                      ),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}
