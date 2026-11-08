import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/session.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'approvals_screen.dart';
import 'crew_screen.dart';
import 'employment_history_screen.dart';
import 'team_screen.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  Future<void> _logout(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Akhiri sesi demo?'),
        content: const Text('Semua yang Anda catat di sesi ini dihapus, termasuk data wajah. Contoh data kembali seperti semula di sesi berikutnya.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Keluar', style: TextStyle(color: AppColors.red))),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final s = context.read<Session>();
    if (s.pending.isNotEmpty) {
      final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Ada presensi belum terkirim'),
          content: Text('${s.pending.length} catatan presensi offline belum tersinkron dan akan ikut terhapus.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Tetap keluar', style: TextStyle(color: AppColors.red))),
          ],
        ),
      );
      if (go != true || !context.mounted) return;
    }
    Navigator.of(context).popUntil((r) => r.isFirst);
    await s.logout();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final e = s.employee;
    final projects = s.myProjects.map((p) => p.name).join(', ');
    final days = (e?.workDays ?? const []).map((d) => Fmt.daysShort[d - 1]).join(', ');
    return SafeArea(
      bottom: false,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 20), children: [
        const Text('Profil', style: T.h1),
        const SizedBox(height: 16),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              AvatarInitials(e?.name ?? s.person?.name ?? '', size: 50),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e?.name ?? s.person?.name ?? '', style: T.h3),
                  const SizedBox(height: 2),
                  Text([e?.employeeNo, e?.position].where((x) => x != null && x.isNotEmpty).join(' · '), style: T.small),
                ]),
              ),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              Pill(e?.isActive == true ? 'Karyawan aktif' : 'Nonaktif', tone: Tone.success, icon: Icons.verified_rounded),
              if (s.isSupervisor) const Pill('Atasan', tone: Tone.info, icon: Icons.supervisor_account_outlined),
              if (s.isMandor) const Pill('Mandor', tone: Tone.info, icon: Icons.engineering_outlined),
            ]),
            const SizedBox(height: 10),
            const Divider(height: 1, color: AppColors.divider),
            const SizedBox(height: 6),
            KV('Perusahaan', s.company?.name ?? s.person?.employment?.companyName ?? '-'),
            KV('Lokasi kerja', projects.isEmpty ? '-' : projects),
            KV('Atasan', e?.supervisorName ?? 'Admin perusahaan'),
            KV('Presensi', e == null ? '-' : e.policy.label),
            if (e != null && e.policy != AttendancePolicy.none) ...[
              KV('Jadwal kerja', '${Fmt.hhmm(e.scheduleStart)}–${Fmt.hhmm(e.scheduleEnd)} WIB'),
              KV('Hari kerja', days.isEmpty ? '-' : days),
            ],
            KV('Akun', s.person?.email ?? '-'),
          ]),
        ),
        if (s.isSupervisor) ...[
          const SizedBox(height: 18),
          Text('SEBAGAI ATASAN', style: T.tiny.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.6, color: AppColors.textMuted)),
          const SizedBox(height: 8),
          _LinkCard(
            icon: Icons.fact_check_outlined,
            title: 'Persetujuan',
            subtitle: s.pendingApprovals > 0 ? '${s.pendingApprovals} pengajuan menunggu keputusan Anda' : 'Izin, sakit, absen darurat dan lembur tim',
            badge: s.pendingApprovals,
            highlighted: true,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ApprovalsScreen())),
          ),
          const SizedBox(height: 8),
          _LinkCard(
            icon: Icons.groups_2_outlined,
            title: 'Tim saya',
            subtitle: '${s.team.length} anggota · kehadiran hari ini',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TeamScreen())),
          ),
        ],
        if (s.isMandor) ...[
          const SizedBox(height: 18),
          Text('SEBAGAI MANDOR', style: T.tiny.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.6, color: AppColors.textMuted)),
          const SizedBox(height: 8),
          _LinkCard(
            icon: Icons.groups_outlined,
            title: 'Kru Saya',
            subtitle: 'Absensi harian tukang, kenek dan laden',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CrewScreen())),
          ),
        ],
        const SizedBox(height: 18),
        _LinkCard(
          icon: Icons.history_rounded,
          title: 'Riwayat pekerjaan',
          subtitle: 'Perusahaan sebelumnya dan riwayat presensinya',
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const EmploymentHistoryScreen())),
        ),
        const SizedBox(height: 14),
        const Text('Perubahan data karyawan dapat diajukan melalui admin perusahaan.', style: T.small),
        const SizedBox(height: 14),
        SecondaryButton(
          label: 'Keluar',
          icon: Icons.logout_rounded,
          fg: AppColors.red,
          bg: AppColors.redSoft,
          border: AppColors.redLine,
          onPressed: () => _logout(context),
        ),
        const SizedBox(height: 16),
        const Center(child: Text('Presentia Demo · Data sesi tidak disimpan', style: T.tiny)),
      ]),
    );
  }
}

class _LinkCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final int badge;
  final bool highlighted;
  const _LinkCard({required this.icon, required this.title, required this.subtitle, required this.onTap, this.badge = 0, this.highlighted = false});

  @override
  Widget build(BuildContext context) => AppCard(
        color: highlighted ? AppColors.primaryTint : Colors.white,
        borderColor: highlighted ? AppColors.primaryLine : AppColors.border,
        onTap: onTap,
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          IconBox(icon, size: 36, bg: highlighted ? Colors.white : AppColors.primarySoft),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: T.label),
              const SizedBox(height: 2),
              Text(subtitle, style: T.small),
            ]),
          ),
          if (badge > 0) ...[Pill('$badge', tone: Tone.warning), const SizedBox(width: 4)],
          const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
        ]),
      );
}
