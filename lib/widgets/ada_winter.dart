import 'package:material_ui/material_ui.dart';

/// Снежная кромка поднимается вместе с полем при переносе строк.
class AdaSnow extends StatelessWidget {
  const AdaSnow({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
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
    final w = size.width;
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
          colors: [Colors.white, Color(0xffe6effa)],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_SnowCap old) => false;
}

class AdaRecapIcon extends StatelessWidget {
  const AdaRecapIcon({super.key});

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: const _SantaHat(),
    child: Icon(
      Icons.bar_chart_rounded,
      size: 20,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

class _SantaHat extends CustomPainter {
  const _SantaHat();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(8, -4);
    canvas.rotate(.28);
    final hat = Path()
      ..moveTo(0, 7)
      ..quadraticBezierTo(3, -6, 14, 3)
      ..quadraticBezierTo(10, 2, 11, 7)
      ..close();
    canvas.drawPath(hat, Paint()..color = const Color(0xffe53945));
    final fur = Path()
      ..addRRect(RRect.fromLTRBR(-1, 5, 12, 8.5, const Radius.circular(2)))
      ..addOval(Rect.fromCircle(center: const Offset(14, 3), radius: 2));
    canvas.drawShadow(fur, Colors.black54, 1, false);
    canvas.drawPath(fur, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_SantaHat old) => false;
}
