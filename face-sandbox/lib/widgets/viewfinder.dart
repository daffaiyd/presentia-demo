import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

/// Bingkai jendela bidik kamera depan: pratinjau kamera nyata, sudut bingkai, oval panduan,
/// label kamera dan instruksi liveness.
class Viewfinder extends StatelessWidget {
  final CameraController? controller;
  final String instruction;
  final IconData instructionIcon;
  final bool success;
  final bool busy;
  final String? errorText;

  const Viewfinder({
    super.key,
    required this.controller,
    required this.instruction,
    required this.instructionIcon,
    this.success = false,
    this.busy = false,
    this.errorText,
  });

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final ready = c != null && c.value.isInitialized;
    final accent = success ? const Color(0xFF39D3B4) : Colors.white;
    return AspectRatio(
      aspectRatio: 3 / 3.6,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(fit: StackFit.expand, children: [
          Container(color: const Color(0xFF1C2624)),
          if (ready)
            FittedBox(
              fit: BoxFit.cover,
              clipBehavior: Clip.hardEdge,
              child: SizedBox(
                width: c.value.previewSize?.height ?? 480,
                height: c.value.previewSize?.width ?? 640,
                child: CameraPreview(c),
              ),
            )
          else
            Center(
              child: errorText != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(errorText!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                    )
                  : const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70)),
            ),
          // Gradasi tipis agar teks tetap terbaca
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x55000000), Color(0x00000000), Color(0x00000000), Color(0x66000000)],
                stops: [0, 0.22, 0.7, 1],
              ),
            ),
          ),
          CustomPaint(painter: _FramePainter(accent)),
          Positioned(
            left: 12,
            top: 12,
            child: _Chip(
              icon: Icons.fiber_manual_record,
              iconColor: busy ? const Color(0xFFFF6B5B) : const Color(0xFF39D3B4),
              text: busy ? 'Merekam' : 'Kamera depan',
              dark: true,
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 14,
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: _Chip(
                  key: ValueKey(instruction),
                  icon: success ? Icons.check_circle_rounded : instructionIcon,
                  iconColor: const Color(0xFF0E6B63),
                  text: instruction,
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  // Palet terang Presentia agar pil instruksi tetap terang & kontras di atas kamera
  // baik pada mode terang maupun mode gelap.
  static const _lightBg = Color(0xFFE2F0EE);
  static const _lightBorder = Color(0xFFBFDCD8);
  static const _lightText = Color(0xFF0A524C);

  final IconData icon;
  final Color iconColor;
  final String text;
  final bool dark;
  const _Chip({super.key, required this.icon, required this.iconColor, required this.text, this.dark = false});

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: dark ? 8 : 12, vertical: dark ? 4 : 7),
        decoration: BoxDecoration(
          color: dark ? const Color(0x66000000) : _lightBg,
          border: dark ? null : Border.all(color: _lightBorder),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: dark ? 9 : 15, color: iconColor),
          SizedBox(width: dark ? 5 : 7),
          Text(
            text,
            style: TextStyle(
              fontSize: dark ? 10.5 : 12.5,
              fontWeight: FontWeight.w600,
              color: dark ? Colors.white : _lightText,
            ),
          ),
        ]),
      );
}

class _FramePainter extends CustomPainter {
  final Color color;
  _FramePainter(this.color);

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final w = s.width * 0.62, h = s.height * 0.62;
    final r = Rect.fromCenter(center: Offset(s.width / 2, s.height * 0.46), width: w, height: h);
    const l = 26.0;
    void corner(Offset o, double dx, double dy) {
      canvas.drawLine(o, o + Offset(dx * l, 0), p);
      canvas.drawLine(o, o + Offset(0, dy * l), p);
    }

    corner(r.topLeft, 1, 1);
    corner(r.topRight, -1, 1);
    corner(r.bottomLeft, 1, -1);
    corner(r.bottomRight, -1, -1);

    final oval = Paint()
      ..color = color.withAlpha(110)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawOval(r.deflate(18), oval);
  }

  @override
  bool shouldRepaint(covariant _FramePainter old) => old.color != color;
}
