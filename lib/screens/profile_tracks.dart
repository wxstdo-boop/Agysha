part of 'profile_screen.dart';

/// Одна строка трека в подборке профиля: кнопка проигрывания (значок плавно
/// перетекает play ↔ pause), название, карандаш и корзина.
///
/// [growFromZero] — только у только что добавленного трека: первый кадр
/// строка строится нулевой высоты и «вырастает», поэтому соседи подаются
/// вниз непрерывно, а не прыжком при вставке готовой строки.
class _TrackRow extends StatefulWidget {
  final MusicTrack track;
  final bool playing;
  final bool growFromZero;

  final VoidCallback onToggle;
  final VoidCallback onRename;
  final VoidCallback onRemove;

  const _TrackRow({
    required this.track,
    required this.playing,
    required this.growFromZero,
    required this.onToggle,
    required this.onRename,
    required this.onRemove,
  });

  @override
  State<_TrackRow> createState() => _TrackRowState();
}

class _TrackRowState extends State<_TrackRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _grow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  @override
  void initState() {
    super.initState();
    if (widget.growFromZero) {
      _grow.forward();
    } else {
      _grow.value = 1;
    }
  }

  @override
  void dispose() {
    _grow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final labelStyle = theme.textTheme.bodyMedium;
    final reduce = MotionPrefs.shouldReduceMotion;
    final title = widget.track.title.isEmpty
        ? Translations.t('profileMusicTrack', context, 'Трек')
        : widget.track.title;
    final playing = widget.playing;
    return AnimatedBuilder(
      animation: _grow,
      builder: (context, child) {
        final v = Curves.easeOutCubic.transform(_grow.value);
        return ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: v.clamp(0.0, 1.0),
            child: child,
          ),
        );
      },
      // Чернильные всплески гасим в стиле самих кнопок: обёртка `Theme`
      // на каждую строку стоила лишнего слоя инхерита в сотнях строк.
      child: Row(
        children: [
          PressScale(
            pressedScale: 0.88,
            child: IconButton(
              onPressed: widget.onToggle,
              tooltip: playing
                  ? Translations.t('musicPause', context, 'Пауза')
                  : Translations.t('musicPlay', context, 'Играть'),
              style: IconButton.styleFrom(
                shape: const CircleBorder(),
                backgroundColor: Colors.transparent,
                foregroundColor: cs.primary,
                splashFactory: NoSplash.splashFactory,
                highlightColor: Colors.transparent,
                hoverColor: Colors.transparent,
              ),
              // Морфинг одной иконки вместо кросс-фейда двух. У
              // AnimatedSwitcher уходящий и приходящий значки какое-то
              // время лежат в одном Stack — при частых тапах на экране
              // оказывались две кнопки play/pause одновременно. У
              // AnimatedIcon кадр всегда ровно один.
              icon: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: playing ? 1.0 : 0.0),
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 560),
                curve: Curves.easeInOutCubic,
                builder: (context, value, _) {
                  // Середина морфа чуть ужимает значок и проводит дугу:
                  // смена читается движением, а не подменой картинки.
                  final bump = reduce ? 0.0 : math.sin(math.pi * value);
                  return Transform.rotate(
                    angle: bump * 0.07,
                    child: Transform.scale(
                      scale: 1.0 - 0.05 * bump,
                      child: SizedBox(
                        width: 26,
                        height: 26,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            CustomPaint(
                              size: const Size.square(26),
                              painter: _PlayEasePainter(
                                t: value,
                                color: cs.primary,
                              ),
                            ),
                            AnimatedIcon(
                              icon: AnimatedIcons.play_pause,
                              progress: AlwaysStoppedAnimation<double>(value),
                              color: cs.primary,
                              size: 22,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(width: Spacing.xs),
          Expanded(
            child: AnimatedSwitcher(
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 420),
              switchInCurve: Curves.easeInOutSine,
              switchOutCurve: Curves.easeInOutSine,
              transitionBuilder: (child, animation) => AnimatedBuilder(
                animation: animation,
                child: child,
                builder: (context, child) {
                  final leaving = animation.status == AnimationStatus.reverse;
                  final visibleFraction = leaving
                      ? 1.0
                      : Curves.easeOutCubic.transform(animation.value);
                  return Opacity(
                    opacity: leaving
                        ? animation.value
                        : math.sqrt(animation.value),
                    child: ClipRect(
                      clipper: _TrackTitleRevealClipper(
                        visibleFraction,
                        Directionality.of(context),
                      ),
                      child: child,
                    ),
                  );
                },
              ),
              // Keep both titles on the same baseline and anchored to the
              // leading edge. No slide or width change on a long rename.
              layoutBuilder: (current, previous) => Stack(
                alignment: AlignmentDirectional.centerStart,
                children: [
                  for (final fading in previous)
                    ExcludeSemantics(child: fading),
                  ?current,
                ],
              ),
              child: TiltLabel(
                key: ValueKey(title),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle,
                  // Emoji and fallback glyphs may otherwise change line metrics
                  // between titles, even when both use the same style.
                  strutStyle: labelStyle == null
                      ? null
                      : StrutStyle.fromTextStyle(
                          labelStyle,
                          forceStrutHeight: true,
                        ),
                ),
              ),
            ),
          ),
          _TrackAction(
            onTap: widget.onRename,
            tooltip: Translations.t(
              'profileMusicRename',
              context,
              'Переименовать трек',
            ),
            icon: const Icon(Icons.edit_outlined),
          ),
          _TrackAction(
            onTap: widget.onRemove,
            tooltip: Translations.t(
              'profileMusicRemove',
              context,
              'Удалить трек',
            ),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
    );
  }
}

/// Queue mode is shared by the whole playlist, not assigned per track.
class _MusicQueueModeButton extends StatelessWidget {
  const _MusicQueueModeButton({
    super.key,
    required this.mode,
    required this.onCycleMode,
  });

  final QueueMode mode;
  final VoidCallback onCycleMode;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final reduce = MotionPrefs.shouldReduceMotion;
    return _TrackAction(
      onTap: onCycleMode,
      tooltip: switch (mode) {
        QueueMode.repeat => Translations.t(
          'musicModeRepeat',
          context,
          'Повторять этот трек',
        ),
        QueueMode.order => Translations.t(
          'musicModeOrder',
          context,
          'Треки по порядку',
        ),
        QueueMode.shuffle => Translations.t(
          'musicModeShuffle',
          context,
          'Треки вперемешку',
        ),
      },
      icon: AnimatedSwitcher(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 280),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: RotationTransition(
            turns: Tween<double>(begin: -0.25, end: 0).animate(anim),
            child: child,
          ),
        ),
        child: Icon(
          switch (mode) {
            QueueMode.repeat => Icons.repeat_one_rounded,
            QueueMode.order => Icons.repeat_rounded,
            QueueMode.shuffle => Icons.shuffle_rounded,
          },
          key: ValueKey(mode),
          size: 21,
          color: mode == QueueMode.repeat ? cs.onSurfaceVariant : cs.primary,
        ),
      ),
    );
  }
}

/// Keep each icon visually compact without making adjacent taps ambiguous.
class _TrackAction extends StatelessWidget {
  const _TrackAction({
    required this.onTap,
    required this.tooltip,
    required this.icon,
  });

  final VoidCallback onTap;
  final String tooltip;
  final Widget icon;

  @override
  Widget build(BuildContext context) => PressScale(
    pressedScale: 0.86,
    child: SizedBox(
      width: 36,
      height: 48,
      child: IconButton(
        onPressed: onTap,
        tooltip: tooltip,
        iconSize: 21,
        style: IconButton.styleFrom(
          shape: const CircleBorder(),
          padding: EdgeInsets.zero,
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
        ),
        icon: icon,
      ),
    ),
  );
}

/// Reveal the new name in reading order without translating or scaling glyphs.
class _TrackTitleRevealClipper extends CustomClipper<Rect> {
  const _TrackTitleRevealClipper(this.fraction, this.direction);

  final double fraction;
  final TextDirection direction;

  @override
  Rect getClip(Size size) {
    final width = size.width * fraction;
    final left = direction == TextDirection.ltr ? 0.0 : size.width - width;
    return Rect.fromLTWH(left, 0, width, size.height);
  }

  @override
  bool shouldReclip(_TrackTitleRevealClipper oldClipper) =>
      oldClipper.fraction != fraction || oldClipper.direction != direction;
}

/// Дуга вокруг значка play/pause: жива только в середине перехода.
class _PlayEasePainter extends CustomPainter {
  final double t;
  final Color color;

  const _PlayEasePainter({required this.t, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final life = math.sin(math.pi * t);
    if (life < 0.02) return;
    final c = Offset(size.width / 2, size.height / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.4
      ..color = color.withValues(alpha: 0.55 * life);
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: size.shortestSide * 0.46),
      -math.pi / 2,
      math.pi * 2 * t,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _PlayEasePainter old) =>
      old.t != t || old.color != color;
}

