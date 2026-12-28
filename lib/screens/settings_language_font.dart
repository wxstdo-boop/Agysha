part of 'settings_screen.dart';

/// Меню выбора языка и шрифта: компактная мини-карточка, которая растёт
/// прямо из точки нажатия на плитке, а не открывается отдельным окном по
/// центру экрана.
extension _SettingsLanguageFont on _SettingsScreenState {
  static const double _pickerWidth = 228;
  static const double _pickerItemHeight = 46;
  static const double _pickerPadV = 6;

  /// Название текущего языка для поля выбора.
  String _languageLabel(BuildContext context, String code) {
    switch (code) {
      case 'system':
        return Translations.followSystemOf(context);
      case 'en':
        return Translations.englishOf(context);
      case 'ru':
        return Translations.russianOf(context);
      case 'fr':
        return Translations.frenchOf(context);
      default:
        return Translations.followSystemOf(context);
    }
  }

  /// Значок языка для мини-карточки: флаг в той же плашке, что и иконки
  /// шрифтов; для «как в системе» — глобус.
  Widget _languageIcon(String code) {
    switch (code) {
      case 'ru':
        return const _ThemedSettingIcon(
          Icons.language,
          glyph: Text('🇷🇺', style: TextStyle(fontSize: 20)),
        );
      case 'en':
        return const _ThemedSettingIcon(
          Icons.language,
          glyph: Text('🇬🇧', style: TextStyle(fontSize: 20)),
        );
      case 'fr':
        return const _ThemedSettingIcon(
          Icons.language,
          glyph: Text('🇫🇷', style: TextStyle(fontSize: 20)),
        );
      default:
        return const _ThemedSettingIcon(
          Icons.language,
          glyph: _LanguageMark(size: 20),
        );
    }
  }

  Future<void> _showLanguageMenu(
    BuildContext context,
    AgyshaAppState appState,
    Offset origin,
  ) async {
    const codes = ['system', 'en', 'ru', 'fr'];
    await _showAnchoredMiniCard(
      context: context,
      origin: origin,
      itemCount: codes.length,
      builder: (ctx, setLocal) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final code in codes)
              _miniPickerRow(
                context: ctx,
                selected: code == appState.languageCode,
                onTap: () {
                  appState.setLanguageCode(code);
                  _refresh(() {});
                  setLocal(() {});
                },
                leading: _languageIcon(code),
                label: TiltLabel(stable: true, child: Text(_languageLabel(context, code))),
              ),
          ],
        );
      },
    );
  }

  Future<void> _showFontMenu(
    BuildContext context,
    AgyshaAppState appState,
    Offset origin,
  ) async {
    const fonts = ['ordinary', 'caveat'];
    await _showAnchoredMiniCard(
      context: context,
      origin: origin,
      itemCount: fonts.length,
      builder: (ctx, setLocal) {
        String fontLabel(String f) => f == 'caveat'
            ? 'Caveat'
            : Translations.t('fontOrdinary', ctx, 'Обычный');
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final f in fonts)
              _miniPickerRow(
                context: ctx,
                selected: f == appState.fontFamily,
                onTap: () {
                  appState.setFontFamily(f);
                  _refresh(() {});
                  setLocal(() {});
                },
                label: TiltLabel(stable: true, child: Text(
                  fontLabel(f),
                  style: f == 'caveat'
                      ? const TextStyle(fontFamily: 'Caveat', fontSize: 23)
                      : null,
                )),
              ),
          ],
        );
      },
    );
  }

  Widget _miniPickerRow({
    required BuildContext context,
    required bool selected,
    required VoidCallback onTap,
    required Widget label,
    Widget? leading,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return PressScale(
      pressedScale: 0.96,
      enableTilt: true,
      maxTiltAngle: .15,
      softTilt: true,
      duration: const Duration(milliseconds: 110),
      releaseDuration: const Duration(milliseconds: 240),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeInOutSine,
          height: _pickerItemHeight,
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: selected
                ? cs.primary.withValues(alpha: 0.16)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              if (leading != null) ...[
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: KeyedSubtree(key: ValueKey(leading), child: leading),
                ),
                const SizedBox(width: 11),
              ],
              Expanded(
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeInOutSine,
                  style: theme.textTheme.bodyLarge!.copyWith(
                    color: selected ? cs.primary : cs.onSurface,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TiltLabel(stable: true, child: label),
                  ),
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, anim) => ScaleTransition(
                  scale: anim,
                  child: FadeTransition(opacity: anim, child: child),
                ),
                child: selected
                    ? Icon(
                        Icons.check_rounded,
                        key: const ValueKey('check'),
                        size: 20,
                        color: cs.primary,
                      )
                    : const SizedBox(
                        key: ValueKey('no_check'),
                        width: 20,
                        height: 20,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Общий механизм мини-карточки: позиция считается от точки тапа,
  /// масштаб растёт из этой же точки (alignment), карточка не уезжает за
  /// край экрана и не закрывается при выборе пункта — только тапом мимо.
  Future<void> _showAnchoredMiniCard({
    required BuildContext context,
    required Offset origin,
    required int itemCount,
    required Widget Function(BuildContext, StateSetter) builder,
  }) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    final size = overlay?.size ?? MediaQuery.sizeOf(context);
    final point = overlay?.globalToLocal(origin) ?? origin;
    const gap = 10.0;
    const edge = 12.0;
    final height = _pickerItemHeight * itemCount + _pickerPadV * 2;

    // Открываем в сторону, где больше места: карточка прижата к пальцу
    // и не перекрывает саму плитку.
    var left = point.dx - 22;
    if (left + _pickerWidth > size.width - edge) {
      left = point.dx - _pickerWidth + 22;
    }
    left = left.clamp(edge, math.max(edge, size.width - _pickerWidth - edge));

    var top = point.dy + gap;
    if (top + height > size.height - edge) {
      top = point.dy - height - gap;
    }
    top = top.clamp(edge, math.max(edge, size.height - height - edge));

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '',
      barrierColor: Colors.black.withValues(alpha: 0.22),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (ctx, _, _) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            final theme = Theme.of(ctx);
            final cs = theme.colorScheme;
            return Stack(
              children: [
                Positioned(
                  left: left,
                  top: top,
                  width: _pickerWidth,
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      height: height,
                      padding: const EdgeInsets.symmetric(
                        vertical: _pickerPadV,
                        horizontal: 6,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color.alphaBlend(
                              cs.primary.withValues(alpha: 0.10),
                              cs.surfaceContainerHigh,
                            ),
                            cs.surfaceContainerHigh,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: cs.primary.withValues(alpha: 0.28),
                          width: 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.42),
                            blurRadius: 26,
                            spreadRadius: -4,
                            offset: const Offset(0, 12),
                          ),
                          BoxShadow(
                            color: cs.primary.withValues(alpha: 0.16),
                            blurRadius: 18,
                            spreadRadius: -6,
                          ),
                        ],
                      ),
                      child: builder(ctx, setLocal),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
      transitionBuilder: (ctx, anim, _, child) {
        // Карточка проявляется на месте: лёгкое увеличение с 0.96 и мягкое
        // проявление, без «вылета из пальца» и без пружинного перелёта.
        // После завершения анимации обёртка снимается совсем, чтобы
        // 3D-наклон строк рисовался тем же чётким сглаженным путём, что и
        // везде в приложении.
        return AnimatedBuilder(
          animation: anim,
          child: child,
          builder: (context, child) {
            if (anim.status == AnimationStatus.completed) return child!;
            final t = CurvedAnimation(
              parent: anim,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            ).value;
            return Opacity(
              opacity: t,
              child: Transform.scale(scale: 0.96 + 0.04 * t, child: child),
            );
          },
        );
      },
    );
  }
}

/// Значок «язык системы»: тонкий глобус с меридианом и орбитой спутника —
/// система сама выбирает язык, поэтому у глобуса есть спутник.
class _LanguageMark extends StatelessWidget {
  const _LanguageMark({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final ink = Color.lerp(
      Theme.of(context).colorScheme.primary,
      Colors.white,
      0.28,
    )!;
    return CustomPaint(
      size: Size.square(size),
      painter: _LanguageMarkPainter(ink),
    );
  }
}

class _LanguageMarkPainter extends CustomPainter {
  const _LanguageMarkPainter(this.ink);

  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final c = Offset(size.width / 2, size.height * 0.52);
    final r = s * 0.355;
    final sw = (s * 0.085).clamp(1.3, 2.0).toDouble();
    final stroke = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round;

    // Шар: внешний круг и узкий меридиан.
    canvas.drawCircle(c, r, stroke);
    canvas.drawOval(
      Rect.fromCenter(center: c, width: r * 0.92, height: r * 2),
      stroke,
    );
    // Две мягкие дуги широты вместо одной жёсткой прямой.
    final lat = Path()
      ..moveTo(c.dx - r * 0.93, c.dy - r * 0.36)
      ..quadraticBezierTo(
        c.dx,
        c.dy - r * 0.06,
        c.dx + r * 0.93,
        c.dy - r * 0.36,
      )
      ..moveTo(c.dx - r * 0.93, c.dy + r * 0.36)
      ..quadraticBezierTo(
        c.dx,
        c.dy + r * 0.06,
        c.dx + r * 0.93,
        c.dy + r * 0.36,
      );
    canvas.drawPath(
      lat,
      Paint()
        ..color = ink.withValues(alpha: 0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw * 0.85
        ..strokeCap = StrokeCap.round,
    );
    // Спутник на орбите сверху справа: «язык берётся из системы».
    final sat = Offset(c.dx + r * 1.02, c.dy - r * 1.06);
    canvas.drawCircle(sat, sw * 0.95, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(covariant _LanguageMarkPainter oldDelegate) =>
      oldDelegate.ink != ink;
}
