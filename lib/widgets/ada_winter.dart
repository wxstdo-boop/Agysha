import 'package:material_ui/material_ui.dart';

/// Снежная кромка поднимается вместе с полем при переносе строк.
class AdaSnow extends StatelessWidget {
  const AdaSnow({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        child,
        const Positioned(
          left: 3,
          right: 3,
          top: -11,
          height: 19,
          child: IgnorePointer(child: CustomPaint(painter: _SnowCap())),
        ),
      ],
    );
  }
}

class _SnowCap extends CustomPainter {
  const _SnowCap();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    // У раздвижной панели ширина начинается с нуля. Рисуем в устойчивых
    // координатах, чтобы на первых кадрах края не пересекались.
    final w = size.width < 96 ? 96.0 : size.width;
    final scale = size.width / w;
    canvas.save();
    canvas.translate(0, 11 * (1 - scale));
    canvas.scale(scale, scale);
    final path = Path()
      ..moveTo(0, 17)
      ..cubicTo(5, 6, 15, 2, w * .15, 4)
      ..cubicTo(w * .29, 6, w * .33, 0, w * .51, 3)
      ..cubicTo(w * .71, 7, w * .69, -1, w * .82, 2)
      ..cubicTo(w * .91, 4, w - 7, 0, w, 17)
      ..quadraticBezierTo(w, 20, w - 4, 18)
      ..cubicTo(w * .9, 12, w * .8, 18, w * .61, 15)
      ..cubicTo(w * .37, 13, 19, 13, 4, 18)
      ..quadraticBezierTo(0, 20, 0, 17)
      ..close();
    canvas.drawShadow(path, const Color(0x550f3157), 2, false);
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xd0ffffff), Color(0xbde6effa)],
        ).createShader(Offset.zero & size),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SnowCap old) => false;
}

/// Петля маршрута от метки до флажка в шапочке.
class AdaRoadmapIcon extends StatelessWidget {
  const AdaRoadmapIcon({super.key});

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(20),
    painter: _RoutePainter(Theme.of(context).colorScheme.onSurfaceVariant),
  );
}

class _RoutePainter extends CustomPainter {
  const _RoutePainter(this.ink);
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.8;
    canvas.drawPath(
      Path()
        ..moveTo(6, 17)
        ..lineTo(14, 17)
        ..cubicTo(19, 17, 19, 11, 14, 11)
        ..lineTo(6, 11)
        ..cubicTo(1, 11, 1, 5, 6, 5)
        ..lineTo(9, 5),
      line,
    );
    canvas.drawCircle(const Offset(3.5, 17), 2.1, line);
    canvas.drawCircle(const Offset(10, 11), 1.6, Paint()..color = ink);
    canvas.save();
    canvas.translate(7, -1.5);
    canvas.rotate(.16);
    final hat = Path()
      ..moveTo(0, 7)
      ..quadraticBezierTo(3, -6, 14, 3)
      ..quadraticBezierTo(10, 2, 11, 7)
      ..close();
    canvas.drawPath(hat, Paint()..color = const Color(0xc9f03548));
    final fur = Path()
      ..addRRect(RRect.fromLTRBR(-1, 5, 12, 8.5, const Radius.circular(2)))
      ..addOval(Rect.fromCircle(center: const Offset(14, 3), radius: 2));
    canvas.drawShadow(fur, Colors.black38, 1, false);
    canvas.drawPath(fur, Paint()..color = const Color(0xdcffffff));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RoutePainter old) => ink != old.ink;
}
