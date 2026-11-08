import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../data/session.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'history_detail_screens.dart';
import 'review_request_screen.dart';

/// Persetujuan untuk atasan: pengajuan bawahan langsung (izin, sakit, absen darurat, lembur).
class ApprovalsScreen extends StatefulWidget {
  const ApprovalsScreen({super.key});

  @override
  State<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends State<ApprovalsScreen> {
  RequestType? _type;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final all = s.approvals.where((r) => r.employeeId != s.employee?.id && (_type == null || r.type == _type)).toList();
    final cutoff = DateTime.now().subtract(const Duration(days: 30));
    final waiting = all.where((r) => r.status == RequestStatus.menunggu).toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final decided = all.where((r) => r.status != RequestStatus.menunggu && r.createdAt.isAfter(cutoff)).toList()
      ..sort((a, b) => (b.reviewedAt ?? b.createdAt).compareTo(a.reviewedAt ?? a.createdAt));

    void open(LeaveRequest r) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReviewRequestScreen(request: r)));

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          ScreenHeader(title: 'Persetujuan', subtitle: s.company?.name ?? '', back: true),
          SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
              _chip('Semua', _type == null, () => setState(() => _type = null)),
              for (final t in RequestType.values) _chip(t.label, _type == t, () => setState(() => _type = t)),
            ]),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), children: [
              SectionTitle('Menunggu keputusan', trailing: waiting.isEmpty ? null : Pill('${waiting.length}', tone: Tone.warning)),
              if (waiting.isEmpty)
                const AppCard(child: Text('Tidak ada pengajuan yang menunggu.', style: T.bodyMuted))
              else
                for (final r in waiting) ...[RequestCard(r, showName: true, onTap: () => open(r)), const SizedBox(height: 8)],
              const SizedBox(height: 18),
              const SectionTitle('Sudah diputuskan'),
              if (decided.isEmpty)
                const AppCard(child: Text('Belum ada keputusan dalam 30 hari terakhir.', style: T.bodyMuted))
              else
                for (final r in decided) ...[RequestCard(r, showName: true, onTap: () => open(r)), const SizedBox(height: 8)],
              const FooterNote('Menampilkan semua yang menunggu dan keputusan 30 hari terakhir.'),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) => onTap(),
          labelStyle: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: selected ? AppColors.primary : AppColors.text),
          selectedColor: AppColors.primarySoft,
          backgroundColor: Colors.white,
          side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
          showCheckmark: false,
        ),
      );
}
