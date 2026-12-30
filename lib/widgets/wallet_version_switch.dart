import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../utils/motion_prefs.dart';
import 'press_scale.dart';
import 'tilt_surface.dart';

/// Visual-only version selector. The parent owns the selected account and
/// can preview the destination while its data is still hidden.
/// No keys, network operations, or balance mutations live in this widget.
class WalletVersionSwitch extends StatelessWidget {
  const WalletVersionSwitch({
    super.key,
    required this.version,
    required this.onChanged,
    this.enabled = true,
  }) : assert(version == 4 || version == 5);

  final int version;
  final ValueChanged<int> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reduce =
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    final duration = reduce ? Duration.zero : const Duration(milliseconds: 520);
    return Semantics(
      button: true,
      enabled: enabled,
      label: 'TON V$version',
      hint: 'V${version == 4 ? 5 : 4}',
      onTap: enabled ? () => onChanged(version == 4 ? 5 : 4) : null,
      child: ExcludeSemantics(
        child: PressScale(
          pressedScale: .88,
          enableTilt: true,
          softTilt: true,
          maxTiltAngle: .18,
          curve: Curves.easeInOutSine,
          releaseCurve: Curves.easeInOutSine,
          duration: const Duration(milliseconds: 240),
          releaseDuration: const Duration(milliseconds: 420),
          enabled: enabled,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled ? () => onChanged(version == 4 ? 5 : 4) : null,
            child: SizedBox.square(
              dimension: 48,
              child: Center(
                child: SizedBox.square(
                  dimension: 40,
                  child: RepaintBoundary(
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(end: version == 4 ? 0 : 1),
                          duration: duration,
                          curve: Curves.easeInOutCubic,
                          builder: (context, phase, _) => CustomPaint(
                            size: const Size.square(40),
                            painter: _YinYangPainter(
                              phase: phase,
                              light: colors.onSurface.withValues(alpha: .82),
                              dark: colors.surface,
                              outline: colors.outlineVariant.withValues(alpha: .76),
                            ),
                          ),
                        ),
                        Align(
                          alignment: const Alignment(0, -.57),
                          child: _number(4, version == 4, colors, duration),
                        ),
                        Align(
                          alignment: const Alignment(0, .50),
                          child: _number(5, version == 5, colors, duration),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _number(int n, bool selected, ColorScheme colors, Duration duration) {
    return AnimatedDefaultTextStyle(
      duration: duration,
      style: TextStyle(
        color: selected ? colors.surface : colors.onSurface,
        fontSize: 11,
        fontWeight: FontWeight.w800,
        height: 1,
      ),
      child: Transform.translate(
        offset: n == 4 ? const Offset(-.2, 0) : Offset.zero,
        child: TiltLabel(stable: true, child: Text('$n')),
      ),
    );
  }
}

class _YinYangPainter extends CustomPainter {
  const _YinYangPainter({
    required this.phase,
    required this.light,
    required this.dark,
    required this.outline,
  });

  final double phase;
  final Color light;
  final Color dark;
  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 1;
    final paint = Paint()..isAntiAlias = true;
    canvas.drawCircle(center, r, paint..color = dark);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(math.pi * phase);
    final shape = Path()
      ..moveTo(0, -r)
      ..arcToPoint(Offset(0, r), radius: Radius.circular(r))
      ..arcToPoint(Offset.zero, radius: Radius.circular(r / 2))
      ..arcToPoint(
        Offset(0, -r),
        radius: Radius.circular(r / 2),
        clockwise: false,
      )
      ..close();
    canvas.drawPath(shape, paint..color = light);
    // The top and bottom dot's contrast follows each half. Labels are
    // independent of the painter, so their glyphs never rotate.
    canvas.drawCircle(Offset(0, -r / 2), r * .27, paint..color = light);
    canvas.drawCircle(Offset(0, r / 2), r * .27, paint..color = dark);
    canvas.restore();
    canvas.drawCircle(
      center,
      r,
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = outline,
    );
  }

  @override
  bool shouldRepaint(covariant _YinYangPainter old) =>
      old.phase != phase ||
      old.light != light ||
      old.dark != dark ||
      old.outline != outline;
}
