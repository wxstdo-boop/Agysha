import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;

import '../l10n/translations.dart';
import '../services/haptics.dart';
import '../utils/design_tokens.dart';
import '../utils/motion_prefs.dart';
import 'ada_avatars.dart';
import 'press_scale.dart';

enum AdaCallStatus { connecting, listening, thinking, speaking, muted, error }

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
  final DateTime? startedAt;

  const AdaCallUiState({
    this.active = false,
    this.status = AdaCallStatus.connecting,
    this.partial = '',
    this.lastUser = '',
    this.lastAnswer = '',
    this.error = '',
    this.muted = false,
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
    return Semantics(
      button: true,
      label: Translations.t('adaCall', context, 'Позвонить Аде'),
      child: PressScale(
        enableTilt: false,
        pressedScale: 0.90,
        duration: const Duration(milliseconds: 160),
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: enabled
                ? () {
                    Haptics.light();
                    onTap();
                  }
                : null,
            splashColor: cs.primary.withValues(alpha: 0.22),
            highlightColor: cs.primary.withValues(alpha: 0.12),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [cs.surfaceContainerHigh, cs.surfaceContainerHighest],
                ),
                border: Border.all(
                  color: cs.primary.withValues(alpha: active ? 0.85 : 0.40),
                  width: 1.3,
                ),
                boxShadow: [
                  BoxShadow(
                    color: cs.primary.withValues(alpha: dark ? 0.16 : 0.12),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Opacity(
                    opacity: enabled ? 1.0 : 0.45,
                    child: CustomPaint(
                      size: const Size(27, 27),
                      painter: _AdaCallGlyphPainter(
                        color: cs.primary,
                        accent: Color.lerp(cs.primary, cs.tertiary, 0.55)!,
                      ),
                    ),
                  ),
                  if (active)
                    Positioned(
                      top: 9,
                      right: 9,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: BrandColors.red,
                          boxShadow: [
                            BoxShadow(
                              color: BrandColors.red.withValues(alpha: 0.55),
                              blurRadius: 5,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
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
class AdaCallOverlay extends StatefulWidget {
  final ValueListenable<AdaCallUiState> state;
  final ValueListenable<double> level;
  final VoidCallback onMute;
  final VoidCallback onEnd;
  final VoidCallback onRetry;
  final VoidCallback onSwitchToText;

  const AdaCallOverlay({
    super.key,
    required this.state,
    required this.level,
    required this.onMute,
    required this.onEnd,
    required this.onRetry,
    required this.onSwitchToText,
  });

  @override
  State<AdaCallOverlay> createState() => _AdaCallOverlayState();
}

class _AdaCallOverlayState extends State<AdaCallOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: MotionPrefs.capped(this),
    duration: const Duration(milliseconds: 1800),
  );
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onState);
    _syncPulse();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant AdaCallOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      oldWidget.state.removeListener(_onState);
      widget.state.addListener(_onState);
    }
    _syncPulse();
  }

  @override
  void dispose() {
    widget.state.removeListener(_onState);
    _tick?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  void _onState() {
    if (!mounted) return;
    _syncPulse();
    setState(() {});
  }

  void _syncPulse() {
    final s = widget.state.value;
    final alive =
        s.active &&
        (s.status == AdaCallStatus.listening ||
            s.status == AdaCallStatus.speaking);
    if (MotionPrefs.shouldReduceMotion) {
      _pulse.stop();
      _pulse.value = 0.5;
      return;
    }
    if (alive) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse.stop();
      _pulse.value = 0.0;
    }
  }

  String _statusLabel(BuildContext context, AdaCallUiState s) {
    switch (s.status) {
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
      case AdaCallStatus.error:
        return Translations.t('adaCallErrorTitle', context, 'Не получилось');
    }
  }

  String _duration(DateTime? start) {
    if (start == null) return '00:00';
    final d = DateTime.now().difference(start);
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final s = widget.state.value;
    if (!s.active) return const SizedBox.shrink();

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: Container(
        decoration: BoxDecoration(
          color: cs.surface,
          gradient: RadialGradient(
            center: const Alignment(0, -0.65),
            radius: 1.25,
            colors: [
              Color.lerp(cs.surface, cs.primary, dark ? 0.16 : 0.08)!,
              cs.surface,
            ],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 20),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: math.max(0, constraints.maxHeight - 36),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _topBar(context, s),
                      const SizedBox(height: 16),
                      _avatarStage(context, s),
                      const SizedBox(height: 8),
                      _status(context, s),
                      const SizedBox(height: 14),
                      _transcript(context, s),
                      if (s.lastAnswer.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _answer(context, s),
                      ],
                      if (s.status == AdaCallStatus.error) ...[
                        const SizedBox(height: 12),
                        _errorCard(context, s),
                      ],
                      const SizedBox(height: 22),
                      _controls(context, s),
                      const SizedBox(height: 14),
                      Text(
                        Translations.t(
                          'adaCallHint',
                          context,
                          'Говори — я сразу отвечу.',
                        ),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _topBar(BuildContext context, AdaCallUiState s) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: s.status == AdaCallStatus.error
                ? BrandColors.red
                : cs.primary,
            boxShadow: [
              BoxShadow(
                color:
                    (s.status == AdaCallStatus.error
                            ? BrandColors.red
                            : cs.primary)
                        .withValues(alpha: 0.55),
                blurRadius: 8,
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          Translations.t('adaCallTitle', context, 'Звонок с Адой'),
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            letterSpacing: 1.1,
            fontWeight: FontWeight.w700,
            color: cs.onSurfaceVariant,
          ),
        ),
        const Spacer(),
        Text(
          _duration(s.startedAt),
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
            color: cs.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _avatarStage(BuildContext context, AdaCallUiState s) {
    final cs = Theme.of(context).colorScheme;
    final alive =
        s.status == AdaCallStatus.listening ||
        s.status == AdaCallStatus.speaking;
    return Center(
      child: SizedBox(
        width: 216,
        height: 216,
        child: AnimatedBuilder(
          animation: Listenable.merge([_pulse, widget.level]),
          builder: (context, child) {
            return CustomPaint(
              painter: _VoiceHaloPainter(
                level: widget.level.value,
                t: _pulse.value,
                color: cs.primary,
                active: alive,
                muted: s.muted,
              ),
              child: Center(child: child),
            );
          },
          child: AdaAvatar(size: 128),
        ),
      ),
    );
  }

  Widget _status(BuildContext context, AdaCallUiState s) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: Text(
        _statusLabel(context, s),
        key: ValueKey('ada_call_status_${s.status.name}'),
        textAlign: TextAlign.center,
        style: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: s.status == AdaCallStatus.error
              ? BrandColors.red
              : cs.onSurface,
        ),
      ),
    );
  }

  Widget _transcript(BuildContext context, AdaCallUiState s) {
    final cs = Theme.of(context).colorScheme;
    final live = s.partial.isNotEmpty;
    final text = live
        ? s.partial
        : (s.lastUser.isNotEmpty
              ? s.lastUser
              : Translations.t('adaCallSay', context, 'Скажи что-нибудь…'));
    final placeholder = !live && s.lastUser.isEmpty;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 58, maxHeight: 100),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh.withValues(alpha: 0.84),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: (live ? cs.primary : cs.outlineVariant).withValues(
            alpha: live ? 0.55 : 0.45,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            Translations.t('adaCallYou', context, 'Ты'),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              letterSpacing: 1.1,
              fontWeight: FontWeight.w700,
              color: cs.primary,
            ),
          ),
          const SizedBox(height: 3),
          Flexible(
            child: SingleChildScrollView(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: placeholder ? cs.onSurfaceVariant : cs.onSurface,
                  height: 1.25,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _answer(BuildContext context, AdaCallUiState s) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxHeight: 150),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          cs.primary.withValues(alpha: 0.10),
          cs.surfaceContainerHigh,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cs.primary.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, size: 15, color: cs.primary),
              const SizedBox(width: 6),
              Text(
                Translations.t('adaCallAda', context, 'Ада'),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.w700,
                  color: cs.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Flexible(
            child: SingleChildScrollView(
              child: Text(
                s.lastAnswer,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(height: 1.32),
              ),
            ),
          ),
        ],
      ),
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
          TextButton(
            onPressed: widget.onRetry,
            child: Text(Translations.t('adaCallRetry', context, 'Повторить')),
          ),
        ],
      ),
    );
  }

  Widget _controls(BuildContext context, AdaCallUiState s) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _RoundControl(
          icon: s.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
          label: s.muted
              ? Translations.t('adaCallUnmute', context, 'Включить микрофон')
              : Translations.t('adaCallMute', context, 'Выключить микрофон'),
          active: s.muted,
          onTap: widget.onMute,
        ),
        const SizedBox(width: 26),
        _EndCallButton(onTap: widget.onEnd),
        const SizedBox(width: 26),
        _RoundControl(
          icon: Icons.keyboard_alt_outlined,
          label: Translations.t(
            'adaCallSwitchToText',
            context,
            'Написать текстом',
          ),
          onTap: widget.onSwitchToText,
        ),
      ],
    );
  }
}

class _RoundControl extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _RoundControl({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: label,
      child: PressScale(
        enableTilt: false,
        pressedScale: 0.92,
        duration: const Duration(milliseconds: 160),
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () {
              Haptics.light();
              onTap();
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active
                    ? BrandColors.red.withValues(alpha: 0.16)
                    : cs.surfaceContainerHigh,
                border: Border.all(
                  color: active
                      ? BrandColors.red.withValues(alpha: 0.55)
                      : cs.outlineVariant.withValues(alpha: 0.60),
                ),
              ),
              child: Icon(
                icon,
                color: active ? BrandColors.red : cs.onSurface,
                size: 25,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EndCallButton extends StatelessWidget {
  final VoidCallback onTap;

  const _EndCallButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: Translations.t('adaCallEnd', context, 'Завершить звонок'),
      child: PressScale(
        enableTilt: false,
        pressedScale: 0.92,
        duration: const Duration(milliseconds: 160),
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () {
              Haptics.medium();
              onTap();
            },
            child: Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [BrandColors.freshRed, BrandColors.blood],
                ),
                boxShadow: [
                  BoxShadow(
                    color: BrandColors.red.withValues(alpha: 0.38),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: const Icon(
                Icons.call_end_rounded,
                color: Colors.white,
                size: 32,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Кольца голоса: три расходящиеся волны, радиус которых дышит от уровня
/// микрофона. Без MaskFilter и без saveLayer — только обводки.
class _VoiceHaloPainter extends CustomPainter {
  final double level;
  final double t;
  final Color color;
  final bool active;
  final bool muted;

  const _VoiceHaloPainter({
    required this.level,
    required this.t,
    required this.color,
    required this.active,
    required this.muted,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final base = size.shortestSide * 0.30;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final tint = muted ? Colors.white : color;
    for (var i = 0; i < 3; i++) {
      final phase = (t + i / 3) % 1.0;
      final radius = base + phase * size.shortestSide * 0.17 + level * 10;
      paint
        ..color = tint.withValues(alpha: (1 - phase) * (active ? 0.30 : 0.10))
        ..strokeWidth = 2.4 - i * 0.4;
      canvas.drawCircle(center, radius, paint);
    }
    paint
      ..color = tint.withValues(alpha: active ? 0.22 : 0.10)
      ..strokeWidth = 1.2;
    canvas.drawCircle(center, base * 0.92, paint);
  }

  @override
  bool shouldRepaint(covariant _VoiceHaloPainter old) =>
      old.level != level ||
      old.t != t ||
      old.color != color ||
      old.active != active ||
      old.muted != muted;
}

/// Собственный глиф звонка: трубка-«гантель» под наклоном и три волны.
/// Не зависит от системных иконок, поэтому одинаково читается на всех
/// прошивках и в обеих темах.
class _AdaCallGlyphPainter extends CustomPainter {
  final Color color;
  final Color accent;

  const _AdaCallGlyphPainter({required this.color, required this.accent});

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 27.0;
    canvas.save();
    canvas.scale(scale);

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    // Трубка: наклонная скруглённая перекладина с двумя «наушниками».
    canvas.save();
    canvas.translate(12.0, 14.5);
    canvas.rotate(-0.72);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: 13.5, height: 5.2),
        const Radius.circular(2.6),
      ),
      stroke,
    );
    canvas.drawCircle(const Offset(-6.8, 0), 2.1, fill);
    canvas.drawCircle(const Offset(6.8, 0), 2.1, fill);
    canvas.restore();

    // Волны: три дуги справа-сверху, как звук из трубки.
    final wave = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final r = 3.2 + i * 2.7;
      canvas.drawArc(
        Rect.fromCircle(center: const Offset(18.0, 7.0), radius: r),
        -math.pi / 2,
        math.pi / 2,
        false,
        wave,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AdaCallGlyphPainter old) =>
      old.color != color || old.accent != accent;
}
