import 'package:flutter/material.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import 'common.dart';

Future<DateTime?> showCalendarSheet(BuildContext context, {required DateTime initial, required DateTime first, required DateTime last}) {
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    barrierColor: const Color(0x8C0B1715),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (_) => _CalendarSheet(initial: initial, first: first, last: last),
  );
}

class _CalendarSheet extends StatefulWidget {
  final DateTime initial, first, last;
  const _CalendarSheet({required this.initial, required this.first, required this.last});

  @override
  State<_CalendarSheet> createState() => _CalendarSheetState();
}

class _CalendarSheetState extends State<_CalendarSheet> {
  late DateTime _month;
  late DateTime _selected;

  @override
  void initState() {
    super.initState();
    _selected = Fmt.dayOnly(widget.initial);
    _month = DateTime(_selected.year, _selected.month);
  }

  bool _enabled(DateTime d) => !d.isBefore(Fmt.dayOnly(widget.first)) && !d.isAfter(Fmt.dayOnly(widget.last));

  @override
  Widget build(BuildContext context) {
    final firstDay = DateTime(_month.year, _month.month, 1);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final lead = firstDay.weekday - 1; // Senin = 0
    final cells = <DateTime?>[
      for (var i = 0; i < lead; i++) null,
      for (var d = 1; d <= daysInMonth; d++) DateTime(_month.year, _month.month, d),
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    final today = Fmt.dayOnly(DateTime.now());
    final canPrev = DateTime(_month.year, _month.month).isAfter(DateTime(widget.first.year, widget.first.month));
    final canNext = DateTime(_month.year, _month.month).isBefore(DateTime(widget.last.year, widget.last.month));

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 36, height: 4, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 12),
          Row(children: [
            const Expanded(child: Text('Pilih tanggal', style: T.h3)),
            IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, size: 20)),
          ]),
          Row(children: [
            IconButton(
              onPressed: canPrev ? () => setState(() => _month = DateTime(_month.year, _month.month - 1)) : null,
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(child: Center(child: Text(Fmt.monthYear(_month), style: T.title))),
            IconButton(
              onPressed: canNext ? () => setState(() => _month = DateTime(_month.year, _month.month + 1)) : null,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ]),
          const SizedBox(height: 4),
          Row(children: [
            for (final d in Fmt.daysShort) Expanded(child: Center(child: Text(d, style: T.tiny.copyWith(fontWeight: FontWeight.w600)))),
          ]),
          const SizedBox(height: 6),
          for (var row = 0; row < cells.length ~/ 7; row++)
            Row(children: [
              for (var col = 0; col < 7; col++) Expanded(child: _cell(cells[row * 7 + col], today)),
            ]),
          const SizedBox(height: 14),
          PrimaryButton(
            label: 'Pilih ${_selected.day} ${Fmt.months[_selected.month - 1]}',
            onPressed: () => Navigator.pop(context, _selected),
          ),
        ]),
      ),
    );
  }

  Widget _cell(DateTime? d, DateTime today) {
    if (d == null) return const SizedBox(height: 40);
    final enabled = _enabled(d);
    final selected = Fmt.sameDay(d, _selected);
    final isToday = Fmt.sameDay(d, today);
    return GestureDetector(
      onTap: enabled ? () => setState(() => _selected = d) : null,
      child: Container(
        height: 40,
        alignment: Alignment.center,
        child: Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppColors.primary : Colors.transparent,
            shape: BoxShape.circle,
            border: isToday && !selected ? Border.all(color: AppColors.primaryLine) : null,
          ),
          child: Text(
            '${d.day}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected || isToday ? FontWeight.w700 : FontWeight.w500,
              color: selected ? Colors.white : (enabled ? AppColors.text : AppColors.disabledText),
            ),
          ),
        ),
      ),
    );
  }
}
