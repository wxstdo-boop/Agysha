import 'package:material_ui/material_ui.dart';

enum EditorMark { alarm, habit, task, check, notes }

TextStyle? editorStyle(BuildContext context, {double size = 19}) {
  final theme = Theme.of(context);
  return theme.textTheme.bodyLarge?.copyWith(
    fontSize: size,
    height: 1.32,
    fontWeight: FontWeight.w500,
    color: theme.colorScheme.onSurface.withValues(alpha: .83),
  );
}

const editorBorder = OutlineInputBorder(
  borderRadius: BorderRadius.all(Radius.circular(23)),
);

class EditorIcon extends StatelessWidget {
  const EditorIcon(this.mark, {super.key});
  final EditorMark mark;

  @override
  Widget build(BuildContext context) => Center(
    widthFactor: 1,
    heightFactor: 1,
    child: CustomPaint(
      size: const Size.square(27),
      painter: _Mark(mark, Theme.of(context).colorScheme.primary),
    ),
  );
}

class _Mark extends CustomPainter {
  const _Mark(this.mark, this.color);
  final EditorMark mark;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.85
      ..color = color.withValues(alpha: .82);
    final fill = Paint()..color = color.withValues(alpha: .12);
    void shape(Path path) {
      canvas.drawPath(path, fill);
      canvas.drawPath(path, line);
    }

    void stroke(double x, double y, double u, double v) =>
        canvas.drawLine(Offset(x, y), Offset(u, v), line);
    const center = Offset(13.5, 13.5);
    switch (mark) {
      case EditorMark.alarm:
        shape(
          Path()..addOval(
            Rect.fromCircle(center: const Offset(13.5, 15), radius: 8.5),
          ),
        );
        canvas.drawPath(
          Path()
            ..moveTo(3, 8)
            ..quadraticBezierTo(4, 3, 9, 3)
            ..moveTo(18, 3)
            ..quadraticBezierTo(23, 3, 24, 8),
          line,
        );
        stroke(13.5, 10, 13.5, 15);
        stroke(13.5, 15, 17, 16.5);
      case EditorMark.habit:
        shape(
          Path()
            ..moveTo(13, 17)
            ..quadraticBezierTo(11, 5, 24, 4)
            ..quadraticBezierTo(24, 17, 13, 17)
            ..close(),
        );
        shape(
          Path()
            ..moveTo(13, 20)
            ..quadraticBezierTo(2, 20, 3, 10)
            ..quadraticBezierTo(13, 11, 13, 20)
            ..close(),
        );
        stroke(13, 23, 13, 17);
        stroke(13, 17, 18, 11);
      case EditorMark.task:
        shape(
          Path()
            ..addRRect(RRect.fromLTRBR(4, 5, 23, 24, const Radius.circular(6))),
        );
        stroke(9, 3, 9, 7);
        stroke(18, 3, 18, 7);
        canvas.drawPath(
          Path()
            ..moveTo(9, 15)
            ..lineTo(12, 18)
            ..lineTo(18, 12),
          line,
        );
      case EditorMark.check:
        shape(
          Path()
            ..moveTo(2, 13.5)
            ..quadraticBezierTo(13.5, -2, 25, 13.5)
            ..quadraticBezierTo(13.5, 29, 2, 13.5)
            ..close(),
        );
        shape(
          Path()
            ..moveTo(13.5, 10)
            ..lineTo(16.5, 13.5)
            ..lineTo(13.5, 17)
            ..lineTo(10.5, 13.5)
            ..close(),
        );
        stroke(center.dx, 2, center.dx, 4);
      case EditorMark.notes:
        shape(
          Path()
            ..moveTo(5, 4)
            ..lineTo(22, 4)
            ..lineTo(22, 17)
            ..lineTo(16, 23)
            ..lineTo(5, 23)
            ..close(),
        );
        canvas.drawPath(
          Path()
            ..moveTo(16, 23)
            ..lineTo(16, 17)
            ..lineTo(22, 17),
          line,
        );
        stroke(9, 9, 18, 9);
        stroke(9, 13, 14, 13);
    }
  }

  @override
  bool shouldRepaint(_Mark old) => old.mark != mark || old.color != color;
}
