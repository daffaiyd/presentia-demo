import 'package:flutter/material.dart';

import '../core/formatters.dart';
import '../core/theme.dart';

class PresentiaMark extends StatelessWidget {
  final double size;
  const PresentiaMark({super.key, this.size = 30});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(size * 0.28)),
      child: CustomPaint(painter: _MarkPainter()),
    );
  }
}

class _MarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = s.width * 0.075
      ..strokeCap = StrokeCap.round;
    final m = s.width * 0.24, l = s.width * 0.16;
    // sudut bingkai pemindai
    canvas.drawLine(Offset(m, m + l), Offset(m, m), p);
    canvas.drawLine(Offset(m, m), Offset(m + l, m), p);
    canvas.drawLine(Offset(s.width - m - l, m), Offset(s.width - m, m), p);
    canvas.drawLine(Offset(s.width - m, m), Offset(s.width - m, m + l), p);
    canvas.drawLine(Offset(m, s.height - m - l), Offset(m, s.height - m), p);
    canvas.drawLine(Offset(m, s.height - m), Offset(m + l, s.height - m), p);
    canvas.drawLine(Offset(s.width - m - l, s.height - m), Offset(s.width - m, s.height - m), p);
    canvas.drawLine(Offset(s.width - m, s.height - m), Offset(s.width - m, s.height - m - l), p);
    // titik tengah
    canvas.drawCircle(Offset(s.width / 2, s.height / 2), s.width * 0.08, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class PresentiaLogo extends StatelessWidget {
  const PresentiaLogo({super.key});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        const PresentiaMark(size: 30),
        const SizedBox(width: 9),
        Text('presentia', style: T.h3.copyWith(fontSize: 18, letterSpacing: -0.4)),
      ]);
}

/// Header layar dengan tombol tutup/kembali, judul dan subjudul.
class ScreenHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool back;
  final VoidCallback? onLeading;
  final Widget? trailing;
  final bool showLeading;

  const ScreenHeader({super.key, required this.title, this.subtitle, this.back = false, this.onLeading, this.trailing, this.showLeading = true});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
      child: Row(
        children: [
          if (showLeading)
            IconButton(
              onPressed: onLeading ?? () => Navigator.of(context).maybePop(),
              icon: Icon(back ? Icons.arrow_back_rounded : Icons.close_rounded, size: 22, color: AppColors.text),
            )
          else
            const SizedBox(width: 8),
          const SizedBox(width: 2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: T.h3.copyWith(fontSize: 17)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: T.small),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final Color borderColor;
  final VoidCallback? onTap;
  final double radius;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.color = AppColors.surface,
    this.borderColor = AppColors.border,
    this.onTap,
    this.radius = 12,
  });

  @override
  Widget build(BuildContext context) {
    final content = Padding(padding: padding, child: child);
    return Material(
      color: color,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: BorderSide(color: borderColor)),
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
  }
}

enum Tone { success, warning, danger, neutral, info }

class Pill extends StatelessWidget {
  final String text;
  final Tone tone;
  final IconData? icon;
  const Pill(this.text, {super.key, this.tone = Tone.info, this.icon});

  static Pill status(String label) {
    final l = label.toLowerCase();
    if (l == 'menunggu') return Pill(label, tone: Tone.warning);
    if (l == 'ditolak') return Pill(label, tone: Tone.danger);
    return Pill(label, tone: Tone.success);
  }

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      Tone.success => (AppColors.primarySoft, AppColors.primary),
      Tone.warning => (AppColors.amberSoft, AppColors.amber),
      Tone.danger => (AppColors.redSoft, AppColors.red),
      Tone.neutral => (AppColors.divider, AppColors.textMuted),
      Tone.info => (AppColors.primaryTint, AppColors.primary),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 12, color: fg), const SizedBox(width: 4)],
        Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg)),
      ]),
    );
  }
}

class InfoBanner extends StatelessWidget {
  final String text;
  final IconData icon;
  final Tone tone;
  final Widget? action;
  const InfoBanner(this.text, {super.key, this.icon = Icons.info_outline_rounded, this.tone = Tone.info, this.action});

  @override
  Widget build(BuildContext context) {
    final (bg, border, fg) = switch (tone) {
      Tone.warning => (AppColors.amberSoft, AppColors.amberLine, AppColors.amber),
      Tone.danger => (AppColors.redSoft, AppColors.redLine, AppColors.red),
      _ => (AppColors.primaryTint, AppColors.primaryLine, AppColors.primary),
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: border)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 17, color: fg),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(text, style: T.small.copyWith(color: tone == Tone.info ? AppColors.text : fg, height: 1.45)),
            if (action != null) ...[const SizedBox(height: 8), action!],
          ]),
        ),
      ]),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool loading;
  final Color color;
  const PrimaryButton({super.key, required this.label, this.icon, this.onPressed, this.loading = false, this.color = AppColors.primary});

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    return SizedBox(
      height: 50,
      width: double.infinity,
      child: ElevatedButton(
        onPressed: enabled ? onPressed : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          disabledBackgroundColor: AppColors.disabled,
          disabledForegroundColor: AppColors.disabledText,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 14.5, fontWeight: FontWeight.w600),
        ),
        child: loading
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
            : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 8)],
                Text(label),
              ]),
      ),
    );
  }
}

class SecondaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color fg;
  final Color bg;
  final Color border;
  const SecondaryButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.fg = AppColors.primary,
    this.bg = Colors.white,
    this.border = AppColors.border,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 50,
      width: double.infinity,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: fg,
          backgroundColor: bg,
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 14.5, fontWeight: FontWeight.w600),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 8)],
          Text(label),
        ]),
      ),
    );
  }
}

class KV extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  const KV(this.label, this.value, {super.key, this.valueColor});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(flex: 4, child: Text(label, style: T.small)),
        Expanded(
          flex: 6,
          child: Text(value, textAlign: TextAlign.right, style: T.label.copyWith(color: valueColor ?? AppColors.text)),
        ),
      ]),
    );
  }
}

class AvatarInitials extends StatelessWidget {
  final String name;
  final double size;
  const AvatarInitials(this.name, {super.key, this.size = 36});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(size * 0.3)),
        child: Text(Fmt.initials(name), style: TextStyle(fontSize: size * 0.36, fontWeight: FontWeight.w700, color: AppColors.primary)),
      );
}

class IconBox extends StatelessWidget {
  final IconData icon;
  final double size;
  final Color bg;
  final Color fg;
  const IconBox(this.icon, {super.key, this.size = 34, this.bg = AppColors.primarySoft, this.fg = AppColors.primary});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(size * 0.28)),
        child: Icon(icon, size: size * 0.52, color: fg),
      );
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [Expanded(child: Text(text, style: T.title)), if (trailing != null) trailing!]),
      );
}

class DateHeading extends StatelessWidget {
  final String text;
  const DateHeading(this.text, {super.key});
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(2, 14, 2, 8), child: Text(text, style: T.small.copyWith(fontWeight: FontWeight.w600)));
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String text;
  const EmptyState({super.key, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Column(children: [
          IconBox(icon, size: 44, bg: AppColors.divider, fg: AppColors.textFaint),
          const SizedBox(height: 10),
          Text(text, style: T.bodyMuted, textAlign: TextAlign.center),
        ]),
      );
}

class FooterNote extends StatelessWidget {
  final String text;
  const FooterNote(this.text, {super.key});
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.symmetric(vertical: 20), child: Center(child: Text(text, style: T.tiny, textAlign: TextAlign.center)));
}

/// Area tombol di bawah layar.
class BottomActions extends StatelessWidget {
  final List<Widget> children;
  const BottomActions({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Container(
        color: AppColors.bg,
        padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.of(context).padding.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 10), children[i]],
        ]),
      );
}

void showSnack(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

/// Teks field tanpa placeholder/hint maupun nilai awal.
InputDecoration fieldDecoration({Widget? suffix, String? error}) => InputDecoration(
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      suffixIcon: suffix,
      errorText: error,
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.primary, width: 1.4)),
      errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.red)),
      focusedErrorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.red, width: 1.4)),
    );
