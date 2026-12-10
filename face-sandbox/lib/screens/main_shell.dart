import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/sandbox_store.dart';
import 'home_screen.dart';

/// Kerangka utama sandbox dengan bilah navigasi bawah bergaya Presentia
/// untuk beralih antara verifikasi Lokal (on-device TFLite) dan Web API (server FastAPI).
class MainShell extends StatefulWidget {
  final int initialTab;
  const MainShell({super.key, this.initialTab = 0});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  late int _tab = widget.initialTab;

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: const [
          HomeScreen(backend: VerificationBackend.onDevice),
          HomeScreen(backend: VerificationBackend.webApi),
        ],
      ),
      bottomNavigationBar: _BottomBar(
        current: _tab,
        onTap: (i) => setState(() => _tab = i),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  final int current;
  final ValueChanged<int> onTap;
  const _BottomBar({required this.current, required this.onTap});

  static const _items = [
    (Icons.smartphone_outlined, Icons.smartphone_rounded, 'Lokal', 'nav-tab-local'),
    (Icons.cloud_outlined, Icons.cloud_rounded, 'Web API', 'nav-tab-api'),
  ];

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final bottomPad = MediaQuery.of(context).padding.bottom;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      padding: EdgeInsets.only(bottom: bottomPad),
      height: 66 + bottomPad,
      child: Row(children: [
        for (var i = 0; i < _items.length; i++)
          Expanded(
            child: Semantics(
              label: _items[i].$3,
              button: true,
              selected: current == i,
              child: InkWell(
                key: ValueKey(_items[i].$4),
                onTap: () => onTap(i),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
                      decoration: BoxDecoration(
                        color: current == i ? AppColors.primarySoft : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        current == i ? _items[i].$2 : _items[i].$1,
                        size: 21,
                        color: current == i ? AppColors.primary : AppColors.textFaint,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _items[i].$3,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: current == i ? FontWeight.w600 : FontWeight.w500,
                        color: current == i ? AppColors.primary : AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ]),
    );
  }
}
