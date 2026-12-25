import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../utils/motion_prefs.dart';

/// Две переплетённые волны с тремя огоньками. Движение меняет только
/// слой рисунка, размер надписи и пузыря остаётся прежним.
class AdaTypingThread extends StatelessWidget {
  const AdaTypingThread({super.key, required this.animation});

  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final still =
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    return RepaintBoundary(
      child: CustomPaint(
        size: const Size(54, 15),
        painter: _ThreadPainter(
          still ? const AlwaysStoppedAnimation(0.0) : animation,
          Theme.of(context).brightness == Brightness.dark
              ? const Color(0xffff7479)
              : const Color(0xffc32640),
        ),
      ),
    );
  }
}

class _ThreadPainter extends CustomPainter {
  _ThreadPainter(this.animation, this.tint) : super(repaint: animation);
  final Animation<double> animation;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final phase = animation.value * 4 * math.pi;
    final mid = size.height / 2;
    double wave(double u) => math.sin(phase - u * 2 * math.pi);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15;
    for (final side in [-1, 1]) {
      final path = Path()..moveTo(0, mid);
      for (var i = 1; i <= 36; i++) {
        final u = i / 36;
        path.lineTo(
          u * size.width,
          mid + side * 4 * wave(u) * math.sin(u * math.pi),
        );
      }
      pen.color = tint.withValues(alpha: side == 1 ? .48 : .22);
      canvas.drawPath(path, pen);
    }
    pen.style = PaintingStyle.fill;
    for (var i = 0; i < 3; i++) {
      final u = (i + 1) / 4;
      final center = Offset(
        size.width * u,
        mid + 4 * wave(u) * math.sin(u * math.pi),
      );
      final glow = .5 + .5 * math.cos(phase - u * 2 * math.pi);
      canvas.drawCircle(
        center,
        3.5 + glow,
        pen..color = tint.withValues(alpha: .12),
      );
      canvas.drawCircle(
        center,
        2.1 + .8 * glow,
        pen..color = tint.withValues(alpha: .52 + .32 * glow),
      );
    }
  }

  @override
  bool shouldRepaint(_ThreadPainter old) =>
      animation != old.animation || tint != old.tint;
}
