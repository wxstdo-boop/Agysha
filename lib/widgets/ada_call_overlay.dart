import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;

import '../l10n/translations.dart';
import '../services/haptics.dart';
import '../utils/design_tokens.dart';
import '../utils/motion_prefs.dart';
import 'ada_avatars.dart';
import 'ada_space_backdrop.dart';
import 'ada_winter.dart';
import 'press_scale.dart';
import 'tilt_surface.dart';
import 'smooth_tooltip.dart';

enum AdaCallStatus {
  connecting,
  listening,
  thinking,
  speaking,
  muted,
  paused,
  error,
}

/// Состояние голосового звонка. Иммутабельно: чат обновляет его через
/// [ValueNotifier], поэтому частичные результаты речи не пересобирают ленту
/// сообщений — только сам оверлей.
class AdaCallUiState {
  final bool active;
  final AdaCallStatus status;
  final String partial;
  final String lastUser;
  final String lastAnswer;
  final String error;
  final bool muted;
  final bool resumingMic;
  final DateTime? startedAt;

  const AdaCallUiState({
    this.active = false,
    this.status = AdaCallStatus.connecting,
    this.partial = '',
    this.lastUser = '',
    this.lastAnswer = '',
    this.error = '',
    this.muted = false,
    this.resumingMic = false,
    this.startedAt,
  });

  AdaCallUiState copyWith({
    bool? active,
    AdaCallStatus? status,
    String? partial,
    String? lastUser,
    String? lastAnswer,
    String? error,
    bool? muted,
    bool? resumingMic,
    DateTime? startedAt,
  }) {
    return AdaCallUiState(
      active: active ?? this.active,
      status: status ?? this.status,
      partial: partial ?? this.partial,
      lastUser: lastUser ?? this.lastUser,
      lastAnswer: lastAnswer ?? this.lastAnswer,
      error: error ?? this.error,
      muted: muted ?? this.muted,
      resumingMic: resumingMic ?? this.resumingMic,
      startedAt: startedAt ?? this.startedAt,
    );
  }
}

/// Кнопка звонка рядом с отправкой: нейтральная «стеклянная» капсула,
/// алый кант и собственный глиф «трубка + волны». Не повторяет градиент
/// отправки, но живёт с ней в одной семье.
class AdaCallButton extends StatelessWidget {
  final bool active;
  final bool enabled;
  final VoidCallback onTap;

  const AdaCallButton({
    super.key,
    this.active = false,
    this.enabled = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final reducedMotion =
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    final duration = reducedMotion
        ? Duration.zero
        : const Duration(milliseconds: 400);
    final title = Translations.t('adaCall', context, 'Позвонить Аде');
    final waiting = Translations.t('adaCallWait', context);
    return Semantics(
      button: true,
      enabled: enabled,
      label: title,
      hint: enabled ? null : waiting,
      child: PressScale(
        enabled: enabled && !reducedMotion,
        enableTilt: false,
        pressedScale: 0.90,
        duration: const Duration(milliseconds: 160),
        child: TweenAnimationBuilder<Offset>(
          // Keep the glass underneath the ink, as on the in-call controls.
          tween: Tween<Offset>(end: Offset(enabled ? 1 : 0, active ? 1 : 0)),
          duration: duration,
          curve: Curves.easeInOutSine,
          builder: (context, painted, glyph) => DecoratedBox(
            key: const ValueKey('ada_call_button_glass'),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(
                    cs.surfaceContainer,
                    cs.surfaceContainerHigh,
                    painted.dx,
                  )!,
                  Color.lerp(
                    cs.surfaceContainerLow,
                    cs.surfaceContainerHighest,
                    painted.dx,
                  )!,
                ],
              ),
              border: Border.all(
                color: Color.lerp(
                  cs.onSurface.withValues(alpha: 0.12),
                  cs.primary.withValues(alpha: 0.40 + 0.45 * painted.dy),
                  painted.dx,
                )!,
                width: 1.3,
              ),
              boxShadow: [
                BoxShadow(
                  color: cs.primary.withValues(
                    alpha: (dark ? 0.16 : 0.12) * painted.dx,
                  ),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: SizedBox.square(
              dimension: 48,
              child: Material(
                color: Colors.transparent,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  splashColor: cs.primary.withValues(alpha: 0.085),
                  highlightColor: cs.primary.withValues(alpha: 0.045),
                  onTap: enabled
                      ? () {
                          Haptics.light();
                          onTap();
                        }
                      : null,
                  child: Center(
                    child: Opacity(
                      key: const ValueKey('ada_call_button_glyph'),
                      opacity: 0.38 + 0.62 * painted.dx,
                      child: glyph,
                    ),
                  ),
                ),
              ),
            ),
          ),
          child: Icon(Icons.phone_in_talk_rounded, size: 24, color: cs.primary),
        ),
      ),
    );
  }
}

/// Оставляет экран в дереве на время затухания, но убирает его из
/// обработки касаний и чтения экраном сразу после завершения звонка.
class AdaCallTransition extends StatefulWidget {
  final ValueListenable<AdaCallUiState> state;
  final Widget child;

  const AdaCallTransition({
    super.key,
    required this.state,
    required this.child,
  });

  @override
  State<AdaCallTransition> createState() => _AdaCallTransitionState();
}

class _AdaCallTransitionState extends State<AdaCallTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress;
  late final Animation<double> _opacity;
  late final Animation<Offset> _offset;
  late bool _active;

  bool get _reduceMotion =>
      MotionPrefs.shouldReduceMotion || MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    _active = widget.state.value.active;
    _progress = AnimationController(
      vsync: this,
      value: _active ? 1 : 0,
      duration: const Duration(milliseconds: 330),
      reverseDuration: const Duration(milliseconds: 290),
    )..addStatusListener(_animationStatus);
    // The same mapping in both directions means a quick reverse starts at
    // the actual fade/position; neither the layer nor the call screen rekeys.
    _opacity = _progress.drive(CurveTween(curve: Curves.easeInOutSine));
    _offset = _opacity.drive(
      Tween<Offset>(begin: const Offset(0, .010), end: Offset.zero),
    );
    widget.state.addListener(_callChanged);
    MotionPrefs.enabled.addListener(_motionChanged);
  }

  @override
  void didUpdateWidget(covariant AdaCallTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      oldWidget.state.removeListener(_callChanged);
      widget.state.addListener(_callChanged);
      _callChanged();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motionChanged();
  }

  void _animationStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !_active) setState(() {});
  }

  void _motionChanged() {
    if (_reduceMotion) _progress.value = _active ? 1 : 0;
  }

  void _callChanged() {
    final active = widget.state.value.active;
    if (active == _active) return; // Listening/thinking updates only the child.
    setState(() => _active = active);
    if (_reduceMotion) {
      _progress.value = active ? 1 : 0;
    } else if (active) {
      _progress.forward();
    } else {
      _progress.reverse();
    }
  }

  @override
  void dispose() {
    widget.state.removeListener(_callChanged);
    MotionPrefs.enabled.removeListener(_motionChanged);
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The call layer stays mounted while hidden so its first appearance never
    // pays for building and laying out the whole overlay on the tap frame.
    return Offstage(
      offstage: !_active && _progress.isDismissed,
      child: IgnorePointer(
        ignoring: !_active,
        child: ExcludeSemantics(
          excluding: !_active,
          child: FadeTransition(
            opacity: _opacity,
            child: SlideTransition(
              position: _offset,
              child: TickerMode(
                // Keep the last frame for fade-out, without ticking the
                // portrait/composer affordances behind a departing layer.
                enabled: _active,
                child: RepaintBoundary(child: widget.child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Полноэкранный оверлей звонка. Лежит ПОВЕРХ тела чата, поэтому лента и
/// поле ввода остаются под ним; звонок закрывается крестиком/красной
/// трубкой, и разговор остаётся в истории.
typedef AdaCallCharacterBuilder =
    Widget Function(BuildContext context, AdaCallStatus status);

class AdaCallOverlay extends StatefulWidget {
  final ValueListenable<AdaCallUiState> state;
  final VoidCallback onMute;
  final VoidCallback onEnd;
  final VoidCallback onRetry;
  final VoidCallback? onInterrupt;
  final AdaCallCharacterBuilder? characterBuilder;

  const AdaCallOverlay({
    super.key,
    required this.state,
    required this.onMute,
    required this.onEnd,
    required this.onRetry,
    this.onInterrupt,
    this.characterBuilder,
  });

  @override
  State<AdaCallOverlay> createState() => _AdaCallOverlayState();
}

class _AdaCallOverlayState extends State<AdaCallOverlay> {
  AdaCallUiState? _lastActiveFrame;
  DateTime? _endedAt;
  bool _prewarm = false;
  Timer? _prewarmTimer;
  final _callCanvasKey = GlobalKey();
  final _starAvatarKey = GlobalKey();
  final _avatarViewportKey = GlobalKey();
  final _starMicKey = GlobalKey();
  final _starHangupKey = GlobalKey();
  final _starAnchors = ValueNotifier<AdaCallStarAnchors?>(null);
  bool _anchorReadScheduled = false;

  static const _callPrewarmFrame = AdaCallUiState(
    active: false,
    status: AdaCallStatus.connecting,
  );

  void _scheduleAnchorRead() {
    if (_anchorReadScheduled) return;
    _anchorReadScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _anchorReadScheduled = false;
      if (!mounted) return;
      final canvas = _callCanvasKey.currentContext?.findRenderObject();
      if (canvas is! RenderBox || !canvas.attached || !canvas.hasSize) return;
      Rect? bounds(GlobalKey key) {
        final box = key.currentContext?.findRenderObject();
        if (box is! RenderBox || !box.attached || !box.hasSize) return null;
        return box.localToGlobal(Offset.zero, ancestor: canvas) & box.size;
      }

      final avatar = bounds(_starAvatarKey);
      final viewport = bounds(_avatarViewportKey);
      final mic = bounds(_starMicKey);
      final hangup = bounds(_starHangupKey);
      _starAnchors.value =
          avatar == null ||
              viewport == null ||
              !viewport.contains(avatar.bottomCenter - const Offset(0, 1)) ||
              mic == null ||
              hangup == null
          ? null
          : (avatar: avatar, mic: mic, hangup: hangup);
    });
  }

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onState);
    MotionPrefs.enabled.addListener(_onState);
    // Build the hidden overlay once the chat has settled, so entering a call
    // reuses a warm element tree instead of hitching on its first frame.
    _prewarmTimer = Timer(const Duration(milliseconds: 450), () {
      if (mounted && _lastActiveFrame == null && !_prewarm) {
        setState(() => _prewarm = true);
      }
    });
  }

  @override
  void didUpdateWidget(covariant AdaCallOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      oldWidget.state.removeListener(_onState);
      widget.state.addListener(_onState);
    }
  }

  @override
  void dispose() {
    _prewarmTimer?.cancel();
    widget.state.removeListener(_onState);
    MotionPrefs.enabled.removeListener(_onState);
    _starAnchors.dispose();
    super.dispose();
  }

  void _onState() {
    if (mounted) setState(() {});
  }

  String _statusLabel(BuildContext context, AdaCallStatus status) {
    switch (status) {
      case AdaCallStatus.connecting:
        return Translations.t('adaCallConnecting', context, 'Соединяюсь…');
      case AdaCallStatus.listening:
        return Translations.t('adaCallListening', context, 'Слушаю…');
      case AdaCallStatus.thinking:
        return Translations.t('adaCallThinking', context, 'Ада думает…');
      case AdaCallStatus.speaking:
        return Translations.t('adaCallSpeaking', context, 'Ада говорит…');
      case AdaCallStatus.muted:
        return Translations.t('adaCallMuted', context, 'Микрофон выключен');
      case AdaCallStatus.paused:
        return Translations.t('adaCallPaused', context, 'Звонок на паузе');
      case AdaCallStatus.error:
        return Translations.t('adaCallErrorTitle', context, 'Не получилось');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final current = widget.state.value;
    if (current.active) {
      _lastActiveFrame = current;
      _endedAt = null;
    } else {
      _endedAt ??= DateTime.now();
    }
    // Состояние микрофона уже сброшено, но переход ещё гасит
    // предыдущий экран. Рисуем последний кадр вместо пустого контейнера.
    final s =
        _lastActiveFrame ?? (_prewarm ? _callPrewarmFrame : null);
    if (s == null) return const SizedBox.shrink();
    _scheduleAnchorRead();

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: AnimatedContainer(
        key: const ValueKey('ada_call_backdrop'),
        duration: _transitionDuration,
        curve: Curves.easeInOutCubic,
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          gradient: RadialGradient(
            center: const Alignment(0, -0.65),
            radius: 1.25,
            colors: [
              Color.lerp(
                cs.surfaceContainerHigh,
                s.muted ? cs.onSurfaceVariant : cs.primary,
                s.muted ? 0.06 : (dark ? 0.18 : 0.11),
              )!,
              cs.surfaceContainerLow,
            ],
          ),
        ),
        child: Stack(
          key: _callCanvasKey,
          fit: StackFit.expand,
          children: [
            const AdaSpaceBackdrop(animate: false, drawBlackHole: false),
            AdaCallStarLinks(anchors: _starAnchors),
            SafeArea(
              minimum: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  _topBar(context, s),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        _scheduleAnchorRead();
                        final avatarSize = (constraints.maxHeight * 0.48)
                            .clamp(72.0, 216.0)
                            .toDouble();
                        return NotificationListener<ScrollNotification>(
                          onNotification: (_) {
                            _scheduleAnchorRead();
                            return false;
                          },
                          child: SingleChildScrollView(
                            key: _avatarViewportKey,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Column(
                              children: [
                                if (widget.characterBuilder case final builder?)
                                  SizedBox(
                                    key: const ValueKey(
                                      'ada_call_character_stage',
                                    ),
                                    width: double.infinity,
                                    height: (constraints.maxHeight * 0.60)
                                        .clamp(72.0, 360.0),
                                    child: ClipRect(
                                      child: IgnorePointer(
                                        child: RepaintBoundary(
                                          child: builder(context, s.status),
                                        ),
                                      ),
                                    ),
                                  )
                                else ...[
                                  _avatarStage(context, avatarSize),
                                  _characterPreviewBadge(context),
                                ],
                                const SizedBox(height: 8),
                                _status(context, s),
                                _interruptSlot(
                                  context,
                                  visible:
                                      s.active &&
                                      !s.muted &&
                                      s.status == AdaCallStatus.speaking &&
                                      widget.onInterrupt != null,
                                ),
                                _reveal(
                                  s.status == AdaCallStatus.error
                                      ? _errorCard(context, s)
                                      : null,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  _controls(context, s),
                  const SizedBox(height: 12),
                ],
              ),
            ),
            const AdaCallBlackHole(),
          ],
        ),
      ),
    );
  }

  Duration get _transitionDuration => MotionPrefs.shouldReduceMotion
      ? Duration.zero
      : const Duration(milliseconds: 220);

  Widget _reveal(Widget? child) => AnimatedSize(
    duration: _transitionDuration,
    curve: Curves.easeOutCubic,
    alignment: Alignment.topCenter,
    child: AnimatedSwitcher(
      duration: _transitionDuration,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [
          for (final old in previous)
            IgnorePointer(child: ExcludeSemantics(child: old)),
          ?current,
        ],
      ),
      child: child == null
          ? const SizedBox(key: ValueKey(false), width: double.infinity)
          : Padding(
              key: const ValueKey(true),
              padding: const EdgeInsets.only(top: 12),
              child: child,
            ),
    ),
  );

  Widget _topBar(BuildContext context, AdaCallUiState s) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final label = DecoratedBox(
      decoration: BoxDecoration(
        color: cs.surface.withValues(alpha: 0.86),
        border: Border.all(color: cs.onSurface.withValues(alpha: 0.08)),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              width: 6,
              height: 6,
              duration: _transitionDuration,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: (s.status == AdaCallStatus.error ? cs.error : cs.primary)
                    .withValues(alpha: 0.75),
              ),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                Translations.t('adaCallTitle', context, 'Пограничье с Адой'),
                key: const ValueKey('ada_call_heading'),
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final elapsed = _ElapsedBadge(
      start: s.startedAt,
      endedAt: _endedAt,
      transitionDuration: _transitionDuration,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        // Don't spend half the available space on a Spacer. At large text
        // sizes the label can also move above the timer and wrap fully.
        if (constraints.maxWidth < 235 * scale) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(alignment: Alignment.centerLeft, child: label),
              const SizedBox(height: 4),
              Align(alignment: Alignment.centerRight, child: elapsed),
            ],
          );
        }
        return Row(
          children: [
            Expanded(
              child: Align(alignment: Alignment.centerLeft, child: label),
            ),
            const SizedBox(width: 8),
            elapsed,
          ],
        );
      },
    );
  }

  Widget _characterPreviewBadge(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Center(
        child: AdaSnow(
          child: DecoratedBox(
            key: const ValueKey('ada_call_3d_preview_badge'),
            decoration: ShapeDecoration(
              shape: StadiumBorder(
                side: BorderSide(color: cs.primary.withValues(alpha: 0.26)),
              ),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(
                    cs.surfaceContainerHigh,
                    cs.primary,
                    0.14,
                  )!.withValues(alpha: 0.94),
                  cs.surface.withValues(alpha: 0.90),
                ],
              ),
              shadows: [
                BoxShadow(
                  color: cs.shadow.withValues(alpha: 0.13),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Text(
                Translations.t('adaCall3dSoon', context),
                textAlign: TextAlign.center,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: cs.glassText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _avatarStage(BuildContext context, double size) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: PressScale(
            key: const ValueKey('ada_call_avatar_press'),
            artworkPerspective: true,
            enabled:
                !MediaQuery.disableAnimationsOf(context) &&
                !MotionPrefs.shouldReduceMotion,
            pressedScale: 0.965,
            // Even a centered press should visibly pivot the portrait;
            // the avatar keeps its existing compression and timing.
            maxTiltAngle: 0.16,
            duration: const Duration(milliseconds: 275),
            releaseDuration: const Duration(milliseconds: 420),
            // Same curve in both directions keeps the transform continuous
            // when the user releases halfway into the press.
            curve: Curves.easeInOutSine,
            repeatGuard: Duration.zero,
            child: KeyedSubtree(
              key: _starAvatarKey,
              child: Container(
                key: const ValueKey('ada_call_avatar_ring'),
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    width: 1.2,
                    color: cs.primary.withValues(alpha: 0.34),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: cs.primary.withValues(alpha: 0.09),
                      blurRadius: 16,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: AdaAvatar(size: size * (128 / 216), dimensional: true),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _status(BuildContext context, AdaCallUiState s) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final style = theme.textTheme.titleLarge?.copyWith(
      fontWeight: FontWeight.w600,
    );
    final labels = {
      for (final status in AdaCallStatus.values)
        status: _statusLabel(context, status),
    };
    // Keep the last spoken label while native recognition restarts. The
    // accessible label still reports the real state until the mic is ready.
    final displayed = s.resumingMic && s.status == AdaCallStatus.connecting
        ? AdaCallStatus.speaking
        : s.status;
    final motion =
        !MotionPrefs.shouldReduceMotion &&
        !MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Reserve enough height even on a narrow device with large text.
        // The two labels then fade in exactly the same slot instead of
        // growing/shrinking the status or moving its neighbour mid-fade.
        var height = 34.0;
        final measure = TextPainter(
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
        );
        for (final label in labels.values) {
          measure.text = TextSpan(text: label, style: style);
          measure.layout(maxWidth: constraints.maxWidth);
          if (measure.height > height) height = measure.height;
        }
        measure.dispose();
        return SizedBox(
          key: const ValueKey('ada_call_status_slot'),
          width: double.infinity,
          height: height,
          child: Semantics(
            liveRegion: true,
            label: labels[s.status],
            excludeSemantics: true,
            child: AnimatedSwitcher(
              duration: motion
                  ? const Duration(milliseconds: 300)
                  : Duration.zero,
              switchInCurve: Curves.easeInOutSine,
              switchOutCurve: Curves.easeInOutSine,
              layoutBuilder: (current, previous) => Stack(
                fit: StackFit.expand,
                children: [
                  for (final old in previous) Center(key: old.key, child: old),
                  if (current != null) Center(key: current.key, child: current),
                ],
              ),
              child: Text(
                labels[displayed]!,
                key: ValueKey('ada_call_status_${displayed.name}'),
                textAlign: TextAlign.center,
                style: style?.copyWith(
                  color: displayed == AdaCallStatus.error
                      ? cs.error
                      : cs.glassText,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _errorCard(BuildContext context, AdaCallUiState s) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      decoration: BoxDecoration(
        color: BrandColors.red.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: BrandColors.red.withValues(alpha: 0.34)),
      ),
      child: Column(
        children: [
          Text(
            s.error.isEmpty
                ? Translations.t(
                    'adaCallError',
                    context,
                    'Не расслышала. Попробуй ещё раз.',
                  )
                : s.error,
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: cs.onSurface),
          ),
          PressScale(
            softTilt: true,
            pressedScale: 0.94,
            maxTiltAngle: 0.07,
            duration: const Duration(milliseconds: 180),
            child: TextButton(
              onPressed: widget.onRetry,
              child: TiltLabel(child: Text(Translations.t('adaCallRetry', context, 'Повторить'))),
            ),
          ),
        ],
      ),
    );
  }

  Widget _controls(BuildContext context, AdaCallUiState s) {
    final cs = Theme.of(context).colorScheme;
    final micTint = s.muted ? cs.error : cs.primary;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _GlassControl(
          key: _starMicKey,
          icon: s.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
          label: s.muted
              ? Translations.t('adaCallUnmute', context, 'Включить микрофон')
              : Translations.t('adaCallMute', context, 'Выключить микрофон'),
          tint: micTint,
          foreground: s.muted ? cs.error : cs.onSurface,
          fill: [
            Color.lerp(
              cs.surfaceContainerHighest,
              micTint,
              0.13,
            )!.withValues(alpha: 0.92),
            Color.lerp(
              cs.surfaceContainer,
              micTint,
              0.12,
            )!.withValues(alpha: 0.76),
          ],
          diameter: 56,
          duration: _transitionDuration,
          onTap: widget.onMute,
        ),
        const SizedBox(width: 22),
        _GlassControl(
          key: _starHangupKey,
          icon: Icons.call_end_rounded,
          label: Translations.t('adaCallEnd', context, 'Завершить звонок'),
          tint: BrandColors.red,
          foreground: Colors.white,
          fill: [
            Color.lerp(
              BrandColors.red,
              BrandColors.freshRed,
              0.30,
            )!.withValues(alpha: 0.92),
            BrandColors.blood.withValues(alpha: 0.88),
          ],
          diameter: 70,
          duration: _transitionDuration,
          onTap: widget.onEnd,
          prominent: true,
        ),
      ],
    );
  }

  Widget _interruptSlot(BuildContext context, {required bool visible}) {
    if (widget.onInterrupt == null) return const SizedBox.shrink();
    final reduced =
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      key: const ValueKey('ada_call_interrupt_slot'),
      tween: Tween<double>(begin: 0, end: visible ? 1 : 0),
      duration: reduced ? Duration.zero : const Duration(milliseconds: 320),
      curve: Curves.easeInOutCubic,
      child: IgnorePointer(
        ignoring: !visible,
        child: ExcludeFocus(
          excluding: !visible,
          child: ExcludeSemantics(
            excluding: !visible,
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: _interruptButton(context),
            ),
          ),
        ),
      ),
      // Animate the entire pill in a stable slot. Clipping a shrinking slot
      // cuts the label and the rebound before the fade is done.
      builder: (context, amount, child) => Opacity(
        key: const ValueKey('ada_call_interrupt_opacity'),
        opacity: amount,
        child: Transform.translate(
          offset: Offset(0, reduced ? 0 : (1 - amount) * -5),
          child: child,
        ),
      ),
    );
  }

  Widget _interruptButton(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tint = cs.primary;
    final label = Translations.t('adaCallInterrupt', context);
    return PressScale(
      key: const ValueKey('ada_call_interrupt_press'),
      softTilt: true,
      enabled:
          !MediaQuery.disableAnimationsOf(context) &&
          !MotionPrefs.shouldReduceMotion,
      pressedScale: 0.94,
      maxTiltAngle: 0.10,
      duration: const Duration(milliseconds: 145),
      releaseDuration: const Duration(milliseconds: 290),
      releaseCurve: Curves.easeInOutCubic,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: StadiumBorder(side: BorderSide(color: cs.outline)),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color.alphaBlend(
                          tint.withValues(alpha: .13),
                          cs.surface,
                        ),
                        cs.surface,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          OutlinedButton.icon(
            key: const ValueKey('ada_call_interrupt'),
            onPressed: widget.onInterrupt,
            style: ButtonStyle(
              side: const WidgetStatePropertyAll(BorderSide.none),
              backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
              shape: const WidgetStatePropertyAll(StadiumBorder()),
              overlayColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.pressed)) {
                  return tint.withValues(alpha: 0.045);
                }
                if (states.contains(WidgetState.focused)) {
                  return tint.withValues(alpha: 0.08);
                }
                if (states.contains(WidgetState.hovered)) {
                  return tint.withValues(alpha: 0.035);
                }
                return null;
              }),
            ),
            icon: const Icon(Icons.record_voice_over_outlined),
            label: TiltLabel(child: Text(label)),
          ),
        ],
      ),
    );
  }
}

Widget _crossfade({required Duration duration, required Widget child}) =>
    AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeInOut,
      switchOutCurve: Curves.easeInOut,
      child: child,
    );

class _ElapsedBadge extends StatefulWidget {
  final DateTime? start;
  final DateTime? endedAt;
  final Duration transitionDuration;

  const _ElapsedBadge({
    required this.start,
    required this.endedAt,
    required this.transitionDuration,
  });

  @override
  State<_ElapsedBadge> createState() => _ElapsedBadgeState();
}

class _ElapsedBadgeState extends State<_ElapsedBadge> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _scheduleTick();
  }

  @override
  void didUpdateWidget(covariant _ElapsedBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.start != widget.start ||
        oldWidget.endedAt != widget.endedAt) {
      _scheduleTick();
    }
  }

  void _scheduleTick() {
    _timer?.cancel();
    final start = widget.start;
    if (start == null || widget.endedAt != null) return;
    final ms = DateTime.now().difference(start).inMilliseconds;
    _timer = Timer(
      Duration(milliseconds: ms < 0 ? 1000 : 1000 - ms % 1000),
      () {
        setState(() {});
        _scheduleTick();
      },
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _elapsed() {
    final start = widget.start;
    if (start == null) return '00:00';
    final duration = (widget.endedAt ?? DateTime.now()).difference(start);
    if (duration.isNegative) return '00:00';
    final minutes = duration.inMinutes.toString().padLeft(2, '0');
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final label = _elapsed();
    return DecoratedBox(
      key: const ValueKey('ada_call_elapsed'),
      decoration: BoxDecoration(
        color: cs.surface.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.onSurface.withValues(alpha: 0.09)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Semantics(
          label: label,
          excludeSemantics: true,
          child: AnimatedSwitcher(
            duration: widget.transitionDuration,
            switchInCurve: Curves.easeInOutSine,
            switchOutCurve: Curves.easeInOutSine,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.96, end: 1).animate(animation),
                child: child,
              ),
            ),
            child: Text(
              label,
              key: ValueKey(label),
              style: theme.textTheme.labelLarge?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassControl extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color tint;
  final Color foreground;
  final List<Color> fill;
  final double diameter;
  final Duration duration;
  final VoidCallback onTap;
  final bool prominent;

  const _GlassControl({
    super.key,
    required this.icon,
    required this.label,
    required this.tint,
    required this.foreground,
    required this.fill,
    required this.diameter,
    required this.duration,
    required this.onTap,
    this.prominent = false,
  });

  @override
  Widget build(BuildContext context) {
    final control = Semantics(
      button: true,
      label: label,
      child: PressScale(
        enableTilt: false,
        pressedScale: 0.92,
        duration: const Duration(milliseconds: 160),
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeInOutCubic,
          width: diameter,
          height: diameter,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: fill,
            ),
            border: Border.all(
              color: (prominent ? Colors.white : tint).withValues(
                alpha: prominent ? 0.30 : 0.20,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: tint.withValues(alpha: prominent ? 0.22 : 0.10),
                blurRadius: prominent ? 14 : 10,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: const CircleBorder(),
              // Red over red is almost invisible. Keep the same circular
              // touch feedback but light up the red glass under the finger.
              splashColor: prominent
                  ? Colors.white.withValues(alpha: 0.24)
                  : tint.withValues(alpha: 0.085),
              highlightColor: prominent
                  ? Colors.white.withValues(alpha: 0.12)
                  : tint.withValues(alpha: 0.045),
              onTap: () {
                if (prominent) {
                  Haptics.medium();
                } else {
                  Haptics.light();
                }
                onTap();
              },
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            center: const Alignment(-0.45, -0.75),
                            radius: 0.9,
                            colors: [
                              Colors.white.withValues(
                                alpha: prominent ? 0.20 : 0.10,
                              ),
                              Colors.white.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  _crossfade(
                    duration: duration,
                    child: Icon(
                      icon,
                      key: ValueKey(icon),
                      color: foreground,
                      size: prominent ? 31 : 25,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return SmoothTooltip(
      message: label,
      excludeFromSemantics: true,
      child: control,
    );
  }
}
