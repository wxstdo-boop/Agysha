part of 'settings_screen.dart';

/// Показать окно «Угостить кофе».
///
/// Свой маршрут вместо системного листа: у окна своя зона-маркер, своя
/// пружина перетаскивания и мягкое всплытие с затуханием.
Future<void> showSupportSheet(
  BuildContext context, {
  required String boostyUrl,
  required Future<void> Function(String url) onOpenLink,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.52),
    transitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (ctx, _, _) =>
        _SupportSheet(boostyUrl: boostyUrl, onOpenLink: onOpenLink),
    transitionBuilder: (ctx, anim, _, child) {
      // Окно выезжает снизу с мягким замедлением, фон проявляется раньше
      // окна — затемнение не «вспыхивает» уже поверх готового окна.
      final slide = CurvedAnimation(
        parent: anim,
        curve: Curves.easeOutQuart,
        reverseCurve: Curves.easeInCubic,
      );
      final fade = CurvedAnimation(
        parent: anim,
        curve: const Interval(0.0, 0.55, curve: Curves.easeOut),
        reverseCurve: const Interval(0.45, 1.0, curve: Curves.easeIn),
      );
      return FadeTransition(
        opacity: fade,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.22),
            end: Offset.zero,
          ).animate(slide),
          child: child,
        ),
      );
    },
  );
}

class _SupportSheet extends StatefulWidget {
  const _SupportSheet({required this.boostyUrl, required this.onOpenLink});

  final String boostyUrl;
  final Future<void> Function(String url) onOpenLink;

  @override
  State<_SupportSheet> createState() => _SupportSheetState();
}

class _SupportSheetState extends State<_SupportSheet>
    with TickerProviderStateMixin {
  /// Видимое смещение окна вниз, px. Через [ValueNotifier] — чтобы кадры
  /// перетаскивания не пересобирали плашки: они остаются тем же child.
  final ValueNotifier<double> _offset = ValueNotifier<double>(0);

  /// Куда тянет палец. Пружина догоняет эту цель — движение не повторяет
  /// ровно те же ступеньки, что пришли от сенсора.
  double _target = 0;
  double _velocity = 0;
  bool _dragging = false;
  bool _closing = false;
  bool _popped = false;

  /// Высота окна на последнем кадре: смещение при закрытии должно уйти
  /// ровно за нижнюю кромку, а порог смахивания считается от неё.
  double _height = 0;

  late final Ticker _ticker = createTicker(_onTick);
  Duration _lastTick = Duration.zero;

  /// Выход на закрытии: короткая кривая вместо пружины. Пружина стартует с
  /// нулевой скоростью и ещё полсекунды догоняла кромку — выход читался как
  /// лаг. Здесь окно сразу уезжает вниз за 170 мс, а затемнение гаснет
  /// обратным ходом маршрута (240 мс); они идут одновременно.
  static const Duration _exitDuration = Duration(milliseconds: 170);
  late final AnimationController _exit = AnimationController(
    vsync: this,
    duration: _exitDuration,
  )..addListener(_onExitTick);
  double _exitFrom = 0;
  double _exitTo = 0;

  /// Жёсткость пружины: отклик ~20 мс — рука не чувствует задержки, но
  /// ступеньки касаний сглаживаются.
  static const double _omega = 34;

  @override
  void dispose() {
    _exit.dispose();
    _ticker.dispose();
    _offset.dispose();
    super.dispose();
  }

  void _startTicker() {
    if (!_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration now) {
    final dt = _lastTick == Duration.zero
        // Первый кадр после старта: обычный шаг 120 Гц, иначе пружина
        // получает скачок и вздрагивает.
        ? 1 / 120
        : ((now - _lastTick).inMicroseconds / 1e6).clamp(1 / 240, 1 / 20);
    _lastTick = now;
    final step = criticallyDampedStep(
      value: _offset.value,
      velocity: _velocity,
      target: _target,
      omega: _omega,
      dt: dt,
    );
    _velocity = step.velocity;
    var next = step.value;
    // Цель — либо 0, либо «за кромку»: пружина не должна проскакивать
    // мимо в пустоту и возвращаться.
    if (_target <= 0) next = next < 0 ? 0 : next;
    if (_target > 0 && next > _target) next = _target;
    final settled = (next - _target).abs() < 0.35 && _velocity.abs() < 5;
    _offset.value = settled ? _target : next;
    if (settled) {
      _velocity = 0;
      if (!_dragging) {
        _ticker.stop();
        _lastTick = Duration.zero;
        if (_closing) _popNow();
      }
    }
    if (_target < 0) _target = 0;
  }

  void _onDragStart(DragStartDetails _) {
    _dragging = true;
    _ticker.stop();
    _lastTick = Duration.zero;
    _velocity = 0;
    _target = _offset.value;
    _startTicker();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final h = _height > 0 ? _height : 620.0;
    _target = (_target + details.delta.dy).clamp(0.0, h);
  }

  void _onDragEnd(DragEndDetails details) {
    _dragging = false;
    final h = _height > 0 ? _height : 620.0;
    final v = details.velocity.pixelsPerSecond.dy;
    // Резкий бросок вниз закрывает окно даже с небольшого пути; тянуть
    // больше трети высоты — тоже закрытие.
    if (v > 700 || (_offset.value > h * 0.32 && v > -120)) {
      _close();
    } else {
      _target = 0;
      _startTicker();
    }
  }

  /// Закрытие «как рукой»: окно уходит за кромку короткой кривой, а маршрут
  /// снимается сразу — затемнение гаснет параллельно, без лишней паузы на
  /// ожидание пружины.
  void _close() {
    if (_closing) return;
    _closing = true;
    _ticker.stop();
    _lastTick = Duration.zero;
    _dragging = false;
    _exitFrom = _offset.value;
    _exitTo = (_height > 0 ? _height : 620.0) + 40;
    _exit.forward(from: 0);
    // Снимаем маршрут следующим кадром: обратный ход затемнения стартует
    // сразу, а вызов pop не попадает внутрь обработки системного «назад».
    WidgetsBinding.instance.addPostFrameCallback((_) => _popNow());
  }

  void _onExitTick() {
    // easeInCubic — движение продолжает уже набранную скорость руки, а не
    // начинает с нуля, как пружина.
    final t = Curves.easeInCubic.transform(_exit.value);
    _offset.value = _exitFrom + (_exitTo - _exitFrom) * t;
  }

  void _popNow() {
    if (!mounted || _popped) return;
    _popped = true;
    Navigator.of(context).pop();
  }

  void _open(String url) {
    Navigator.of(context).pop();
    unawaited(widget.onOpenLink(url));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final accent = cs.primary;
    final radius = BorderRadius.circular(32);

    // Содержимое строится один раз: кадры перетаскивания трогают только
    // Transform снаружи.
    final panel = Container(
      key: _panelKey,
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 28,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Маркер: своя зона перетаскивания, не участвует в прокрутке.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: _onDragStart,
            onVerticalDragUpdate: _onDragUpdate,
            onVerticalDragEnd: _onDragEnd,
            child: SizedBox(
              height: 28,
              child: Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE23B4E).withValues(alpha: 0.70),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              accent.withValues(alpha: 0.22),
                              accent.withValues(alpha: 0.10),
                            ],
                          ),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Icon(Icons.favorite, color: accent, size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TiltLabel(stable: true, child: Text(
                          Translations.t('support', context, 'Support'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: cs.glassText,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.15,
                          ),
                        )),
                      ),
                      PressScale(
                        pressedScale: 0.86,
                        enableTilt: true,
                        maxTiltAngle: 0.14,
                        child: IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(
                            Icons.close_rounded,
                            color: cs.onSurfaceVariant,
                            size: 22,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TiltLabel(stable: true, child: Text(
                    Translations.t(
                      'supportAuthorBody',
                      context,
                      'If this app helps you, you can thank the developer '
                          'with a small donation.',
                    ),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      height: 1.4,
                    ),
                  )),
                  const SizedBox(height: 18),
                  _SupportPill(
                    label: 'Ozon',
                    icon: Icons.shopping_bag_rounded,
                    subtitle: Translations.t('supportOzonSubtitle', context),
                    gradient: theme.brightness == Brightness.dark
                        ? const [
                            Color(0x8C5A5F69),
                            Color(0x7A2E3036),
                            Color(0x6615161A),
                          ]
                        : const [
                            Color(0x8C525760),
                            Color(0x7A2A2C31),
                            Color(0x66121316),
                          ],
                    glow: theme.brightness == Brightness.dark
                        ? const Color(0xFF7D8494)
                        : const Color(0xFF2A2C31),
                    foreground: const Color(0x99FFFFFF),
                    onTap: () => _open(
                      'https://finance.ozon.ru/apps/sbp/ozonbankpay/'
                      'ccccb061-0a35-4e1b-8607-79c369b40b37',
                    ),
                  ),
                  const SizedBox(height: 10),
                  _SupportPill(
                    label: 'Boosty',
                    icon: Icons.rocket_launch_rounded,
                    subtitle: Translations.t('supportBoostySubtitle', context),
                    gradient: const [
                      Color(0xE6E63950),
                      Color(0xD9B71A38),
                      Color(0xCC7C0D22),
                    ],
                    glow: const Color(0xFFD42A45),
                    foreground: const Color(0x73FFFFFF),
                    onTap: () => _open(widget.boostyUrl),
                  ),
                  const SizedBox(height: 10),
                  // Ниже — та же «стеклянность», что у первых двух: плотные
                  // заливки в общем ряду выглядели тяжёлыми кнопками.
                  _SupportPill(
                    label: 'T-Bank',
                    icon: Icons.account_balance_wallet_rounded,
                    subtitle: Translations.t('supportTbankSubtitle', context),
                    gradient: const [
                      Color(0xB3FFE173),
                      Color(0xA6FFD21E),
                      Color(0x8CE8B500),
                    ],
                    glow: const Color(0xFFFFC400),
                    foreground: const Color(0xB3000000),
                    onTap: () => _open('https://t.tb.ru/pm_short/53ESGCsaxMK'),
                  ),
                  const SizedBox(height: 10),
                  _SupportPill(
                    label: 'Telegram',
                    icon: Icons.send_rounded,
                    subtitle: Translations.t(
                      'supportTelegramSubtitle',
                      context,
                    ),
                    gradient: const [
                      Color(0xB34FC3F7),
                      Color(0xA6229ED9),
                      Color(0x8C1478A8),
                    ],
                    glow: const Color(0xFF229ED9),
                    foreground: const Color(0xA6FFFFFF),
                    onTap: () => _open('https://t.me/Larafut'),
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    return PopScope(
      // Как у окна Ады: системный «назад» и свайп сначала уводят окно
      // вниз, и только потом снимается маршрут.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Align(
        alignment: Alignment.bottomCenter,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: ValueListenableBuilder<double>(
              valueListenable: _offset,
              builder: (context, offset, child) {
                // Высоту окна запоминаем на кадре раскладки: порог
                // смахивания и уход «за кромку» считаются от неё.
                if (_height == 0) _measure();
                return Transform.translate(
                  offset: Offset(0, offset),
                  child: child,
                );
              },
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final mq = MediaQuery.of(context);
                  // В ландшафте окно не выше экрана: содержимое прокрутится.
                  return ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: mq.size.height * 0.86,
                    ),
                    // У маршрута showGeneralDialog нет предка ни с
                    // Material, ни с DefaultTextStyle, поэтому Text
                    // наследовал фолбэк-стиль с жёлтым двойным
                    // подчёркиванием — оно появлялось под каждым
                    // заголовком и подписью окна. Свой стиль темы
                    // покрывает его, не добавляя лишнего слоя Material.
                    child: DefaultTextStyle(
                      style:
                          theme.textTheme.bodyMedium ??
                          const TextStyle(fontSize: 14),
                      child: panel,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  final GlobalKey _panelKey = GlobalKey();

  void _measure() {
    final box = _panelKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize && box.size.height > 0) {
      _height = box.size.height;
    }
  }
}
