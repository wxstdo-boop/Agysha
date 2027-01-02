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

class _TrackRowState extends State<_TrackRow> with TickerProviderStateMixin {
  late final AnimationController _grow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  late final _play = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 465),
    value: widget.playing ? 1 : 0,
  );

  @override
  void didUpdateWidget(_TrackRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing == oldWidget.playing) return;
    final target = widget.playing ? 1.0 : 0.0;
    if (MotionPrefs.shouldReduceMotion ||
        MediaQuery.maybeDisableAnimationsOf(context) == true) {
      _play.value = target;
    } else {
      _play.animateTo(target, curve: Curves.easeInOutSine);
    }
  }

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
    _play.dispose();
    _grow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final labelStyle = theme.textTheme.bodyMedium?.copyWith(
      fontSize: (theme.textTheme.bodyMedium?.fontSize ?? 14) + 1.5,
      fontWeight: FontWeight.w600,
    );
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
            pressedScale: .86,
            keyStretch: true,
            surfaceStretch: .22,
            trackOverlappingPointers: true,
            maxTiltAngle: .21,
            minTapProgress: .57,
            curve: Curves.easeInOutSine,
            releaseCurve: Curves.easeInOutSine,
            duration: const Duration(milliseconds: 460),
            softTilt: true,
            releaseDuration: const Duration(milliseconds: 780),
            scrollAxis: Axis.vertical,
            keySurface: Center(
              child: SizedBox.square(
                dimension: 34,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(13),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        cs.primary.withValues(alpha: .155),
                        cs.surface.withValues(alpha: .29),
                        cs.tertiary.withValues(alpha: .125),
                      ],
                    ),
                    border: Border.all(
                      color: cs.primary.withValues(alpha: .16),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: cs.primary.withValues(alpha: .075),
                        blurRadius: 5,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            child: IconButton(
              onPressed: widget.onToggle,
              style: IconButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                fixedSize: const Size.square(52),
                backgroundColor: Colors.transparent,
                foregroundColor: cs.primary,
                splashFactory: NoSplash.splashFactory,
                highlightColor: Colors.transparent,
                hoverColor: Colors.transparent,
              ),
              icon: Semantics(
                label: playing
                    ? Translations.t('musicPause', context, 'Пауза')
                    : Translations.t('musicPlay', context, 'Играть'),
                child: CustomPaint(
                  size: const Size.square(27),
                  painter: _TransportMark(
                    _play,
                    cs.primary.withValues(alpha: .91),
                  ),
                ),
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

        iconSize: 21,
        style: IconButton.styleFrom(
          shape: const CircleBorder(),
          padding: EdgeInsets.zero,
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
        ),
        icon: Semantics(label: tooltip, child: icon),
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

/// Two bevelled blades join into a solid play triangle.
class _TransportMark extends CustomPainter {
  _TransportMark(this.progress, this.ink) : super(repaint: progress);
  final Animation<double> progress;
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    double mix(double a, double b) => a + (b - a) * t;
    final paint = Paint()..color = ink;
    canvas.save();
    canvas.scale(size.width / 28, size.height / 28);
    final shape = Path()
      ..moveTo(mix(5, 6), 5)
      ..lineTo(mix(7, 11), 4)
      ..lineTo(mix(15, 11), mix(8.5, 6))
      ..lineTo(mix(15, 11), mix(19.5, 21))
      ..lineTo(mix(7, 5), 24)
      ..lineTo(5, mix(23, 7))
      ..close()
      ..moveTo(mix(14.5, 17), mix(8.25, 7))
      ..lineTo(mix(24, 23), mix(13.5, 4))
      ..lineTo(mix(24, 23), mix(14.5, 21))
      ..lineTo(mix(14.5, 17), mix(19.75, 24))
      ..close();
    canvas.drawPath(shape, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TransportMark old) =>
      old.ink != ink || old.progress != progress;
}
