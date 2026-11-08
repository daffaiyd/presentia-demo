import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/session.dart';
import '../models/crew.dart';
import '../widgets/common.dart';

/// Kru Saya: absensi harian kru mandor (tukang, kenek, laden) pengganti daftar hadir kertas.
/// Catatan ini milik mandor sendiri: tersimpan di akunnya dan tidak terlihat oleh admin perusahaan.
class CrewScreen extends StatefulWidget {
  const CrewScreen({super.key});

  @override
  State<CrewScreen> createState() => _CrewScreenState();
}

class _CrewScreenState extends State<CrewScreen> {
  late DateTime _date;
  late Stream<List<CrewWorker>> _crew;
  late Stream<CrewDay?> _dayStream;
  CrewDay? _day;

  @override
  void initState() {
    super.initState();
    _date = Fmt.dayOnly(DateTime.now());
    final s = context.read<Session>();
    _crew = s.repo!.watchCrew(s.person!.uid);
    _subscribe();
  }

  void _subscribe() {
    final s = context.read<Session>();
    _day = null;
    _dayStream = s.repo!.watchCrewDay(s.person!.uid, Fmt.dateKey(_date));
  }

  void _shift(int days) {
    final next = _date.add(Duration(days: days));
    if (next.isAfter(Fmt.dayOnly(DateTime.now()))) return;
    setState(() {
      _date = next;
      _subscribe();
    });
  }

  /// Lembar hari ini, dibuat bila belum ada (proyek diambil dari presensi mandor).
  CrewDay _sheet() {
    final existing = _day;
    if (existing != null) return existing;
    final s = context.read<Session>();
    final p = s.crewProject;
    return CrewDay(
      date: Fmt.dateKey(_date),
      companyId: s.cid.isEmpty ? null : s.cid,
      companyName: s.company?.name ?? s.ref?.companyName ?? '',
      projectId: p?.id,
      projectName: p?.name ?? '',
    );
  }

  void _save(CrewDay d) {
    final s = context.read<Session>();
    setState(() => _day = d);
    s.repo!.saveCrewDay(s.person!.uid, d);
  }

  void _mark(CrewWorker w, CrewStatus status) {
    final d = _sheet();
    final cur = d.entries[w.id];
    if (cur?.status == status) {
      // ketuk lagi pilihan yang sama untuk mengosongkan (belum dicatat)
      _save(d.withEntry(w.id, null));
      return;
    }
    _save(d.withEntry(
      w.id,
      cur == null ? CrewEntry(name: w.name, role: w.role, status: status) : cur.copyWith(status: status),
    ));
  }

  void _markAllPresent(List<CrewWorker> workers) {
    var d = _sheet();
    for (final w in workers) {
      if (!d.entries.containsKey(w.id)) d = d.withEntry(w.id, CrewEntry(name: w.name, role: w.role, status: CrewStatus.hadir));
    }
    _save(d);
  }

  Future<void> _editDetails(CrewWorker w) async {
    final cur = _sheet().entries[w.id];
    if (cur == null) return;
    final result = await showModalBottomSheet<CrewEntry>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => _EntrySheet(worker: w, entry: cur),
    );
    if (result != null && mounted) _save(_sheet().withEntry(w.id, result));
  }

  @override
  Widget build(BuildContext context) {
    final isToday = Fmt.sameDay(_date, DateTime.now());
    return Scaffold(
      body: SafeArea(
        child: StreamBuilder<List<CrewWorker>>(
          stream: _crew,
          builder: (context, crewSnap) => StreamBuilder<CrewDay?>(
            stream: _dayStream,
            builder: (context, daySnap) {
              if (daySnap.hasData || daySnap.connectionState == ConnectionState.active) _day = daySnap.data ?? _day;
              final crew = crewSnap.data ?? const <CrewWorker>[];
              final day = _day;
              final entries = day?.entries ?? const <String, CrewEntry>{};
              final shown = crew.where((w) => w.active || entries.containsKey(w.id)).toList();
              final unmarked = shown.where((w) => w.active && !entries.containsKey(w.id)).toList();
              final projectName = day?.projectName.isNotEmpty == true ? day!.projectName : (context.watch<Session>().crewProject?.name ?? '');
              return Column(children: [
                ScreenHeader(
                  title: 'Kru Saya',
                  subtitle: 'Absensi harian kru · hanya untuk catatan Anda',
                  back: true,
                  trailing: IconButton(
                    tooltip: 'Anggota kru',
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CrewMembersScreen())),
                    icon: const Icon(Icons.manage_accounts_outlined, color: AppColors.text),
                  ),
                ),
                Expanded(
                  child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
                    AppCard(
                      padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
                      child: Column(children: [
                        Row(children: [
                          IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left_rounded)),
                          Expanded(
                            child: Column(children: [
                              Text(isToday ? 'Hari ini' : Fmt.days[_date.weekday - 1], style: T.small),
                              const SizedBox(height: 2),
                              Text(Fmt.date(_date), style: T.title),
                            ]),
                          ),
                          IconButton(
                            onPressed: isToday ? null : () => _shift(1),
                            icon: Icon(Icons.chevron_right_rounded, color: isToday ? AppColors.disabledText : AppColors.text),
                          ),
                        ]),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(children: [
                            const Icon(Icons.place_outlined, size: 15, color: AppColors.textMuted),
                            const SizedBox(width: 6),
                            Expanded(child: Text(projectName.isEmpty ? 'Lokasi belum diketahui' : projectName, style: T.small)),
                          ]),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 10),
                    if (shown.isNotEmpty)
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        Pill('Hadir ${day?.count(CrewStatus.hadir) ?? 0}', tone: Tone.success),
                        Pill('½ hari ${day?.count(CrewStatus.setengah) ?? 0}', tone: Tone.info),
                        Pill('Tidak hadir ${day?.count(CrewStatus.absen) ?? 0}', tone: Tone.danger),
                        if (unmarked.isNotEmpty) Pill('Belum dicatat ${unmarked.length}', tone: Tone.neutral),
                      ]),
                    const SizedBox(height: 12),
                    if (crewSnap.connectionState == ConnectionState.waiting && crew.isEmpty)
                      const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
                    else if (shown.isEmpty)
                      EmptyState(
                        icon: Icons.groups_outlined,
                        text: crew.isEmpty ? 'Belum ada anggota kru. Tambahkan tukang, kenek atau laden Anda.' : 'Semua anggota kru tidak aktif.',
                      )
                    else
                      for (final w in shown) ...[
                        _WorkerRow(
                          worker: w,
                          entry: entries[w.id],
                          onMark: (st) => _mark(w, st),
                          onDetails: () => _editDetails(w),
                        ),
                        const SizedBox(height: 8),
                      ],
                    const FooterNote('Catatan kru tersimpan di akun Anda dan tidak dikirim ke admin perusahaan.'),
                  ]),
                ),
                BottomActions(children: [
                  if (crew.isEmpty)
                    PrimaryButton(
                      label: 'Tambah anggota kru',
                      icon: Icons.person_add_alt_1_rounded,
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CrewMembersScreen())),
                    )
                  else ...[
                    if (unmarked.isNotEmpty)
                      SecondaryButton(
                        label: 'Tandai ${unmarked.length} yang belum dicatat: Hadir',
                        icon: Icons.done_all_rounded,
                        onPressed: () => _markAllPresent(unmarked),
                      ),
                    PrimaryButton(
                      label: 'Rekap mingguan',
                      icon: Icons.summarize_outlined,
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CrewRecapScreen(initial: _date))),
                    ),
                  ],
                ]),
              ]);
            },
          ),
        ),
      ),
    );
  }
}

class _WorkerRow extends StatelessWidget {
  final CrewWorker worker;
  final CrewEntry? entry;
  final ValueChanged<CrewStatus> onMark;
  final VoidCallback onDetails;
  const _WorkerRow({required this.worker, required this.entry, required this.onMark, required this.onDetails});

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final extra = [
      if (e != null && e.overtimeHours > 0) 'Lembur ${fmtDays(e.overtimeHours)} jam',
      if (e != null && e.note.isNotEmpty) e.note,
    ].join(' · ');
    return AppCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          AvatarInitials(worker.name, size: 34),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(worker.name, style: T.title),
              Text([worker.role, if (!worker.active) 'tidak aktif'].where((x) => x.isNotEmpty).join(' · '), style: T.small),
            ]),
          ),
          if (e != null)
            TextButton.icon(
              onPressed: onDetails,
              style: TextButton.styleFrom(foregroundColor: AppColors.primary, padding: const EdgeInsets.symmetric(horizontal: 6)),
              icon: const Icon(Icons.more_time_rounded, size: 17),
              label: const Text('Lembur', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          for (final st in CrewStatus.values) ...[
            if (st != CrewStatus.hadir) const SizedBox(width: 6),
            Expanded(child: _StatusButton(status: st, selected: e?.status == st, onTap: () => onMark(st))),
          ],
        ]),
        if (extra.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(extra, style: T.tiny.copyWith(color: AppColors.textMuted)),
        ],
      ]),
    );
  }
}

class _StatusButton extends StatelessWidget {
  final CrewStatus status;
  final bool selected;
  final VoidCallback onTap;
  const _StatusButton({required this.status, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final (Color fg, Color bg, Color line) = switch (status) {
      CrewStatus.hadir => (AppColors.primary, AppColors.primarySoft, AppColors.primaryLine),
      CrewStatus.setengah => (AppColors.amber, AppColors.amberSoft, AppColors.amberLine),
      CrewStatus.absen => (AppColors.red, AppColors.redSoft, AppColors.redLine),
    };
    return Material(
      color: selected ? bg : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9), side: BorderSide(color: selected ? line : AppColors.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Center(
            child: Text(status.label,
                style: TextStyle(fontSize: 12.5, fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: selected ? fg : AppColors.textMuted)),
          ),
        ),
      ),
    );
  }
}

/// Jam lembur dan catatan untuk satu anggota pada hari itu.
class _EntrySheet extends StatefulWidget {
  final CrewWorker worker;
  final CrewEntry entry;
  const _EntrySheet({required this.worker, required this.entry});

  @override
  State<_EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<_EntrySheet> {
  late final TextEditingController _hours;
  late final TextEditingController _note;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Isian menampilkan nilai yang sudah tercatat (bukan contoh).
    final h = widget.entry.overtimeHours;
    _hours = TextEditingController(text: h > 0 ? fmtDays(h) : '');
    _note = TextEditingController(text: widget.entry.note);
  }

  @override
  void dispose() {
    _hours.dispose();
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    final raw = _hours.text.trim().replaceAll(',', '.');
    final h = raw.isEmpty ? 0.0 : double.tryParse(raw);
    if (h == null || h < 0 || h > 12) {
      setState(() => _error = 'Isi jam lembur antara 0 dan 12.');
      return;
    }
    Navigator.pop(context, widget.entry.copyWith(overtimeHours: (h * 2).round() / 2, note: _note.text.trim()));
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.worker.name, style: T.h3),
            const SizedBox(height: 2),
            Text('${widget.entry.status.label} · ${widget.worker.role}', style: T.small),
            const SizedBox(height: 16),
            const Text('Jam lembur', style: T.label),
            const SizedBox(height: 6),
            TextField(
              controller: _hours,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              style: T.body,
              decoration: fieldDecoration(error: _error),
            ),
            const SizedBox(height: 4),
            const Text('Dibulatkan ke setengah jam. Kosongkan bila tidak lembur.', style: T.tiny),
            const SizedBox(height: 14),
            const Text('Catatan', style: T.label),
            const SizedBox(height: 6),
            TextField(
              controller: _note,
              maxLength: 120,
              textCapitalization: TextCapitalization.sentences,
              style: T.body,
              decoration: fieldDecoration(),
            ),
            const SizedBox(height: 8),
            PrimaryButton(label: 'Simpan', icon: Icons.check_rounded, onPressed: _submit),
          ]),
        ),
      );
}

// ------------------------------------------------------------------ anggota kru

class CrewMembersScreen extends StatefulWidget {
  const CrewMembersScreen({super.key});

  @override
  State<CrewMembersScreen> createState() => _CrewMembersScreenState();
}

class _CrewMembersScreenState extends State<CrewMembersScreen> {
  late final Stream<List<CrewWorker>> _crew;

  @override
  void initState() {
    super.initState();
    final s = context.read<Session>();
    _crew = s.repo!.watchCrew(s.person!.uid);
  }

  Future<void> _edit([CrewWorker? w]) async {
    final result = await showModalBottomSheet<CrewWorker>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => _WorkerSheet(worker: w),
    );
    if (result == null || !mounted) return;
    final s = context.read<Session>();
    await s.repo!.saveCrewWorker(s.person!.uid, result);
    if (mounted) showSnack(context, w == null ? '${result.name} ditambahkan ke kru.' : 'Data ${result.name} disimpan.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: StreamBuilder<List<CrewWorker>>(
          stream: _crew,
          builder: (context, snap) {
            final crew = snap.data ?? const <CrewWorker>[];
            final active = crew.where((w) => w.active).toList();
            final inactive = crew.where((w) => !w.active).toList();
            Widget tile(CrewWorker w) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AppCard(
                    onTap: () => _edit(w),
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      AvatarInitials(w.name, size: 36),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(w.name, style: T.title),
                          Text([w.role, w.phone].where((x) => x.isNotEmpty).join(' · '), style: T.small),
                        ]),
                      ),
                      const Icon(Icons.edit_outlined, size: 18, color: AppColors.textMuted),
                    ]),
                  ),
                );
            return Column(children: [
              ScreenHeader(title: 'Anggota kru', subtitle: '${active.length} aktif', back: true),
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
                  if (crew.isEmpty && snap.connectionState != ConnectionState.waiting)
                    const EmptyState(icon: Icons.groups_outlined, text: 'Belum ada anggota kru.'),
                  for (final w in active) tile(w),
                  if (inactive.isNotEmpty) ...[
                    const DateHeading('TIDAK AKTIF'),
                    for (final w in inactive) tile(w),
                  ],
                  const FooterNote('Anggota kru tidak memerlukan akun atau aplikasi. Hanya Anda yang mencatat kehadiran mereka.'),
                ]),
              ),
              BottomActions(children: [
                PrimaryButton(label: 'Tambah anggota', icon: Icons.person_add_alt_1_rounded, onPressed: () => _edit()),
              ]),
            ]);
          },
        ),
      ),
    );
  }
}

class _WorkerSheet extends StatefulWidget {
  final CrewWorker? worker;
  const _WorkerSheet({this.worker});

  @override
  State<_WorkerSheet> createState() => _WorkerSheetState();
}

class _WorkerSheetState extends State<_WorkerSheet> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  String? _role;
  late bool _active;
  String? _error;

  @override
  void initState() {
    super.initState();
    final w = widget.worker;
    _name = TextEditingController(text: w?.name ?? '');
    _phone = TextEditingController(text: w?.phone ?? '');
    _role = w?.role;
    _active = w?.active ?? true;
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty || _role == null) {
      setState(() => _error = 'Isi nama dan pilih peran.');
      return;
    }
    final w = widget.worker;
    Navigator.pop(
      context,
      w == null
          ? CrewWorker(id: const Uuid().v4().replaceAll('-', ''), name: name, role: _role!, phone: _phone.text.trim())
          : w.copyWith(name: name, role: _role, phone: _phone.text.trim(), active: _active),
    );
  }

  @override
  Widget build(BuildContext context) {
    final roles = [...crewRoles, if (_role != null && !crewRoles.contains(_role)) _role!];
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.worker == null ? 'Tambah anggota kru' : 'Ubah anggota kru', style: T.h3),
            const SizedBox(height: 16),
            const Text('Nama', style: T.label),
            const SizedBox(height: 6),
            TextField(controller: _name, maxLength: 100, textCapitalization: TextCapitalization.words, style: T.body, decoration: fieldDecoration().copyWith(counterText: '')),
            const SizedBox(height: 14),
            const Text('Peran', style: T.label),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final r in roles)
                ChoiceChip(
                  label: Text(r),
                  selected: _role == r,
                  onSelected: (_) => setState(() => _role = r),
                  selectedColor: AppColors.primarySoft,
                  labelStyle: TextStyle(fontSize: 12.5, color: _role == r ? AppColors.primary : AppColors.text, fontWeight: FontWeight.w600),
                  side: BorderSide(color: _role == r ? AppColors.primaryLine : AppColors.border),
                  backgroundColor: Colors.white,
                  showCheckmark: false,
                ),
            ]),
            const SizedBox(height: 14),
            const Text('No. HP (opsional)', style: T.label),
            const SizedBox(height: 6),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              maxLength: 20,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))],
              style: T.body,
              decoration: fieldDecoration().copyWith(counterText: ''),
            ),
            if (widget.worker != null) ...[
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _active,
                onChanged: (v) => setState(() => _active = v),
                activeThumbColor: AppColors.primary,
                title: const Text('Masih bekerja di kru', style: T.label),
                subtitle: const Text('Anggota tidak aktif tidak muncul di absensi harian, tetapi tetap ada di rekap lama.', style: T.small),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              InfoBanner(_error!, tone: Tone.danger, icon: Icons.error_outline_rounded),
            ],
            const SizedBox(height: 12),
            PrimaryButton(label: 'Simpan', icon: Icons.check_rounded, onPressed: _submit),
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ rekap mingguan

class CrewRecapScreen extends StatefulWidget {
  final DateTime initial;
  const CrewRecapScreen({super.key, required this.initial});

  @override
  State<CrewRecapScreen> createState() => _CrewRecapScreenState();
}

class _CrewRecapScreenState extends State<CrewRecapScreen> {
  late List<String> _dates;
  late final Stream<List<CrewWorker>> _crew;
  late Stream<List<CrewDay>> _days;

  @override
  void initState() {
    super.initState();
    final s = context.read<Session>();
    _crew = s.repo!.watchCrew(s.person!.uid);
    _setWeek(widget.initial);
  }

  void _setWeek(DateTime d) {
    final s = context.read<Session>();
    _dates = weekDates(d);
    _days = s.repo!.watchCrewDays(s.person!.uid, _dates.first, _dates.last);
  }

  void _shift(int weeks) {
    final next = Fmt.parseDateKey(_dates.first).add(Duration(days: 7 * weeks));
    if (next.isAfter(DateTime.now())) return;
    setState(() => _setWeek(next));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final from = Fmt.parseDateKey(_dates.first), to = Fmt.parseDateKey(_dates.last);
    final thisWeek = !to.isBefore(Fmt.dayOnly(DateTime.now()));
    return Scaffold(
      body: SafeArea(
        child: StreamBuilder<List<CrewWorker>>(
          stream: _crew,
          builder: (context, crewSnap) => StreamBuilder<List<CrewDay>>(
            stream: _days,
            builder: (context, daySnap) {
              final rows = crewWeekRecap(daySnap.data ?? const [], crewSnap.data ?? const [], _dates);
              final total = rows.fold(0.0, (a, r) => a + r.days);
              final totalOt = rows.fold(0.0, (a, r) => a + r.overtimeHours);
              return Column(children: [
                const ScreenHeader(title: 'Rekap mingguan', subtitle: 'Hari kerja kru untuk pembayaran upah', back: true),
                Expanded(
                  child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
                    AppCard(
                      padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
                      child: Row(children: [
                        IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left_rounded)),
                        Expanded(
                          child: Column(children: [
                            Text(thisWeek ? 'Minggu ini' : 'Senin – Minggu', style: T.small),
                            const SizedBox(height: 2),
                            Text('${Fmt.dayMonthShort(from)} – ${Fmt.dateShort(to)}', style: T.title),
                          ]),
                        ),
                        IconButton(
                          onPressed: thisWeek ? null : () => _shift(1),
                          icon: Icon(Icons.chevron_right_rounded, color: thisWeek ? AppColors.disabledText : AppColors.text),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 10),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      Pill('${fmtDays(total)} hari kerja', tone: Tone.success),
                      if (totalOt > 0) Pill('Lembur ${fmtDays(totalOt)} jam', tone: Tone.info),
                    ]),
                    const SizedBox(height: 12),
                    if (rows.isEmpty)
                      const EmptyState(icon: Icons.summarize_outlined, text: 'Belum ada catatan kru di minggu ini.')
                    else
                      for (final r in rows) ...[_RecapRow(row: r, dates: _dates), const SizedBox(height: 8)],
                    const SizedBox(height: 4),
                    const Wrap(spacing: 12, runSpacing: 4, children: [
                      _Legend('H', 'Hadir'),
                      _Legend('½', 'Setengah hari'),
                      _Legend('×', 'Tidak hadir'),
                      _Legend('·', 'Belum dicatat'),
                    ]),
                  ]),
                ),
                if (rows.isNotEmpty)
                  BottomActions(children: [
                    PrimaryButton(
                      label: 'Salin rekap untuk WhatsApp',
                      icon: Icons.copy_rounded,
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: crewRecapText(s.employee?.name ?? s.person?.name ?? '', _dates, rows)));
                        if (context.mounted) showSnack(context, 'Rekap disalin. Tempel di WhatsApp.');
                      },
                    ),
                  ]),
              ]);
            },
          ),
        ),
      ),
    );
  }
}

class _RecapRow extends StatelessWidget {
  final CrewWeekRow row;
  final List<String> dates;
  const _RecapRow({required this.row, required this.dates});

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(row.name, style: T.title),
                if (row.role.isNotEmpty) Text(row.role, style: T.small),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('${fmtDays(row.days)} hari', style: T.title.copyWith(color: AppColors.primary)),
              if (row.overtimeHours > 0) Text('Lembur ${fmtDays(row.overtimeHours)} jam', style: T.small),
            ]),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            for (var i = 0; i < dates.length; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(child: _DayCell(label: Fmt.daysShort[i], status: row.byDate[dates[i]])),
            ],
          ]),
        ]),
      );
}

class _DayCell extends StatelessWidget {
  final String label;
  final CrewStatus? status;
  const _DayCell({required this.label, required this.status});

  @override
  Widget build(BuildContext context) {
    final (String mark, Color fg, Color bg) = switch (status) {
      CrewStatus.hadir => ('H', AppColors.primary, AppColors.primarySoft),
      CrewStatus.setengah => ('½', AppColors.amber, AppColors.amberSoft),
      CrewStatus.absen => ('×', AppColors.red, AppColors.redSoft),
      null => ('·', AppColors.textFaint, AppColors.divider),
    };
    return Column(children: [
      Text(label, style: T.tiny),
      const SizedBox(height: 3),
      Container(
        height: 26,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
        child: Center(child: Text(mark, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg))),
      ),
    ]);
  }
}

class _Legend extends StatelessWidget {
  final String mark;
  final String text;
  const _Legend(this.mark, this.text);

  @override
  Widget build(BuildContext context) => Text('$mark = $text', style: T.tiny);
}
