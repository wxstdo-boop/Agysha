part of 'settings_screen.dart';

/// Выбор темы объёмной каруселью (cover-flow).
///
/// Темы — карточки объёмной ленты: выбранная стоит в центре лицом к
/// человеку, соседние уходят в перспективу — уменьшаются и поворачиваются
/// вокруг вертикальной оси. Палец тянет ленту строго за собой по горизонтали,
/// пружина доводит до ближайшей карточки с учётом скорости жеста, а тема
/// применяется ОДИН раз — когда лента встала. Живой предпросмотр во время
/// движения убран: каждая смена палитры перестраивала всё приложение, из-за
/// чего лента дёргалась, а палитра успевала мигнуть промежуточным вариантом.
/// Тап по соседней карточке доводит ленту до неё, тап по центральной
/// применяет выбранное ещё раз.
extension _SettingsThemeCarousel on _SettingsScreenState {
  Widget _buildThemeCarousel(BuildContext context) {
    final appState = AgyshaApp.of(context);
    final entries = <_ThemeEntry>[
      // MUTILATED — САМАЯ ПЕРВАЯ тема, не переводится.
      const _ThemeEntry('mutilated', 'MUTILATED', specialMutilated: true),
      _ThemeEntry('light', Translations.lightOf(context)),
      _ThemeEntry('dark', Translations.darkOf(context)),
      _ThemeEntry(
        'oled',
        Translations.t('themeOled', context, 'Cyberpunk 2077'),
      ),
      _ThemeEntry('system', Translations.systemOf(context)),
      _ThemeEntry('systemLight', Translations.t('themeSystemLight', context)),
      // «Матрица» — зелёный терминал с дождём цифр. Не переводится:
      // название темы — имя собственное, как MUTILATED и Grok.
      const _ThemeEntry(MatrixPalette.key, 'Матрица'),
      _ThemeEntry('rose', Translations.roseOf(context)),
      _ThemeEntry('peach', Translations.peachOf(context)),
      const _ThemeEntry('grok', 'Grok'),
      const _ThemeEntry('darkGrok', 'Grok Dark'),
      // «Метель» — подарок 12-го дня ивента: в барабане появляется только
      // после его получения и пропадает вместе со сбросом события.
      if (NewYearEventService().prizeGranted)
        _ThemeEntry('metel', Translations.t('metel', context)),
    ];
    return _ThemeRevolver(
      key: const ValueKey('theme_revolver'),
      entries: entries,
      selectedKey: appState.themeKey,
      // Осознанный выбор (барабан встал или тап по центру). Светлая
      // Cyberpunk и тёмный персик убраны: одна тема — одна камора.
      onCommit: (e) {
        Haptics.select();
        _selectPalette(appState, e.key);
      },
    );
  }
}

/// Карусель тем: объёмная лента карточек с пружинным доводом.
class _ThemeRevolver extends StatefulWidget {
  const _ThemeRevolver({
    super.key,
    required this.entries,
    required this.selectedKey,
    required this.onCommit,
  });

  final List<_ThemeEntry> entries;
  final String selectedKey;
  final void Function(_ThemeEntry entry) onCommit;

  @override
  State<_ThemeRevolver> createState() => _ThemeRevolverState();
}

class _ThemeRevolverState extends State<_ThemeRevolver>
    with SingleTickerProviderStateMixin {
  /// Сколько пикселей тянуть, чтобы лента сдвинулась на одну карточку.
  /// 80 px — неспешный шаг: быстрое движение пальцем не проскакивает
  /// пол-ленты, а каждая карточка успевает плавно пройти через центр.
  static const double _dragStep = 80;

  /// Предел скорости, которую палец может передать пружине. Резкий флик
  /// всё равно доводит барабан до соседней каморы, но не швыряет его
  /// через несколько карточек.
  static const double _maxSpringVelocity = 0.28;

  /// Сколько пикселей палец прошёл за текущий жест: нужно для мягкого
  /// сопротивления, чтобы лента не разгонялась через несколько карточек.
  double _dragPx = 0;
  double _holdDirection = 0;

  void _startHold(double x, double width, double cardWidth) {
    final offset = x - width / 2;
    if (offset.abs() < cardWidth * .5 || _n < 2) return;
    _onDragStart(
      DragStartDetails(
        localPosition: Offset(x, 0),
        globalPosition: Offset.zero,
      ),
    );
    _holdDirection = offset.sign;
    _followFrame = WidgetsBinding.instance.scheduleFrameCallback(_follow);
  }

  void _endHold() {
    if (_holdDirection == 0) return;
    _holdDirection = 0;
    _stopFollowing();
    _dragging = false;
    _settleTo(_pos.roundToDouble());
  }

  double _fingerGoal = 0;
  int? _followFrame;
  Duration? _lastFrame;
  void _stopFollowing() {
    final frame = _followFrame;
    if (frame != null) WidgetsBinding.instance.cancelFrameCallbackWithId(frame);
    _followFrame = null;
    _lastFrame = null;
  }

  // Consume the latest pointer position once per frame. A coalesced
  // 300 px event and thirty 10 px events have exactly the same speed cap.
  void _follow(Duration time) {
    _followFrame = null;
    if (!mounted || !_dragging) return;
    final seconds = _lastFrame == null
        ? .016
        : ((time - _lastFrame!).inMicroseconds / 1e6).clamp(.001, .032);
    _lastFrame = time;
    if (_holdDirection != 0) {
      _velocity +=
          (_holdDirection * .84 - _velocity) * (1 - math.exp(-seconds * 4.5));
      _fingerGoal += _velocity * seconds;
    }
    final delta = _fingerGoal - _pos;
    // Approach the target without snapping from full speed to a stop.
    final step = seconds * (_holdDirection == 0 ? 5.8 : 1.9);
    final falloff = math.exp(-2 * delta.abs() / step);
    final next = delta.abs() < .002
        ? _fingerGoal
        : _pos + delta.sign * step * (1 - falloff) / (1 + falloff);
    setState(() {
      _pos = next;
      _syncHub();
    });
    _tickHaptics();
    if (_pos != _fingerGoal || _holdDirection != 0) {
      _followFrame = WidgetsBinding.instance.scheduleFrameCallback(_follow);
    }
  }

  /// Довод барабана — не таймлайн с кривой, а настоящая пружина на
  /// unbounded-контроллере: AnimationController.unbounded умеет
  /// `animateWith`, и его value — это готовая позиция в каморах.
  ///
  /// Почему так: кривая с фиксированной длительностью сама решала, когда
  /// остановиться, поэтому барабан не подхватывал скорость пальца. Отсюда
  /// и «тормозной» довод: отпустил на лету — колесо будто натыкалось на
  /// невидимую стену и ползло к цели. Пружина проезжает цель по инерции,
  /// чуть отдаёт назад и мягко замирает — это читается как живое колесо.
  late final AnimationController _spin = AnimationController.unbounded(
    vsync: this,
  );

  /// Скорость барабана в каморах в секунду (сглаженная по последним
  /// движениям пальца). Передаётся в пружину в момент отпускания, чтобы
  /// довод шёл в ту же сторону и с той же силой, что и рука.
  double _velocity = 0;
  Duration _lastMoveStamp = Duration.zero;

  /// Позиция ленты в карточках; целое значение — карточка ровно в центре,
  /// дробное — лента между карточками.
  double _pos = 0;
  bool _dragging = false;
  int _spinToken = 0;

  /// Цель текущего довода (в каморах) и нужно ли по его окончании ставить
  /// тему. Нужны, чтобы закрыть довод, как только колесо визуально встало.
  double? _spinTarget;
  bool _commitOnSettle = false;

  /// Положение, с которого началось текущее перетаскивание. Нужно, чтобы
  /// дребезг в конце жеста не разворачивал довод назад.
  double _dragStartPos = 0;

  /// Последняя камора, по которой уже щёлкнула вибрация. Нужна только для
  /// отклика во время кручения — тему она не трогает.
  int _hapticIndex = 0;

  /// Последняя точка пальца в локальных координатах ленты. Горизонтальный
  /// драг разбирает арена жестов (см. build): вертикальный уходит списку,
  /// поэтому придержка прокрутки через ScrollPosition больше не нужна и
  /// лента не спорит со страницей.
  Offset _lastLocal = Offset.zero;

  int get _n => widget.entries.length;

  int _norm(int i) => i % _n < 0 ? i % _n + _n : i % _n;

  int get _index => _norm(_pos.round());

  /// Камора, чей значок и подпись сейчас показаны в центре. Идёт за
  /// барабаном ЖИВЬЁМ: во время кручения название сменяется вслед за
  /// каморой под указателем, а тема применяется один раз, когда барабан
  /// встал.
  int _hubIndex = 0;

  /// Подтягивает центр к каморе под указателем. Вызывается на каждом шаге
  /// вращения — иначе название «застывало» до остановки.
  void _syncHub() {
    final next = _norm(_pos.round());
    if (next == _hubIndex) return;
    _hubIndex = next;
  }

  @override
  void initState() {
    super.initState();
    _pos = _indexOfKey(widget.selectedKey).toDouble();
    _hapticIndex = _norm(_pos.round());
    _hubIndex = _hapticIndex;
    _spin.value = _pos;
    _spin.addListener(_onSpinTick);
  }

  @override
  void didUpdateWidget(covariant _ThemeRevolver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedKey == widget.selectedKey) return;
    // Тему поменяли не мы (например, вернулись с другого экрана): доводим
    // барабан до неё, но не мешаем собственной прокрутке.
    if (_dragging || _spin.isAnimating) return;
    final target = _indexOfKey(widget.selectedKey);
    if (target == _index) return;
    // Плавно доводим до установленной темы, а не телепортируем барабан:
    // мгновенный перенос заставлял значки «перебрать» всю дорогу одним
    // кадром, и это читалось как поломка, а не как переключение.
    _glideTo(target);
  }

  /// Одна пружина на все доводы: и пуск рукой, и программный доезд.
  ///
  /// [velocity] — камор в секунду; знак задаёт направление. Пружина
  /// критически задемпфирована (z = 1) и нарочно мягкая: колесо не
  /// перелетает цель и не болтается, а плавно тормозит за ~1.5 с. Начальная
  /// скорость пальца ограничена — даже резкий флик не швыряет ленту.
  void _springTo(double target, {double velocity = 0, bool commit = true}) {
    final token = ++_spinToken;
    _spin.stop();
    // Мёртвая зона: цель уже под указателем — не гоняем пружину впустую.
    if ((target - _pos).abs() < 0.002 && velocity.abs() < 0.05) {
      _spinTarget = null;
      _commitOnSettle = false;
      setState(() {
        _pos = target;
        _hubIndex = _norm(target.round());
      });
      if (commit) _onSpringSettled();
      return;
    }
    final startVelocity = ((target - _pos) * velocity > 0 ? velocity : 0.0)
        .clamp(-_maxSpringVelocity, _maxSpringVelocity);
    _spin
        .animateWith(
          SpringSimulation(
            // Критическое демпфирование при stiffness 32 (2*sqrt(32)≈11.31):
            // без перелёта и без «пружинного» отскока, но медленнее: карточка
            // доезжает примерно за 1.5 с.
            const SpringDescription(mass: 1, stiffness: 32, damping: 11.32),
            _pos,
            target,
            startVelocity,
          ),
        )
        .whenComplete(() {
          if (!mounted || token != _spinToken) return;
          _spinTarget = null;
          _commitOnSettle = false;
          setState(() {
            _pos = target;
            _hubIndex = _norm(target.round());
          });
          if (commit) _onSpringSettled();
        });
    _spinTarget = target;
    _commitOnSettle = commit;
  }

  /// Ставит тему, когда барабан действительно встал.
  void _onSpringSettled() {
    widget.onCommit(widget.entries[_index]);
  }

  /// Останавливает довод, когда колесо уже стоит на каморе.
  ///
  /// Пружина асимптотически ползёт к цели: последние сотые каморы — это
  /// десятые доли пикселя, глаз их не видит, а контроллер всё ещё считает
  /// анимацию живой и держит тему невыставленной. Поэтому как только
  /// колесо визуально встало, довод закрывается руками.
  void _finishSpring() {
    final target = _spinTarget;
    if (target == null) return;
    final commit = _commitOnSettle;
    _spinTarget = null;
    _commitOnSettle = false;
    _spinToken++;
    _spin.stop();
    setState(() {
      _pos = target;
      _hubIndex = _norm(target.round());
    });
    if (commit) _onSpringSettled();
  }

  /// Довод без осознанного выбора: ведём позицию, тему не трогаем.
  void _glideTo(int target) {
    // Идём по короткой дуге: от каморы 9 к каморе 0 барабан проворачивается
    // на одну позицию, а не на девять назад через весь круг.
    _springTo(
      _index.toDouble() + _shortestDelta(_index, target),
      commit: false,
    );
  }

  int _indexOfKey(String key) {
    final i = widget.entries.indexWhere((e) => e.key == key);
    return i < 0 ? 0 : i;
  }

  void _onSpinTick() {
    final target = _spinTarget;
    if (!_dragging && target != null && (_spin.value - target).abs() < 0.005) {
      _finishSpring();
      return;
    }
    setState(() {
      _pos = _spin.value;
      _syncHub();
    });
    // Щелчки вибрации и на доводе: колесо «щёлкает» камору за каморой,
    // пока доезжает, а не только под пальцем.
    if (!_dragging) _tickHaptics();
  }

  /// Щелчок вибрации на каждой пройденной каморе — так колесо «щёлкает».
  /// Тему не меняем: палитра переключается один раз, на остановке.
  void _tickHaptics() {
    final i = _index;
    if (i == _hapticIndex) return;
    _hapticIndex = i;
    Haptics.select();
  }

  int _shortestDelta(int from, int to) {
    var d = (to - from) % _n;
    if (d > _n / 2) d -= _n;
    if (d < -_n / 2) d += _n;
    return d;
  }

  void _settleTo(double goal) {
    // Начальная скорость пружины — скорость руки: колесо доезжает в ту же
    // сторону, куда его толкнули, а не «натыкается» на цель.
    _springTo(goal.roundToDouble(), velocity: _velocity);
  }

  void _onDragStart(DragStartDetails details) {
    // Палец взял ленту — недоигранный довод больше не наш.
    _spinTarget = null;
    _commitOnSettle = false;
    _spin.stop();
    _lastLocal = details.localPosition;
    _dragging = true;
    _stopFollowing();
    _fingerGoal = _dragStartPos = _pos;
    _holdDirection = 0;
    _dragPx = 0;
    _velocity = 0;
    _lastMoveStamp = details.sourceTimeStamp ?? Duration.zero;
    _hapticIndex = _index;
    _spinToken++;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final local = details.localPosition;
    final dx = local.dx - _lastLocal.dx;
    _lastLocal = local;
    _dragPx += dx;
    // Скорость руки в карточках в секунду: из неё пружина берёт разгон на
    // доводе. Сглаживаем, иначе один дребезжащий кадр задаёт всему доводу
    // чужое направление. Сохраняем большую часть прошлого замера.
    final stamp = details.sourceTimeStamp ?? Duration.zero;
    final dt = (stamp - _lastMoveStamp).inMicroseconds / 1e6;
    _lastMoveStamp = stamp;
    if (dt > 0.004 && dt < 0.25) {
      final inst = -(dx / _dragStep) / dt;
      _velocity = (_velocity * 0.62 + inst.clamp(-3.0, 3.0) * 0.38).clamp(
        -2.2,
        2.2,
      );
    }
    if (dx == 0) return;
    final raw = -_dragPx / _dragStep;
    // A held drag may cross several cards. A single coalesced fling
    // remains within one step of what was actually displayed.
    _fingerGoal = (_dragStartPos + raw).clamp(_pos - 1, _pos + 1);
    _followFrame ??= WidgetsBinding.instance.scheduleFrameCallback(_follow);
  }

  void _onDragEnd(DragEndDetails details) {
    _stopFollowing();
    _dragging = false;
    _settleFromDrag();
  }

  void _onDragCancel() {
    _stopFollowing();
    _dragging = false;
    _settleTo(_pos.roundToDouble());
  }

  // Вертикальный жест по колесу листает настройки сам, силами страницы:
  // колесо не участвует в арене жестов и на вертикальном движении просто
  // не крутится (см. [_onPointerMove]). Так прокрутка сохраняет инерцию —
  // ручной `jumpTo` её обрывал, и листание «тормозило» рывком.

  /// Довод после жеста — ВСЕГДА по итоговому смещению, а не по последнему
  /// дельта-событию. Раньше направление бралось из последнего delta: если
  /// палец в самом конце дёргался на пиксель назад, барабан «доводился» в
  /// противоположную сторону и уезжал на камору назад — это и был баг
  /// «останавливается и начинает крутиться в другую сторону».
  void _settleFromDrag() {
    final moved = _fingerGoal - _dragStartPos;
    if (moved.abs() > 1.35) {
      _settleTo(_fingerGoal.roundToDouble());
      return;
    }
    // Короткий, но резкий флик: палец почти не сдвинул колесо, зато толкнул
    // его — доводим на камору в сторону толчка, как в настоящем барабане.
    if (moved.abs() >= .08 &&
        moved.abs() < 0.35 &&
        _velocity.abs() > 1.1 &&
        _velocity.sign == moved.sign) {
      _settleTo(_dragStartPos.roundToDouble() + _velocity.sign);
      return;
    }
    if (moved.abs() < 0.08) {
      // Ничего осмысленного не протянули — мягко встаём на ближайшую.
      _settleTo(_dragStartPos.roundToDouble());
      return;
    }
    // Один жест — не больше одной каморы. Даже если быстро провести
    // через пол-экрана, барабан доводит лишь следующую карточку, поэтому
    // лента не «летит» через несколько тем за раз.
    _settleTo(_dragStartPos.roundToDouble() + moved.sign);
  }

  void _tapChamber(int index) {
    final delta = _shortestDelta(_index, index);
    if (delta == 0) {
      widget.onCommit(widget.entries[index]);
      return;
    }
    _settleTo(_pos.round() + delta.toDouble());
  }

  @override
  void dispose() {
    _stopFollowing();
    _spin.removeListener(_onSpinTick);
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final entry = widget.entries[_norm(_hubIndex)];

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.clamp(180.0, 320.0).toDouble();
        final cardW = (width * 0.40).clamp(84.0, 132.0).toDouble();
        final cardH = (cardW * 1.06).clamp(90.0, 140.0).toDouble();
        // Соседние карточки частично перекрываются, как в объёмной
        // карусели: это и даёт «барабан». Просвечивание убрано не зазором,
        // а плотной соседней карточкой и обычным Container без анимации
        // декораций (см. _tile).
        final stepX = cardW * .97;
        final wheelH = cardH + 24;
        // Дальние карточки рисуем первыми, центральную — последней, чтобы
        // она всегда была на переднем плане.
        final order = <({int index, double off})>[
          for (var i = 0; i < _n; i++) (index: i, off: _offsetOf(i)),
        ]..sort((a, b) => b.off.abs().compareTo(a.off.abs()));
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              SizedBox(
                width: width,
                height: wheelH,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  onLongPressStart: (d) =>
                      _startHold(d.localPosition.dx, width, cardW),
                  onLongPressEnd: (_) => _endHold(),
                  onLongPressCancel: _endHold,
                  onHorizontalDragStart: _onDragStart,
                  onHorizontalDragUpdate: _onDragUpdate,
                  onHorizontalDragEnd: _onDragEnd,
                  onHorizontalDragCancel: _onDragCancel,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      for (final item in order)
                        if (item.off.abs() < 1.75)
                          _tile(
                            cs,
                            item.index,
                            item.off,
                            width: width,
                            cardW: cardW,
                            cardH: cardH,
                            stepX: stepX,
                            wheelH: wheelH,
                          ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 24,
                // One label, phase-locked to the wheel even on reversal.
                child: Opacity(
                  // Fade out at the half-step where the hub changes identity.
                  opacity: 1 - Curves.easeInOutSine.transform(
                    ((_pos - _pos.round()).abs() * 2).clamp(0.0, 1.0),
                  ),
                  child: RepaintBoundary(
                    key: ValueKey('theme_heading_${entry.key}_${entry.label}'),
                    child: Text(
                      entry.label,
                      // В ключе — сама подпись: у Cyberpunk и персика она
                      // меняется вместе с вариантом, и без этого переключение
                      // подменялось кадром вместо плавного затухания.
                      key: ValueKey('theme_label_${entry.key}_${entry.label}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: cs.onSurface.withValues(alpha: .88),
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ),
              ),
              TiltLabel(
                stable: true,
                child: Text(
                  Translations.t('themeHint', context, 'Крути барабан'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant.withValues(alpha: 0.7),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Смещение карточки от центра в шагах, по короткой стороне ленты:
  /// 0 — ровно в центре, ±1 — соседи, кольцо ленты бесконечное.
  double _offsetOf(int index) {
    var off = (index - _pos) % _n;
    if (off > _n / 2) off -= _n;
    if (off < -_n / 2) off += _n;
    return off;
  }

  /// Одна карточка объёмной ленты. Её положение, поворот, масштаб и
  /// прозрачность считаются НЕПРЕРЫВНО от [_pos] — поэтому карточки
  /// перетекают плавно, без щелчка в момент смены индекса.
  Widget _tile(
    ColorScheme cs,
    int index,
    double off, {
    required double width,
    required double cardW,
    required double cardH,
    required double stepX,
    required double wheelH,
  }) {
    final entry = widget.entries[index];
    final a = off.abs();
    // 1 — карточка ровно в центре, 0 — ушла на соседнюю позицию.
    final sel = (1 - a).clamp(0.0, 1.0);
    final smooth = sel * sel * (3 - 2 * sel);
    // Разворот вокруг вертикальной оси: соседи повёрнуты лицом к центру,
    // а не просто уменьшены — это и даёт объём. Геометрия прежняя,
    // «барабанная»: перекрытие соседей сохраняем.
    final turn = off.clamp(-1.0, 1.0);
    final angle = turn * (.78 - .16 * turn * turn);
    final scale = 1 - 0.22 * a.clamp(0.0, 1.3) / 1.3;
    // Соседи остаются плотными; в прозрачность уходят только карточки,
    // уже уезжающие за край ленты. Именно это убирает просвечивание.
    final opacity = (1 - (a - 1.05) / 0.65).clamp(0.0, 1.0).toDouble();
    // Constant pitch through the centre. Vary depth instead of varying
    // horizontal speed to separate the two faces at their crossing.
    final left = (width - cardW) / 2 + off * stepX;
    final top = (wheelH - cardH) / 2 + 8 * (1 - smooth);
    final radius = cardW * 0.26;
    final surfaceTop = Color.lerp(
      cs.surfaceContainerHighest,
      cs.primary,
      0.20 * smooth,
    )!;
    final surfaceBottom = Color.lerp(
      cs.surfaceContainerHigh,
      cs.primary,
      0.04 * smooth,
    )!;
    final rim = Color.lerp(
      cs.outlineVariant.withValues(alpha: 0.55),
      cs.primary,
      smooth,
    )!;

    return Positioned(
      key: ValueKey<String>('theme_tile_${entry.key}'),
      left: left,
      top: top,
      width: cardW,
      height: cardH,
      child: Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0014)
          ..rotateY(angle)
          ..scaleByDouble(scale, scale, 1, 1),
        child: RepaintBoundary(
          child: Opacity(
            opacity: opacity,
            child: IgnorePointer(
              ignoring: a > 1.05,
              child: Semantics(
                button: true,
                selected: index == _index,
                label: entry.label,
                child: _LongPressChip(
                  duration: const Duration(seconds: 10),
                  onLongPress: entry.specialMutilated && index == _index
                      ? () {
                          if (!mounted) return;
                          showBeautifulSnackBar(
                            context,
                            message:
                                'Вы элегантны? 🥀 — Are you elegant? — Êtes-vous élégant·e ?',
                            icon: Icons.diamond_outlined,
                            iconColor: const Color(0xFFFFD166),
                            duration: const Duration(seconds: 3),
                          );
                        }
                      : null,
                  child: PressScale(
                    pressedScale: 0.95,
                    duration: const Duration(milliseconds: 260),
                    releaseDuration: const Duration(milliseconds: 520),
                    curve: Curves.easeInOutCubic,
                    enableTilt: true,
                    maxTiltAngle: 0.10,
                    pressTint: cs.primary,
                    pressTintStrength: 0.08,
                    pressTintRadius: BorderRadius.circular(radius),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _tapChamber(index),
                      child: Container(
                        clipBehavior: Clip.none,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(radius),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: <Color>[
                              surfaceTop.withValues(alpha: 1),
                              surfaceBottom.withValues(alpha: 1),
                            ],
                          ),
                          border: Border.all(color: rim, width: 1 + smooth),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: cs.shadow.withValues(alpha: 0.18),
                              blurRadius: 10 + 10 * smooth,
                              spreadRadius: -6,
                              offset: Offset(0, 4 + 4 * smooth),
                            ),
                            if (smooth > 0.02)
                              BoxShadow(
                                color: cs.primary.withValues(
                                  alpha: 0.30 * smooth,
                                ),
                                blurRadius: 16,
                                spreadRadius: -4,
                              ),
                          ],
                        ),
                        child: Center(
                          child: ThemeGlyph(
                            themeKey: entry.key,
                            size: cardW * 0.52,
                            selected: smooth > 0.35,
                            selection: smooth,
                          ),
                        ),
                      ),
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
