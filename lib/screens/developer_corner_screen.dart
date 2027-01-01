import 'dart:async';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../utils/context_menu.dart';
import '../utils/italic_controller.dart';
import '../utils/design_tokens.dart';
import '../widgets/press_scale.dart';
import '../widgets/tilt_surface.dart';
import '../widgets/smooth_char_counter.dart';
import '../widgets/smooth_typing.dart';
import '../widgets/smooth_tooltip.dart' show BackButtonTooltip;

/// Единая «карточная» пластика экрана — в стиле карточек питания:
/// тёплый градиент от поверхности к насыщенной, тонкая цветная кайма
/// и мягкая тень. Никаких «вырвиглазно светлых» серых плашек посередине.
BoxDecoration devCardDecoration(ThemeData theme, Color accent) {
  final cs = theme.colorScheme;
  return BoxDecoration(
    borderRadius: BorderRadius.circular(20),
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [cs.surface, cs.surfaceContainerHighest.withValues(alpha: 0.42)],
    ),
    border: Border.all(color: accent.withValues(alpha: 0.30), width: 1.1),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.07),
        blurRadius: 16,
        offset: const Offset(0, 7),
      ),
    ],
  );
}

/// Нижние карточки уголка: «кольцо» как в питании + извилистая линия
/// (мягкий серпантин вдоль каймы, амплитуда затухает к углам — дуги
/// остаются чистыми). Рисуется поверх содержимого узкой полосой по
/// краю, на тапы не мешает.
Widget devWavyTile(
  BuildContext context, {
  required Widget child,
  required Color accent,
}) {
  final theme = Theme.of(context);
  final cs = theme.colorScheme;
  final dark = theme.brightness == Brightness.dark;
  // ПЕРЕФЕРИЙНАЯ ГРАНИЦА ПЕРЕРИСОВКИ: каждая плитка — собственный raster.
  // Тактильный 3D-наклон и плавная отдача уменьшения всей карточки целиком.
  return RepaintBoundary(
    child: PressScale(
      liquidCard: true,
      pressedScale: 0.985,
      enableTilt: true,
      duration: const Duration(milliseconds: 140),
      releaseDuration: const Duration(milliseconds: 220),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              accent.withValues(alpha: dark ? 0.60 : 0.42),
              accent.withValues(alpha: dark ? 0.12 : 0.10),
              cs.tertiary.withValues(alpha: dark ? 0.45 : 0.28),
            ],
            stops: const <double>[0, 0.55, 1],
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.34 : 0.14),
              blurRadius: 16,
              spreadRadius: -6,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        padding: const EdgeInsets.all(1.3),
        child: Stack(
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.all(
                Radius.circular(Radii.ringInner),
              ),
              child: ColoredBox(
                // Плотная подложка, чтобы градиент кольца не просвечивал
                // сквозь карточку посередине.
                color: cs.surface,
                // Своя Material на каждой плитке: волна InkWell рисуется на
                // ближайшей и раньше уходила на Material диалога — то есть
                // прямоугольником, без скругления 20. Отсюда «фон заезжал за
                // бока» при зажатии у края. Здесь она клипается по кайме.
                child: Material(
                  type: MaterialType.transparency,
                  borderRadius: BorderRadius.circular(20),
                  clipBehavior: Clip.antiAlias,
                  child: child,
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                // Змеёвая кайма рисуется раз-и-навсегда: своя граница не даёт
                // растеризованному слою пересчитываться, когда в карточке
                // анимируется контент.
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _SquigglyRingPainter(
                      color: accent.withValues(alpha: 0.60),
                      radius: Radii.ringInner,
                      amplitude: 1.6,
                      wavelength: 9,
                      inset: 1.1,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class DeveloperModePasswordDialog extends StatefulWidget {
  final String title;
  final String prompt;
  static const developerCornerCode = '5283';
  final String invalidCode;
  final String cancelLabel;
  final String unlockLabel;
  final VoidCallback onCancel;
  final Future<void> Function() onUnlock;

  /// Код, который открывает диалог. По умолчанию — код «Уголка
  /// разработчика»; меню отладки передаёт свой код (0625).
  final String code;

  const DeveloperModePasswordDialog({
    super.key,
    required this.title,
    required this.prompt,
    required this.invalidCode,
    required this.cancelLabel,
    required this.unlockLabel,
    required this.onCancel,
    required this.onUnlock,
    this.code = developerCornerCode,
  });

  @override
  State<DeveloperModePasswordDialog> createState() =>
      _DeveloperModePasswordDialogState();
}

class _DeveloperModePasswordDialogState
    extends State<DeveloperModePasswordDialog> {
  final _controller = ItalicController();
  final _maskedController = ItalicController();
  final _focusNode = FocusNode();
  bool _invalid = false;
  bool _busy = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_handleFocusChanged);
    _controller.addListener(_syncMaskedPin);
  }

  void _syncMaskedPin() {
    final masked = '•' * _controller.text.length;
    final sourceSelection = _controller.selection;
    final offset = sourceSelection.isValid
        ? sourceSelection.extentOffset.clamp(0, masked.length)
        : masked.length;
    final selection = TextSelection.collapsed(offset: offset);
    if (_maskedController.text == masked &&
        _maskedController.selection == selection) {
      return;
    }
    _maskedController.value = TextEditingValue(
      text: masked,
      selection: selection,
    );
  }

  void _handleFocusChanged() {
    if (mounted) setState(() => _focused = _focusNode.hasFocus);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChanged);
    _controller.removeListener(_syncMaskedPin);
    _focusNode.dispose();
    _controller.dispose();
    _maskedController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_controller.text != widget.code) {
      setState(() => _invalid = true);
      return;
    }
    // Lock out repeated taps without repainting the button before its route
    // closes; that one-frame disabled/spinner flash looked like a blink.
    _busy = true;
    setState(() => _invalid = false);
    try {
      await widget.onUnlock();
    } catch (_) {
      // Keep the button's geometry stable while the dialog reports a failed
      // unlock attempt; successful unlock closes the route while still busy.
      _busy = false;
      if (mounted) setState(() => _invalid = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = colors.primary;
    return Transform.translate(
      // Keep a fixed position while the keyboard animates; a changing inset
      // used to move the whole dialog by dozens of pixels on focus.
      offset: const Offset(0, -18),
      child: MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 22,
            vertical: 24,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 420,
              maxHeight: MediaQuery.sizeOf(context).height * 0.82,
            ),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(30),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.lerp(accent, Colors.white, 0.62)!,
                    accent.withValues(alpha: 0.5),
                    Color.lerp(accent, Colors.black, 0.14)!,
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.24),
                    blurRadius: 34,
                    offset: const Offset(0, 14),
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.28),
                    blurRadius: 28,
                    offset: const Offset(0, 16),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(1.2),
              child: Container(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(29),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(29),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 240),
                          width: 62,
                          height: 62,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: accent.withValues(alpha: 0.12),
                            border: Border.all(
                              color: accent.withValues(
                                alpha: _focused ? 0.85 : 0.32,
                              ),
                              width: _focused ? 1.8 : 1.2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: accent.withValues(
                                  alpha: _focused ? 0.26 : 0.12,
                                ),
                                blurRadius: _focused ? 22 : 12,
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.lock_outline_rounded,
                            size: 30,
                            color: accent,
                          ),
                        ),
                        const SizedBox(height: 18),
                        TiltLabel(
                          stable: true,
                          child: Text(
                            widget.title,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(height: 7),
                        TiltLabel(
                          stable: true,
                          child: Text(
                            widget.prompt,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                              height: 1.45,
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 240),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(19),
                            boxShadow: [
                              BoxShadow(
                                color: (_invalid ? colors.error : accent)
                                    .withValues(alpha: _focused ? 0.16 : 0.06),
                                blurRadius: _focused ? 18 : 8,
                              ),
                            ],
                          ),
                          child: Stack(
                            alignment: Alignment.centerLeft,
                            children: [
                              SmoothTyping(
                                controller: _maskedController,
                                smoothCursor: true,
                                style: theme.textTheme.bodyLarge,
                                duration: const Duration(milliseconds: 190),
                                eraseDuration: const Duration(
                                  milliseconds: 240,
                                ),
                                ghosts: true,
                                cursorColor: accent,
                                builder: (typingStyle) => TextField(
                                  selectionControls: SmoothTyping.balls(
                                    context,
                                  ),
                                  style: typingStyle,
                                  controller: _controller,
                                  focusNode: _focusNode,
                                  autofocus: false,
                                  keyboardType: TextInputType.number,
                                  textInputAction: TextInputAction.done,
                                  obscureText: true,
                                  obscuringCharacter: '•',
                                  // Долгое нажатие, селекция и мениск —
                                  // ВЫКЛЮЧЕНЫ: PIN-код — не текст для
                                  // выделения и копирования, зажатие
                                  // раньше выкидывало «выделение» и
                                  // меню поверх масок.
                                  enableInteractiveSelection: false,
                                  maxLength: 4,
                                  enableSuggestions: false,
                                  autocorrect: false,
                                  // The animated overlay owns the only caret.
                                  showCursor: !SmoothTyping.animatedCaret(
                                    context,
                                  ),
                                  cursorOpacityAnimates: false,
                                  magnifierConfiguration:
                                      TextMagnifierConfiguration.disabled,
                                  contextMenuBuilder: minimalContextMenuBuilder,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  buildCounter: smoothCharCounterBuilder,
                                  onChanged: (_) {
                                    if (_invalid) {
                                      setState(() => _invalid = false);
                                    }
                                  },
                                  onSubmitted: (_) => _submit(),
                                  decoration: InputDecoration(
                                    // Подсказку рисуем своим слоем ниже
                                    // (см. второй ребёнок Stack): штатный
                                    // hintText исчезал РЫВКОМ на первом
                                    // символе.
                                    prefixIcon: Icon(
                                      Icons.pin_outlined,
                                      color: colors.onSurfaceVariant,
                                    ),
                                    filled: true,
                                    fillColor: colors.surfaceContainerHighest
                                        .withValues(alpha: 0.46),
                                    contentPadding: const EdgeInsets.symmetric(
                                      vertical: 17,
                                      horizontal: 18,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(19),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(19),
                                      borderSide: BorderSide(
                                        color: colors.outlineVariant.withValues(
                                          alpha: 0.7,
                                        ),
                                      ),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(19),
                                      borderSide: BorderSide(
                                        color: _invalid ? colors.error : accent,
                                        width: 1.8,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              // Плавный переход «пусто ↔ ввод»: точки
                              // плейсхолдера мягко гаснут с началом ввода
                              // и так же мягко возвращаются, когда PIN
                              // стёрт до нуля.
                              IgnorePointer(
                                child: ValueListenableBuilder<TextEditingValue>(
                                  valueListenable: _maskedController,
                                  builder: (context, value, _) =>
                                      AnimatedOpacity(
                                        opacity: value.text.isEmpty ? 1 : 0,
                                        duration: const Duration(
                                          milliseconds: 320,
                                        ),
                                        curve: Curves.easeInOutCubic,
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            left: 50,
                                          ),
                                          child: TiltLabel(
                                            stable: true,
                                            child: Text(
                                              widget.code ==
                                                      DeveloperModePasswordDialog
                                                          .developerCornerCode
                                                  ? 'Такси Делюкс'
                                                  : '••••',
                                              style: theme.textTheme.bodyLarge
                                                  ?.copyWith(
                                                    color: colors
                                                        .onSurfaceVariant
                                                        .withValues(
                                                          alpha: 0.42,
                                                        ),
                                                    letterSpacing: .3,
                                                  ),
                                            ),
                                          ),
                                        ),
                                      ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(
                          height: 26,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: ExcludeSemantics(
                              excluding: !_invalid,
                              child: AnimatedOpacity(
                                opacity: _invalid ? 1 : 0,
                                duration: const Duration(milliseconds: 240),
                                curve: Curves.easeInOut,
                                child: TiltLabel(
                                  stable: true,
                                  child: Text(
                                    widget.invalidCode,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.error,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),
                        Row(
                          children: [
                            Expanded(
                              child: PressScale(
                                pressedScale: 0.96,
                                enableTilt: true,
                                duration: const Duration(milliseconds: 140),
                                releaseDuration: const Duration(
                                  milliseconds: 220,
                                ),
                                child: TextButton(
                                  onPressed: _busy ? null : widget.onCancel,
                                  child: TiltLabel(
                                    stable: true,
                                    child: Text(widget.cancelLabel),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: PressScale(
                                pressedScale: 0.96,
                                enableTilt: true,
                                duration: const Duration(milliseconds: 140),
                                releaseDuration: const Duration(
                                  milliseconds: 220,
                                ),
                                child: FilledButton.icon(
                                  onPressed: _submit,
                                  icon: const Icon(
                                    Icons.lock_open_rounded,
                                    size: 18,
                                  ),
                                  label: TiltLabel(
                                    stable: true,
                                    child: Text(widget.unlockLabel),
                                  ),
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 15,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(15),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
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
}

class DeveloperCornerScreen extends StatefulWidget {
  final String title;
  final String controlsLabel;
  final String disableLabel;
  final Future<void> Function() onDisable;
  final Widget? featured;
  final Widget? diagnostics;
  final List<Widget> children;
  final Color accent;

  const DeveloperCornerScreen({
    super.key,
    required this.title,
    required this.controlsLabel,
    required this.disableLabel,
    required this.onDisable,
    this.featured,
    this.diagnostics,
    required this.children,
    required this.accent,
  });

  @override
  State<DeveloperCornerScreen> createState() => _DeveloperCornerScreenState();
}

class _DeveloperCornerScreenState extends State<DeveloperCornerScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      FocusManager.instance.primaryFocus?.unfocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          FocusManager.instance.primaryFocus?.unfocus();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: const BackButtonTooltip(),
          title: TiltLabel(
            stable: true,
            doubleSample: true,
            child: Text(
              widget.title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: colors.onSurface.withValues(alpha: .81),
              ),
            ),
          ),
          centerTitle: true,
          backgroundColor: Colors.transparent,
        ),
        body: SafeArea(
          top: false,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 700),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.featured case final featured?) ...[
                      devWavyTile(
                        context,
                        accent: widget.accent,
                        child: featured,
                      ),
                    ],
                    if (widget.diagnostics case final diagnostics?)
                      devWavyTile(
                        context,
                        accent: widget.accent,
                        child: diagnostics,
                      ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        ExcludeSemantics(
                          child: CustomPaint(
                            size: const Size.square(27),
                            painter: _ExperimentOrbit(widget.accent),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: TiltLabel(
                            stable: true,
                            child: Text(
                              widget.controlsLabel,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: widget.accent,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.1,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    for (final item in widget.children)
                      devWavyTile(context, accent: widget.accent, child: item),
                    const SizedBox(height: 22),
                    Align(
                      alignment: Alignment.center,
                      child: PressScale(
                        pressedScale: .88,
                        softTilt: true,
                        maxTiltAngle: .16,
                        minTapProgress: .34,
                        curve: Curves.easeInOutSine,
                        releaseCurve: Curves.easeInOutSine,
                        duration: const Duration(milliseconds: 390),
                        releaseDuration: const Duration(milliseconds: 620),
                        pressOverlay: pressTintOverlay(
                          BorderRadius.circular(26),
                        ),
                        child: TextButton.icon(
                          onPressed: widget.onDisable,
                          icon: const Icon(
                            Icons.lock_outline_rounded,
                            size: 18,
                          ),
                          label: TiltLabel(
                            stable: true,
                            doubleSample: true,
                            child: Text(
                              widget.disableLabel,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          style: TextButton.styleFrom(
                            overlayColor: Colors.transparent,
                            splashFactory: NoSplash.splashFactory,
                            foregroundColor: colors.error.withValues(
                              alpha: .78,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 12,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Извилистая кайма для нижних карточек уголка: контур скруглённого
/// прямоугольника, у которого прямые стороны «прорисованы» мягким
/// серпантином (синус по периметру). Амплитуда на концах каждого сегмента
/// нулевая, поэтому волна бесшовно входит в чистые дуги углов. Аппаратно
/// дёшево: один Painter на карточку, RepaintBoundary-соседи не тревожит.
class _SquigglyRingPainter extends CustomPainter {
  final Color color;
  final double radius;
  final double amplitude;
  final double wavelength;
  final double inset;

  const _SquigglyRingPainter({
    required this.color,
    required this.radius,
    required this.amplitude,
    required this.wavelength,
    required this.inset,
  });

  void _addWaveSegment(Path path, Offset start, Offset end, Offset normal) {
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len <= 0) {
      path.lineTo(end.dx, end.dy);
      return;
    }
    final waves = math.max((len / wavelength).round(), 1);
    final steps = waves * 14;
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      // Синус с нулём на краях сегмента: торцы точно встают в дуги углов.
      final amp = math.sin(t * waves * 2 * math.pi) * amplitude;
      final ox = start.dx + dx * t + normal.dx * amp;
      final oy = start.dy + dy * t + normal.dy * amp;
      if (i == 0) {
        path.moveTo(ox, oy);
      } else {
        path.lineTo(ox, oy);
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width - inset * 2;
    final h = size.height - inset * 2;
    if (w <= 0 || h <= 0) return;
    final r = math.min(radius - inset, math.min(w, h) / 2);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path();
    const right = Offset(1, 0); // нормаль правой стороны — наружу
    const down = Offset(0, 1);
    const left = Offset(-1, 0);
    const up = Offset(0, -1);
    final o = Offset(inset, inset);

    // Верх: (r,0) → (w-r,0), нормаль наружу вверх.
    _addWaveSegment(path, o + Offset(r, 0), o + Offset(w - r, 0), up);
    // Угол TR: дуга центр (w-r, r), от -90° до 0°.
    path.arcTo(
      Rect.fromCircle(center: o + Offset(w - r, r), radius: r),
      -math.pi / 2,
      math.pi / 2,
      false,
    );
    // Право: (w,r) → (w,h-r), нормаль наружу вправо.
    _addWaveSegment(path, o + Offset(w, r), o + Offset(w, h - r), right);
    path.arcTo(
      Rect.fromCircle(center: o + Offset(w - r, h - r), radius: r),
      0,
      math.pi / 2,
      false,
    );
    // Низ: (w-r,h) → (r,h), нормаль наружу вниз (обратный ход по x).
    _addWaveSegment(path, o + Offset(w - r, h), o + Offset(r, h), down);
    path.arcTo(
      Rect.fromCircle(center: o + Offset(r, h - r), radius: r),
      math.pi / 2,
      math.pi / 2,
      false,
    );
    // Лево: (0,h-r) → (0,r), нормаль наружу влево.
    _addWaveSegment(path, o + Offset(0, h - r), o + Offset(0, r), left);
    path.arcTo(
      Rect.fromCircle(center: o + Offset(r, r), radius: r),
      math.pi,
      math.pi / 2,
      false,
    );

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SquigglyRingPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.amplitude != amplitude ||
      oldDelegate.wavelength != wavelength;
}

class _ExperimentOrbit extends CustomPainter {
  const _ExperimentOrbit(this.ink);
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    final pen = Paint()
      ..isAntiAlias = true
      ..color = ink.withValues(alpha: .75)
      ..strokeWidth = 1.45
      ..style = PaintingStyle.stroke;
    const orbit = Rect.fromLTWH(-12, -4.8, 24, 9.6);
    for (var i = 0; i < 3; i++) {
      canvas.drawOval(orbit, pen);
      canvas.rotate(math.pi / 3);
    }
    pen.style = PaintingStyle.fill;
    canvas.drawCircle(Offset.zero, 2.45, pen..color = ink);
    canvas.drawCircle(const Offset(9.8, -2.7), 1.85, pen);
  }

  @override
  bool shouldRepaint(_ExperimentOrbit old) => ink != old.ink;
}
