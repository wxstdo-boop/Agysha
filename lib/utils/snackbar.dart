import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/haptics.dart';
import '../l10n/translations.dart';
import '../widgets/press_scale.dart';
import '../widgets/tilt_surface.dart';
import 'design_tokens.dart';

// Глобальный дедуп и мягкая замена: пока плашка висит, новое сообщение
// подменяет её содержимое на месте (никаких «вторых» снекбаров поверх) —
// поэтому быстрые тапы не превращаются в шторм overlay-entries.
OverlayEntry? _activeSnackBar;
_AnimatedSnackBarState? _activeSnackState;
// Группа текущей плашки: по ней её можно закрыть программно, когда причина
// появления исчезла (например, человек выдал системное право).
String? _activeSnackGroup;
// Вставка нового снекбара отложена на время ухода старого.
Timer? _pendingInsert;
DateTime? _lastSnackTime;
String? _lastSnackMessage;
final Duration _snackCooldown = const Duration(milliseconds: 1200);

/// Закрывает текущую плашку досрочно. [groupKey] ограничивает закрытие
/// своей группой: чужая плашка (например, «задача выполнена») останется.
void dismissBeautifulSnackBar({String? groupKey}) {
  if (groupKey != null && _activeSnackGroup != groupKey) return;
  _undoBatch = null;
  _pendingInsert?.cancel();
  _pendingInsert = null;
  final state = _activeSnackState;
  if (state == null || !state.mounted) {
    _activeSnackBar?.remove();
    _activeSnackBar = null;
    _activeSnackGroup = null;
    return;
  }
  state.dismissOut(ms: state.isUpdate ? 440 : 260);
}

/// Подменяет текст уже висящей плашки на месте (плавно, без новой панели).
///
/// Нужно там, где сообщение живёт вместе с процессом: прогресс скачивания
/// обновления обновляется десятки раз, и каждый раз новый снекбар мигал бы.
void updateBeautifulSnackBar(
  String message, {
  IconData icon = Icons.downloading_rounded,
  Color? iconColor,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final state = _activeSnackState;
  if (state == null || !state.mounted) return;
  state.updateContent(
    message,
    icon,
    iconColor,
    actionLabel: actionLabel,
    onAction: onAction,
  );
}

void showBeautifulSnackBar(
  BuildContext context, {
  required String message,
  IconData icon = Icons.check_circle_outline,
  Color? iconColor,
  Duration duration = const Duration(seconds: 3),
  String? groupKey,
  // Opt in for repeated confirmations that should remain on one surface.
  bool extendOnRepeat = false,
  // Optional inline action-кнопка справа. Если задана, снекбар
  // перестаёт IgnorePointer'ить, иначе — пропускает тапы только внутрь.
  String? actionLabel,
  VoidCallback? onAction,
}) {
  if (!context.mounted) return;
  // Notification actions run with navigatorKey.currentContext. The root
  // Navigator owns its overlay below it, so there is no Overlay ancestor.
  final overlay =
      Overlay.maybeOf(context) ?? Navigator.maybeOf(context)?.overlay;
  if (overlay == null || !overlay.mounted) return;
  final now = DateTime.now();
  final visible = _activeSnackState;
  final wantsAction = onAction != null && actionLabel != null;
  if (extendOnRepeat &&
      groupKey != null &&
      _activeSnackGroup == groupKey &&
      _lastSnackMessage == message &&
      visible != null &&
      visible.hasAction == wantsAction &&
      visible.extendForRepeat()) {
    _lastSnackTime = now;
    return;
  }
  // Полный дедуп: точно тот же текст в окне кулдауна — игнорируем.
  // Плашки с действием не дедупим: при быстром удалении двух записей
  // подряд «Отменить» должно вернуть ПОСЛЕДНЮЮ, а не первую.
  if (!wantsAction &&
      _lastSnackMessage == message &&
      _lastSnackTime != null &&
      now.difference(_lastSnackTime!) < _snackCooldown) {
    return;
  }
  if (_undoBatch?.restore != onAction) _undoBatch = null;
  // Плавная замена «на месте»: пока плашка висит, ЛЮБОЕ новое сообщение
  // мягко подменяет её текст. Второй снекбар поверх неё не появляется вовсе,
  // поэтому «наложения» двух плашек больше нет: нет ни дублей, ни рывка.
  // Единственное исключение — появление/исчезновение action-кнопки: её
  // нельзя дорисовать в уже существующей плашке, там идёт аккуратная эстафета.
  // Осиротевшая плашка: entry ещё в overlay, а состояния уже нет — раньше
  // такая плашка висела на экране вечно, потому что убирать её было некому.
  if (_activeSnackState == null && _activeSnackBar != null) {
    _activeSnackBar!.remove();
    _activeSnackBar = null;
  }
  if (visible != null &&
      visible.mounted &&
      !visible.isLeaving &&
      visible.hasAction == wantsAction &&
      visible.isUpdate == (groupKey == 'update')) {
    visible.updateContent(
      message,
      icon,
      iconColor,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
    );
    _lastSnackTime = now;
    _lastSnackMessage = message;
    _activeSnackGroup = groupKey;
    return;
  }

  _lastSnackTime = now;
  _lastSnackMessage = message;
  _activeSnackGroup = groupKey;

  final theme = Theme.of(context);
  final colorScheme = theme.colorScheme;

  void insert() {
    if (!context.mounted || !overlay.mounted) return;
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => _AnimatedSnackBar(
        message: message,
        icon: icon,
        iconColor: iconColor ?? colorScheme.onPrimaryContainer,
        theme: theme,
        duration: duration,
        isUpdate: groupKey == 'update',
        actionLabel: actionLabel,
        onAction: onAction,
        onInit: (state) => _activeSnackState = state,
        // Вызывается, когда анимация ухода дошла до нуля. Колбэк знает СВОЙ
        // entry, поэтому уходящий снекбар не спилит тот, что встал поверх.
        onFinished: () {
          if (_activeSnackBar == entry) {
            _undoBatch = null;
            _activeSnackBar = null;
            _activeSnackState = null;
            _activeSnackGroup = null;
          }
          entry.remove();
        },
        onDispose: () {
          if (_activeSnackBar == entry) {
            _undoBatch = null;
            _activeSnackBar = null;
            _activeSnackState = null;
            _activeSnackGroup = null;
          }
        },
      ),
    );
    _activeSnackBar = entry;
    overlay.insert(entry);
  }

  // Смена снекбаров (например, при появлении action-кнопки): предыдущий
  // мягко уплывает вниз (400 мс, easeInOutCubic), а новый влетает ЧУТЬ
  // позже, когда первый уже ушёл — поэтому две плашки не накладываются
  // друг на друга, переход выглядит спокойным.
  // Очередь быстрых сообщений отменяет незапущенную вставку, так что на
  // экране оседает только последнее.
  final leaving = _activeSnackState;
  _activeSnackState = null;
  _activeSnackBar = null;
  _pendingInsert?.cancel();
  if (leaving != null && leaving.mounted) {
    leaving.dismissOut(ms: 400);
    _pendingInsert = Timer(const Duration(milliseconds: 430), () {
      _pendingInsert = null;
      insert();
    });
    return;
  }
  insert();
}

// Удалённые подряд элементы восстанавливаются в обратном порядке.
// Так исходный индекс каждого элемента остаётся корректным.
_UndoBatch? _undoBatch;

class _UndoBatch {
  _UndoBatch(this.context, this.group, this.message, this.label);
  final BuildContext context;
  final String group, message, label;
  final actions = <FutureOr<void> Function()>[];
  bool busy = false;

  void show() {
    showBeautifulSnackBar(
      context,
      message: actions.length == 1 ? message : '$message (${actions.length})',
      icon: Icons.delete_outline_rounded,
      iconColor: Colors.orange,
      duration: const Duration(seconds: 6),
      groupKey: group,
      actionLabel: label,
      onAction: restore,
    );
  }

  Future<void> restore() async {
    if (busy || actions.isEmpty || _undoBatch != this) return;
    busy = true;
    final action = actions.removeLast();
    if (actions.isEmpty) dismissBeautifulSnackBar(groupKey: group);
    try {
      await action();
      if (_undoBatch == this && context.mounted && actions.isNotEmpty) show();
    } catch (_) {
      if (context.mounted) {
        showBeautifulSnackBar(
          context,
          message: Translations.t('dataStorageError', context),
          icon: Icons.warning_amber_rounded,
        );
      }
    } finally {
      busy = false;
    }
  }
}

void showBeautifulUndoSnackBar(
  BuildContext context, {
  required String message,
  required String groupKey,
  required String actionLabel,
  required FutureOr<void> Function() onAction,
}) {
  if (!context.mounted) return;
  final old = _undoBatch;
  final batch =
      old != null &&
          old.context == context &&
          old.group == groupKey &&
          _activeSnackGroup == groupKey &&
          !(_activeSnackState?.isLeaving ?? false)
      ? old
      : _UndoBatch(context, groupKey, message, actionLabel);
  _undoBatch = batch;
  batch.actions.add(onAction);
  batch.show();
}

class _AnimatedSnackBar extends StatefulWidget {
  final String message;
  final IconData icon;
  final Color iconColor;
  final ThemeData theme;
  final Duration duration;
  final bool isUpdate;
  final void Function(_AnimatedSnackBarState state)? onInit;
  final VoidCallback? onDispose;
  final VoidCallback? onFinished;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _AnimatedSnackBar({
    required this.message,
    required this.icon,
    required this.iconColor,
    required this.theme,
    required this.duration,
    required this.isUpdate,
    this.onInit,
    this.onDispose,
    this.onFinished,
    this.actionLabel,
    this.onAction,
  });

  @override
  State<_AnimatedSnackBar> createState() => _AnimatedSnackBarState();
}

class _AnimatedSnackBarState extends State<_AnimatedSnackBar>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late AnimationController _controller;
  late Animation<Offset> _slideAnimation;
  late Animation<double> _fadeAnimation;

  late String _message;
  late IconData _icon;
  late Color _iconColor;
  String? _actionLabel;
  VoidCallback? _onAction;

  late Duration _duration = widget.duration;
  Timer? _dismissTimer;
  Timer? _leaveFallback;
  bool _leaving = false;
  bool _resumeOnRepeat = false;

  /// Когда плашка появилась (или обновилась) — окно «шквала» считается от
  /// этого момента.
  DateTime shownAt = DateTime.now();

  /// Плашка уже уплывает — новое сообщение должно идти эстафетой, а не
  /// «оживлять» уходящую.
  bool get isLeaving => _leaving;
  bool get isUpdate => widget.isUpdate;

  @override
  void initState() {
    super.initState();
    _message = widget.message;
    _icon = widget.icon;
    _iconColor = widget.iconColor;
    _actionLabel = widget.actionLabel;
    _onAction = widget.onAction;
    shownAt = DateTime.now();

    _controller = AnimationController(
      duration: Duration(milliseconds: widget.isUpdate ? 480 : 420),
      vsync: this,
    );

    // easeOutCubic вместо easeOutBack: мягкий выезд без резкого
    // «перелёта»/дребезга — плашка плавно оседает снизу и так же
    // мягко (reverseCurve easeInOutCubic) уплывает вниз при скрытии.
    final curved = CurvedAnimation(
      parent: _controller,
      curve: widget.isUpdate ? Curves.easeInOutCubic : Curves.easeOutCubic,
      reverseCurve: Curves.easeInOutCubic,
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.28),
      end: Offset.zero,
    ).animate(curved);

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(curved);

    WidgetsBinding.instance.addObserver(this);
    _controller.forward();
    widget.onInit?.call(this);
    _scheduleDismiss();
  }

  /// Пока приложение в фоне (человек ушёл в системные настройки), тикер и
  /// таймеры Dart стоят. Поэтому срок жизни плашки считается ещё и по часам:
  /// на возврате в приложение просроченная плашка убирается сразу.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (DateTime.now().difference(shownAt) > _duration) {
      if (widget.isUpdate && !_leaving) {
        dismissOut(ms: 440);
      } else if (!widget.isUpdate) {
        _finish();
      }
    } else {
      _scheduleDismiss();
    }
  }

  /// Жёсткий сторож: если анимация ухода не доехала (нет кадров, приложение
  /// свернули посреди ухода), entry всё равно убирается из overlay.
  void _armHardStop() {
    _hardStop?.cancel();
    _hardStop = Timer(_duration + const Duration(milliseconds: 2500), _finish);
  }

  Timer? _hardStop;

  /// Плавно обновляет содержимое без пересоздания overlay-entry.
  /// Используется при быстрых ON↔OFF-переключениях одной группы и вообще
  /// для любого сообщения, пока плашка висит: пользователь видит одну
  /// плашку с мягко сменившимся текстом вместо второй поверх первой.
  void updateContent(
    String newMessage,
    IconData newIcon,
    Color? newColor, {
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) {
    if (duration != null) _duration = duration;
    // Уже уплывает — не «оживляем» его, новый снекбар встанет следом.
    if (_leaving) return;
    shownAt = DateTime.now();
    setState(() {
      _message = newMessage;
      _icon = newIcon;
      if (newColor != null) _iconColor = newColor;
      _actionLabel = actionLabel;
      _onAction = onAction;
    });
    // Таймер отложенного скрытия — перезапускаем, чтобы пользователь успел
    // прочитать новый текст после быстрого toggle.
    _scheduleDismiss();
  }

  /// Keep the same entry and restart its idle timer. If it has just started
  /// to leave automatically, bring it back from the current pose.
  bool extendForRepeat() {
    if (!mounted || _finished || (_leaving && !_resumeOnRepeat)) {
      return false;
    }
    if (_leaving) {
      _leaveFallback?.cancel();
      _leaving = false;
      _resumeOnRepeat = false;
      _controller.forward();
    }
    shownAt = DateTime.now();
    _scheduleDismiss();
    return true;
  }

  /// Есть ли у плашки action-кнопка — по этому признаку решается, можно ли
  /// обновить содержимое «на месте» или нужна эстафета плашек.
  bool get hasAction => _onAction != null && _actionLabel != null;

  /// Нажатие на кнопку действия: короткая тактильная отдача + сам вызов.
  void _handleAction() {
    if (_onAction == null) return;
    Haptics.light();
    _onAction!.call();
  }

  /// Плавный уход вниз. 400 мс — при эстафете сообщений, 900 мс — когда
  /// снекбар сам дотикал до конца. Кривая easeInOutCubic: плашка трогается
  /// мягко и так же мягко «растворяется» в конце, без обрыва.
  void dismissOut({int ms = 320, bool resumeOnRepeat = false}) {
    if (!mounted) return;
    if (_leaving) {
      if (!resumeOnRepeat) _resumeOnRepeat = false;
      return;
    }
    _leaving = true;
    _resumeOnRepeat = resumeOnRepeat;
    _dismissTimer?.cancel();
    _controller
        .animateTo(
          0.0,
          duration: Duration(milliseconds: ms),
          // Update banners ease only once, in the presentation curve.
          curve: widget.isUpdate ? Curves.linear : Curves.easeInOutCubic,
        )
        .then((_) => _finish());
    // Страховка: если тикер не доехал (быстрый тап, потеря vsync), entry
    // всё равно уберётся из overlay и не останется невидимым мусором.
    _leaveFallback = Timer(Duration(milliseconds: ms + 150), _finish);
  }

  bool _finished = false;
  void _finish() {
    if (_finished || !mounted) return;
    _finished = true;
    _leaveFallback?.cancel();
    widget.onFinished?.call();
  }

  void _scheduleDismiss() {
    _dismissTimer?.cancel();
    _dismissTimer = Timer(
      _duration,
      () => dismissOut(ms: widget.isUpdate ? 520 : 900, resumeOnRepeat: true),
    );
    _armHardStop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hardStop?.cancel();
    _dismissTimer?.cancel();
    _leaveFallback?.cancel();
    _controller.dispose();
    widget.onDispose?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasAction = _onAction != null && _actionLabel != null;
    final undo = hasAction && _icon == Icons.delete_outline_rounded;
    final dark = widget.theme.brightness == Brightness.dark;
    Widget place(Widget child) => Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 48, left: 16, right: 16),
        child: undo
            ? ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 354),
                child: child,
              )
            : child,
      ),
    );
    final panel = Material(
      color: Colors.transparent,
      // Обводка-кольцо как в разделе «Питание»: тонкий градиентный
      // край (акцент → третичный) вместо плоской белой каймы —
      // мягкий перелив по периметру, читается и на светлой, и на
      // тёмной теме. Кольцо — внешний контейнер с padding 1.3
      // (тонина каймы, как в питании), тень только у него.
      child: Container(
        padding: const EdgeInsets.all(1.3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Radii.lg),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              widget.theme.colorScheme.primary.withValues(
                alpha: dark ? 0.60 : 0.45,
              ),
              widget.theme.colorScheme.primary.withValues(
                alpha: dark ? 0.12 : 0.10,
              ),
              widget.theme.colorScheme.tertiary.withValues(
                alpha: dark ? 0.48 : 0.30,
              ),
            ],
            stops: const <double>[0, 0.55, 1],
          ),
          boxShadow: [
            BoxShadow(
              color: widget.theme.shadowColor.withValues(alpha: 0.18),
              blurRadius: 20,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Container(
          padding: undo
              ? const EdgeInsets.only(left: 12, right: 6, top: 2, bottom: 2)
              : const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            // Заметно прозрачный фон: сквозь плашку виден экран под
            // ней. Без размытия — `BackdropFilter` под анимацией
            // пересобирал размытие каждый кадр и плашка «мигала».
            color: widget.theme.colorScheme.primaryContainer.withValues(
              alpha: undo
                  ? 1
                  : dark
                  ? 0.72
                  : 0.78,
            ),
            borderRadius: BorderRadius.circular(Radii.ringInner),
          ),
          child: AnimatedSize(
            key: const ValueKey('snackbar_content_size'),
            alignment: Alignment.centerLeft,
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeInOutSine,
            child: Row(
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  transitionBuilder: (child, anim) => ScaleTransition(
                    scale: Tween<double>(begin: 0.6, end: 1.0).animate(anim),
                    child: FadeTransition(opacity: anim, child: child),
                  ),
                  child: Icon(
                    _icon,
                    key: ValueKey(_icon.codePoint),
                    size: 20,
                    color: _iconColor,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 320),
                    switchInCurve: Curves.easeInOutCubic,
                    switchOutCurve: Curves.easeInOutCubic,
                    // ВАЖНО: текст прижат ВЛЕВО и в стопке остаётся
                    // только предыдущий вариант.
                    layoutBuilder: (current, previous) => Stack(
                      alignment: Alignment.centerLeft,
                      clipBehavior: Clip.hardEdge,
                      children: [
                        if (previous.isNotEmpty)
                          Positioned(left: 0, right: 0, child: previous.last),
                        ?current,
                      ],
                    ),
                    transitionBuilder: (child, anim) {
                      final slide =
                          Tween<Offset>(
                            begin: const Offset(0.018, 0),
                            end: Offset.zero,
                          ).animate(
                            CurvedAnimation(
                              parent: anim,
                              curve: Curves.easeOutCubic,
                              reverseCurve: Curves.easeInCubic,
                            ),
                          );
                      return ClipRect(
                        child: SlideTransition(
                          position: slide,
                          child: FadeTransition(opacity: anim, child: child),
                        ),
                      );
                    },
                    child: Text(
                      _message,
                      key: ValueKey(_message),
                      style: widget.theme.textTheme.bodyMedium?.copyWith(
                        color: widget.theme.colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                        // «Чуть крупнее»: снекбар — короткое
                        // служебное сообщение, мелким быть не
                        // должно. +2 к базовому размеру.
                        fontSize:
                            (widget.theme.textTheme.bodyMedium?.fontSize ??
                                14) +
                            2,
                      ),
                    ),
                  ),
                ),
                if (hasAction) ...[
                  const SizedBox(width: 8),
                  PressScale(
                    softTilt: true,
                    enableTilt: true,
                    maxTiltAngle: 0.18,
                    pressedScale: 0.9,

                    pressedOpacity: undo ? 1 : 0.72,
                    minTapProgress: 0.6,
                    duration: const Duration(milliseconds: 150),
                    releaseDuration: const Duration(milliseconds: 360),
                    curve: Curves.easeInOutSine,
                    child: TextButton(
                      onPressed: _handleAction,
                      style: TextButton.styleFrom(
                        foregroundColor: widget.theme.colorScheme.primary,
                        overlayColor: Colors.transparent,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(48, 48),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, anim) =>
                            FadeTransition(opacity: anim, child: child),
                        child: TiltLabel(
                          key: ValueKey<String?>(_actionLabel),
                          child: Text(_actionLabel!),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    final animated = AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final opacity = _fadeAnimation.value;
        if (!widget.isUpdate && opacity <= 0.01) {
          return const SizedBox.shrink();
        }
        // The update banner moves a few logical pixels, not a fraction
        // of the entire screen. Keep the panel mounted throughout the fade.
        return IgnorePointer(
          ignoring: !hasAction || (widget.isUpdate && opacity < 0.5),
          child: FadeTransition(
            opacity: _fadeAnimation,
            child: widget.isUpdate
                ? Transform.translate(
                    offset: Offset(0, 20 * (1 - opacity)),
                    child: child,
                  )
                : SlideTransition(position: _slideAnimation, child: child),
          ),
        );
      },
      child: widget.isUpdate ? RepaintBoundary(child: panel) : place(panel),
    );
    return widget.isUpdate ? place(animated) : animated;
  }
}
