import 'dart:async';
import 'dart:convert';

import '../services/haptics.dart';

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb, compute;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:material_ui/material_ui.dart';
import '../utils/steady_scroll_physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'agysha_bunny.dart';
import 'press_scale.dart';
import 'tilt_surface.dart';
import 'press_splat.dart' show GlassFabTile;
import 'glass_sheen.dart';
import 'section_pill.dart';
import '../l10n/locale_provider.dart';
import '../l10n/translations.dart';
import '../services/ada_call_channel.dart';
import '../services/ada_call_history.dart';
import '../services/ai_guide_service.dart';
import '../services/ai_chat_store.dart';
import '../services/ada_turns.dart';
import '../services/json_file.dart';
import '../utils/spring_math.dart';
import '../utils/wide_dash_formatter.dart';
import '../utils/wide_dash_controller.dart';
import '../services/prefs.dart';
import '../services/settings_service.dart';
import '../overlay/overlay_bridge.dart';
import 'ada_avatars.dart';
import 'ada_chat_reveal.dart';
import 'ada_call_overlay.dart';
import 'ada_space_backdrop.dart';
import 'ada_winter.dart';
import 'ada_thread.dart';
import 'ada_message_meta.dart';
import '../services/ada_transcript_format.dart';
import '../services/ada_voice_service.dart';
import '../services/ada_live_reply.dart';
import '../utils/snackbar.dart';
import '../utils/context_menu.dart';
import '../utils/markdown_text.dart';
import '../widgets/beautiful_selection.dart';
import '../widgets/smooth_tooltip.dart';
import '../widgets/smooth_typing.dart';
import '../utils/design_tokens.dart';
import '../utils/motion_prefs.dart';
import '../widgets/smooth_caret.dart';
import '../widgets/ada_tap_ripple.dart';
import '../widgets/hot_streak_pill.dart';
import '../widgets/inline_keyboard.dart';
import '../utils/app_sheet_style.dart';

export 'berserk_sheet.dart';
part 'ai_guide_bubbles.dart';
part 'ai_guide_floating.dart';

/// Режим «в окне»: мини-чат свернут в плавающее окошко поверх приложения.
/// Значение хранится в prefs ('ai_floating') — переживает перезапуск.
final ValueNotifier<bool> aiFloating = ValueNotifier<bool>(false);

/// Полностью выключает плавающее окошко Ады: снимает флаг «в окне»,
/// прячет пузырь в приложении и закрывает системный оверлей.
///
/// Один путь на все «убрать Аду»: раньше каждый вызывающий гасил только
/// свою половину состояния, и после «убрал пузырь → вернулся в приложение»
/// системное окно оставалось висеть поверх экрана (а его прозрачная область
/// ещё и перехватывала касания — таблетка разделов «не отвечала»).
Future<void> disableAdaFloating() async {
  if (aiFloating.value) aiFloating.value = false;
  try {
    if (globalPrefs.getBool('ai_floating') ?? false) {
      await globalPrefs.setBool('ai_floating', false);
    }
  } catch (_) {}
  await fadeOutAndCloseAdaOverlay();
}

/// Гасит пузырь и только потом закрывает системное окно.
///
/// Единственный путь закрытия: снятие флага `aiFloating` вызывает слушатель
/// в main.dart, а он раньше закрывал окно сразу — пузырь пропадал кадром,
/// не успев доиграть 320-мс затухание. Теперь и слушатель, и
/// [disableAdaFloating] идут сюда; повторный вызов во время затухания
/// игнорируется, чтобы два закрытия не спорили за окно.
bool _adaOverlayClosing = false;

Future<void> fadeOutAndCloseAdaOverlay() async {
  if (kIsWeb || _adaOverlayClosing) return;
  _adaOverlayClosing = true;
  try {
    if (await isAdaOverlayActive()) {
      try {
        await syncOverlayState({'cmd': 'fade_out'});
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 360));
    }
  } catch (_) {
  } finally {
    try {
      await closeAdaOverlay();
    } catch (_) {}
    _adaOverlayClosing = false;
  }
}

/// Приватность: плавающее окошко скрывается, когда открыт экран блокировки
/// (PIN) — чтобы нельзя было открыть чат в обход блокировки.
final ValueNotifier<bool> aiLockScreenVisible = ValueNotifier<bool>(false);

/// Что делает системный «назад»/свайп от края в чате Ады.
///
/// Порядок шагов важен: пока открыта клавиатура, первый «назад» убирает
/// только её, и лишь следующий закрывает окно. Иначе одним свайпом
/// смахивало и клавиатуру, и весь чат с перепиской.
enum AdaBackStep { hideKeyboard, closeSheet }

AdaBackStep adaBackStepFor({
  required bool keyboardOpen,
  required bool inputFocused,
}) => (keyboardOpen || inputFocused)
    ? AdaBackStep.hideKeyboard
    : AdaBackStep.closeSheet;

/// Глобальный счётчик активных чатов — защита от множественного открытия
/// плавающего окошка (tap → chat → tap → chat → ...).
int _activeChats = 0;
// Анти-дребезг: пока лист открывается/закрывается — тапы по значку Ады
// игнорируются (иначе частые тапы давали мигание окна).
bool _chatBusy = false;
DateTime? _chatCloseAt;

/// Маленький кружок рядом с кнопкой «+». Появляется, когда в настройках
/// включён «Искусственный проводник». Открывает мини-чат Ады.
/// Аватарка Ады, ЖИВО реагирующая на смену значка ([adaAvatarVariant]).
/// В сообщениях, индикаторе печати и плавающей кнопке const-версия
/// «застывала» на старом значке — после смены старые и новые аватарки
/// выглядели как дубликаты. Здесь каждый значок плавно перетекает в новый.
class LiveAdaAvatar extends StatelessWidget {
  final double size;

  /// Монхром — для кнопки-Ады на плите: см. [AdaAvatar.monochrome].
  final bool monochrome;

  final bool dimensional;

  const LiveAdaAvatar({
    super.key,
    required this.size,
    this.monochrome = false,
    this.dimensional = false,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: adaAvatarVariant,
      builder: (context, idx, _) => _AdaPortraitSwitch(
        child: AdaAvatar(
          variantIndex: idx,
          size: size,
          monochrome: monochrome,
          dimensional: dimensional,
          key: ValueKey('live_ada_${size}_${monochrome}_$idx'),
        ),
      ),
    );
  }
}

class AiGuideFloatingButton extends StatefulWidget {
  const AiGuideFloatingButton({super.key});

  @override
  State<AiGuideFloatingButton> createState() => _AiGuideFloatingButtonState();
}

class _AiGuideFloatingButtonState extends State<AiGuideFloatingButton> {
  @override
  void initState() {
    super.initState();
    // Подтягиваем текущее значение в notifier (на случай, если settings
    // ещё не грузились) — и виджет сам подхватит его через слушатель.
    SettingsService.loadAiGuide();
  }

  @override
  Widget build(BuildContext context) {
    // Живой слушатель: кружок появляется МГНОВЕННО при включении
    // проводника в настройках — без перезапуска приложения.
    return ValueListenableBuilder<bool>(
      valueListenable: SettingsService.aiGuideEnabled,
      builder: (context, enabled, _) {
        if (!enabled) return const SizedBox.shrink();
        // Режим «в окне» включён — кружок у «+» скрыт, живёт окошко.
        // Возвращение кнопки после закрытия окошка — плавное (fade+scale
        // с пружинкой), а не мгновенное.
        return ValueListenableBuilder<bool>(
          valueListenable: aiFloating,
          builder: (context, floating, _) {
            return AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              switchInCurve: Curves.easeOutBack,
              switchOutCurve: Curves.easeIn,
              transitionBuilder: (child, anim) => ScaleTransition(
                scale: anim,
                child: FadeTransition(opacity: anim, child: child),
              ),
              child: floating
                  ? const SizedBox.shrink(key: ValueKey('hidden'))
                  : KeyedSubtree(
                      key: const ValueKey('ada_fab'),
                      child: _buildFab(context),
                    ),
            );
          },
        );
      },
    );
  }

  Widget _buildFab(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SmoothTooltip(
      message: Translations.t('aiGuide', context, 'Ада Край (Cry 0.72)'),
      preferredAbove: true,
      child: PressScale(
        pressedScale: 0.92,
        enableTilt: false,
        duration: const Duration(milliseconds: 220),
        releaseDuration: const Duration(milliseconds: 320),
        child: GlassFabTile(
          size: 44,
          child: Material(
            color: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(44 * 0.40),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              borderRadius: BorderRadius.circular(44 * 0.40),
              splashColor: cs.primary.withValues(alpha: 0.085),
              highlightColor: cs.primary.withValues(alpha: 0.045),
              onTap: () => showAiGuideChat(context),
              child: const Center(
                child: LiveAdaAvatar(
                  size: 26,
                  monochrome: true,
                  dimensional: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Поколение чата: растёт при очистке. Отправленные в фоне ответы Ады
/// сверяют своё поколение и НЕ вставляются, если чат успели очистить
/// (иначе после удаления истории «проскальзывал» старый ответ).
int adaChatGeneration = 0;

/// Одно кольцо по всем сохранённым вариантам: не нужно хранить или
/// синхронизировать колоду. Нечётный шаг 13 взаимно прост с 120, поэтому
/// каждый кадр зеркален предыдущему, а повтор возможен только через круг.
class AdaAvatarCycler {
  const AdaAvatarCycler();

  int next(int current) => (current + 13) % adaAvatarVariantCount;
}

const AdaAvatarCycler adaAvatarCycler = AdaAvatarCycler();

/// Тап по сердечку/значку Ады: следующий вариант в кольце.
void cycleAdaAvatar() {
  final best = adaAvatarCycler.next(adaAvatarVariant.value);
  setAdaAvatarVariant(best);
  Haptics.select();
  // Живая синхронизация с мини-окошком (отдельный движок): аватарка
  // меняется там при ближайшем опросе (~0.7с), через файл состояния.
  writeAdaSyncState(avatar: best);
}

/// Чат Ады сейчас на экране. Нужен навигации: экран PIN заменяет весь
/// стек маршрутов и сносит открытый лист, а чат после этого надо вернуть.
bool get aiGuideChatOpen => _activeChats > 0;

/// Максимальная длительность одного звонка Аде, включая паузы и ошибки.
const adaCallMaximumDuration = Duration(hours: 12);

/// Открывает мини-чат Ады снизу экрана.
// Move the same State between the sheet and the compact call controls.
// Keeping a single owner avoids restarting speech or losing a pending reply.
GlobalKey<_AiChatBodyState>? _compactCall;
OverlayEntry? _compactEntry;

void _removeCompactCall() {
  _compactCall = null;
  _compactEntry?.remove();
  _compactEntry?.dispose();
  _compactEntry = null;
}

Future<void> showAiGuideChat(BuildContext context) {
  // Быстрые повторные тапы по значку Ады не должны дёргать окно туда-сюда:
  // пока лист открывается/закрывается (или только что закрылся) — тап
  // игнорируется. Раньше частые тапы давали «окно не вылезает и мигает».
  if (_activeChats > 0 || _chatBusy) return Future<void>.value();
  // Ещё ни разу не закрывался — первый тап всегда проходит (Duration.zero
  // здесь НЕЛЬЗЯ: он < кулдауна и заблокировал бы самое первое открытие).
  final sinceClose = _chatCloseAt == null
      ? const Duration(seconds: 10)
      : DateTime.now().difference(_chatCloseAt!);
  // Короткий кулдаун после закрытия: тап сразу после закрытия снова
  // открывает чат (раньше 1.2 с «проглатывал» второй тап — «через раз»).
  // Защита от пачек тапов — сам isDismissible: false: чат не закрывается
  // от повторного тапа, так что мигать больше нечему.
  if (_compactCall == null && sinceClose < const Duration(milliseconds: 300)) {
    return Future<void>.value();
  }
  final key = _compactCall ?? GlobalKey<_AiChatBodyState>();
  _removeCompactCall();
  _activeChats++;
  _chatBusy = true;
  // Чат открыт на весь экран — пузыря больше нет. Без сброса после
  // возврата из пузыря кнопка «режим в пузыре» оставалась в активном
  // состоянии, и первый тап по ней только снимал старую метку: со стороны
  // это выглядело как «первый тап не работает».
  if (aiFloating.value) {
    aiFloating.value = false;
    globalPrefs.setBool('ai_floating', false);
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    // Случайные тапы по фону не закрывают чат. Назад и свайп за
    // маркер обрабатывает сам лист, с одной и той же анимацией.
    isDismissible: false,
    enableDrag: false,
    // Затемнение под чатом почти незаметное. Раньше здесь стоял дефолтный
    // чёрный полумрак: лист закрывался, а если закрытие пришлось на жест,
    // экран под ним ещё догонял затухание — читалось как «остался задний
    // фон». Сам лист почти непрозрачный, ему затемнение не нужно.
    barrierColor: Colors.transparent,
    // Плавный выезд и мягкое закрытие с естественным затуханием (easeOutCubic / easeInCubic)
    sheetAnimationStyle: appSheetStyle().copyWith(
      // Уход короче общего: лист уже сложился вниз своей складкой, и
      // длинный reverse только держал на экране полупрозрачный хвост.
      reverseDuration: const Duration(milliseconds: 150),
    ),
    // Отделяем тяжёлую ленту чата в отдельный composited layer: во время
    // выезда bottom sheet Android двигает готовый слой, а не перерисовывает
    // весь экран и все карточки под ним на каждом кадре.
    builder: (_) => RepaintBoundary(child: _AiChatSheet(key)),
  ).whenComplete(() {
    _activeChats = 0;
    _chatBusy = false;
    _chatCloseAt = DateTime.now();
  });
}

/// Фиксированное окно ИИ-чата с адаптивным стеклом и закруглением всех 4 углов.
class _AiChatSheet extends StatefulWidget {
  const _AiChatSheet(this.bodyKey);
  final GlobalKey<_AiChatBodyState> bodyKey;

  @override
  State<_AiChatSheet> createState() => _AiChatSheetState();
}

class _AiChatSheetState extends State<_AiChatSheet>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  /// Насколько лист уже сложен вниз, px. Ведётся пальцем за маркер и
  /// доводится анимацией до 0 (вернулись) или до полной высоты (закрылись).
  double _fold = 0;
  bool _folding = false;
  bool _foldHandleHeld = false;
  bool _edgeBackActive = false;
  double _edgeBackStart = 0;
  double _foldFrom = 0;
  double _foldTo = 0;
  Curve _foldCurve = Curves.easeOutCubic;
  VoidCallback? _foldDone;

  /// Высота листа на последнем кадре — нужна системному «назад»/свайпу:
  /// складка должна уйти ровно на неё, иначе лист закрывается с пустым
  /// хвостом или обрезается на полпути.
  double _sheetH = 0;

  /// Закрытие уже запущено (системный жест или крестик): второй вызов
  /// ничего не перезапускает, иначе лист «дёргался».
  bool _closing = false;

  late final AnimationController _foldAnim = AnimationController(vsync: this)
    ..addListener(_onFoldTick);

  /// Both gestures feed one damped motion, including reverse movement.
  double _foldTarget = 0;
  double _foldVelocity = 0;
  late final Ticker _dragTicker = createTicker(_onDragTick);
  Duration _dragLast = Duration.zero;
  static const double _dragOmega = 37;
  static const double _minimumHoldTravel = 0.72;
  static const double _maximumHoldTravel = 0.88;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent event) {
    if (!mounted ||
        _closing ||
        _folding ||
        event.isButtonEvent ||
        ModalRoute.of(context)?.isCurrent != true ||
        (body?.hasKeyboardForBack ?? false) ||
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      return false;
    }
    _foldAnim.stop();
    _foldDone = null;
    _stopDragTicker();
    _edgeBackStart = _fold;
    _foldTarget = _fold;
    setState(() {
      _edgeBackActive = true;
      _foldHandleHeld = false;
    });
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent event) {
    if (!_edgeBackActive || !mounted || _closing) return;
    final max = _sheetH * _maximumHoldTravel;
    _foldTarget = (_edgeBackStart + (max - _edgeBackStart) * event.progress)
        .clamp(0, max);
    _startDragTicker();
  }

  @override
  void handleCancelBackGesture() {
    if (!_edgeBackActive || !mounted || _closing) return;
    _stopDragTicker();
    setState(() => _edgeBackActive = false);
    _returnFold();
  }

  @override
  void handleCommitBackGesture() {
    if (!_edgeBackActive || !mounted || _closing) return;
    _edgeBackActive = false;
    _requestClose(fromDrag: true);
  }

  void _onDragTick(Duration now) {
    final dt = _dragLast == Duration.zero
        // Первый кадр: обычный шаг 120 Гц, иначе пружина получает скачок.
        ? 1 / 120
        : ((now - _dragLast).inMicroseconds / 1e6).clamp(1 / 240, 1 / 20);
    _dragLast = now;
    final step = criticallyDampedStep(
      value: _fold,
      velocity: _foldVelocity,
      target: _foldTarget,
      omega: _dragOmega,
      dt: dt,
    );
    _foldVelocity = step.velocity;
    // Bound the integration from both directions without snapping straight
    // to the finger when it changes direction.
    final lo = math.min(_fold, _foldTarget);
    final hi = math.max(_fold, _foldTarget);
    final next = step.value.clamp(lo, hi);
    if (!mounted) return;
    if ((next - _fold).abs() < 0.01 && step.velocity.abs() < 1) {
      // Дошли до пальца — тикер гасим, чтобы не крутился, пока рука стоит.
      _foldVelocity = 0;
      _dragTicker.stop();
      _dragLast = Duration.zero;
      return;
    }
    setState(() => _fold = next);
  }

  void _startDragTicker() {
    if (!_dragTicker.isActive) {
      _dragLast = Duration.zero;
      _dragTicker.start();
    }
  }

  void _stopDragTicker() {
    _dragTicker.stop();
    _dragLast = Duration.zero;
    _foldVelocity = 0;
  }

  void _onFoldTick() {
    if (!mounted) return;
    final t = _foldCurve.transform(_foldAnim.value.clamp(0.0, 1.0));
    setState(() => _fold = _foldFrom + (_foldTo - _foldFrom) * t);
    if (_foldAnim.isCompleted) {
      final done = _foldDone;
      _foldDone = null;
      done?.call();
    }
  }

  void _animateFold(
    double target, {
    required Duration duration,
    required Curve curve,
    VoidCallback? onDone,
  }) {
    if (MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      setState(() => _fold = target);
      onDone?.call();
      return;
    }
    _foldFrom = _fold;
    _foldTo = target;
    _foldCurve = curve;
    _foldDone = onDone;
    _foldAnim
      ..stop()
      ..duration = duration
      ..forward(from: 0);
  }

  void _setFoldHandleHeld(bool held) {
    if (!mounted || _closing || _edgeBackActive || _foldHandleHeld == held) {
      return;
    }
    setState(() => _foldHandleHeld = held);
  }

  void _onFoldStart(DragStartDetails _) {
    if (_closing || _edgeBackActive) return;
    _foldAnim.stop();
    _foldDone = null;
    _foldTarget = _fold;
    _foldVelocity = 0;
    _startDragTicker();
    setState(() => _folding = true);
  }

  void _onFoldUpdate(DragUpdateDetails details, double sheetHeight) {
    if (_closing || !_folding) return;
    // Только цель: видимое значение ведёт пружина в [_onDragTick].
    _foldTarget = (_foldTarget + details.delta.dy).clamp(
      0.0,
      sheetHeight * _maximumHoldTravel,
    );
    _startDragTicker();
  }

  void _onFoldEnd(DragEndDetails _, double sheetHeight) {
    if (_closing || !_folding) return;
    _stopDragTicker();
    setState(() => _folding = false);
    if (_foldTarget >= sheetHeight * _minimumHoldTravel) {
      _requestClose(fromDrag: true);
    } else {
      _returnFold();
    }
  }

  void _onFoldCancel() {
    if (_closing || !_folding) return;
    _stopDragTicker();
    setState(() => _folding = false);
    _returnFold();
  }

  void _returnFold() => _animateFold(
    0,
    duration: const Duration(milliseconds: 360),
    curve: Curves.easeInOutCubic,
  );

  /// Роут снимаем РОВНО раз. Двойной pop уносил не только лист, но и
  /// экран под ним: снаружи это выглядело как «закрыл чат — остался пустой
  /// тёмный фон».
  bool _popped = false;

  void _popNow() {
    if (!mounted || _popped) return;
    _popped = true;
    Navigator.of(context).pop();
  }

  /// Закрытие листа «как рукой»: сначала лист плавно складывается вниз,
  /// только потом закрывается роут. Так системная кнопка «назад» и
  /// edge-swipe на телефоне дают тот же мягкий уход, что и свайп за маркер,
  /// а не мгновенное исчезновение окна.
  void _requestClose({bool fromDrag = false}) {
    if (_closing || !mounted) return;
    final h = _sheetH > 0 ? _sheetH : 460.0;
    _closing = true;
    _stopDragTicker();
    setState(() {
      _folding = false;
      _foldHandleHeld = false;
      _edgeBackActive = false;
    });
    _animateFold(
      h,
      duration: fromDrag
          ? const Duration(milliseconds: 370)
          : const Duration(milliseconds: 420),
      curve: Curves.easeInOutCubic,
      onDone: _popNow,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dragTicker.dispose();
    _foldAnim.dispose();
    super.dispose();
  }

  /// Клавиатура и её состояние живут в теле чата, а «назад» ловит лист:
  /// ключ даёт листу право спросить тело, открыта ли клавиатура.
  GlobalKey<_AiChatBodyState> get _bodyKey => widget.bodyKey;
  bool _detached = false;

  void _minimizeCall() {
    final state = body;
    if (state == null ||
        !state._callActive ||
        state._callMuted ||
        state._callSuspended ||
        _detached) {
      return;
    }
    final overlay = Overlay.of(context, rootOverlay: true);
    final key = _bodyKey;
    setState(() => _detached = true);
    _compactCall = key;
    final entry = OverlayEntry(
      maintainState: true,
      builder: (context) => Stack(
        children: [
          Positioned.fill(
            child: Offstage(
              child: TickerMode(
                enabled: false,
                child: Material(child: _AiChatBody(key: key)),
              ),
            ),
          ),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 8,
            right: 12,
            child: ValueListenableBuilder<bool>(
              valueListenable: aiLockScreenVisible,
              builder: (_, locked, child) =>
                  locked ? const SizedBox.shrink() : child!,
              child: Material(
                elevation: 5,
                shape: const StadiumBorder(),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.call_rounded),
                      key: const ValueKey('ada_restore_call'),
                      onPressed: () => showAiGuideChat(context),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.call_end_rounded,
                        color: Colors.redAccent,
                      ),
                      onPressed: state._endCall,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
    _compactEntry = entry;
    overlay.insert(entry);
  }

  _AiChatBodyState? get body => _bodyKey.currentState;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final mq = MediaQuery.of(context);
    final keyboard = mq.viewInsets.bottom;
    // Окно поднимается над клавиатурой на её высоту и меряется по
    // ОСТАВШЕМУСЯ месту: раньше высота считалась от полного экрана, лист
    // уходил за клавиатуру, и поле ввода с быстрыми чипами «еле
    // вмещалось». Теперь клавиатура всегда влезает целиком.
    final usableH = math.max(mq.size.height - keyboard, 240.0);
    final maxH = math.max(usableH - 12, 200.0);
    // 0.86 вместо 0.94: окно не «долбит» в верхний и нижний край экрана,
    // остаётся воздух вокруг, а системная клавиатура влезает целиком.
    final sheetHeight = (usableH * 0.86)
        .clamp(math.min(300.0, maxH), maxH)
        .toDouble();
    // Складка за маркер: лист укорачивается сверху и «уходит в стол».
    final foldedHeight = (sheetHeight - _fold).clamp(0.0, sheetHeight);
    final foldProgress = sheetHeight <= 0
        ? 0.0
        : (_fold / sheetHeight).clamp(0.0, 1.0);
    if (!_folding && _fold <= 0.5) _sheetH = sheetHeight;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _minimizeCall();
          return;
        }
        // На первом «назад» убираем только клавиатуру.
        if (body?.hideKeyboardForBack() ?? false) return;
        _requestClose();
      },
      child: RepaintBoundary(
        // Отступ следует за IME покадрово (MediaQuery.viewInsets сам
        // анимирован системой). AnimatedPadding добавлял свою 220 мс
        // задержку поверх системной — лист догонял клавиатуру и на каждом
        // кадре отставал: вход в чат с клавиатурой «дёргался».
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, 0, 12, 8 + keyboard),
          child: AdaTapRipple(
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final fullWidth = constraints.maxWidth;
                    return TweenAnimationBuilder<double>(
                      key: const ValueKey('ada_chat_fold_press'),
                      tween: Tween<double>(
                        end: _foldHandleHeld && !MotionPrefs.shouldReduceMotion
                            ? 0.965
                            : 1,
                      ),
                      duration: MotionPrefs.shouldReduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 230),
                      curve: Curves.easeInOutCubic,
                      builder: (context, press, child) {
                        final foldInset =
                            24 * Curves.easeOutCubic.transform(foldProgress);
                        final pressInset =
                            (fullWidth - 2 * foldInset) * (1 - press) / 2;
                        return Opacity(
                          opacity: (1 - math.pow(foldProgress, 2) * 0.9).clamp(
                            0.0,
                            1.0,
                          ),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: foldInset + pressInset,
                            ),
                            child: ClipRRect(
                              key: const ValueKey('ada_chat_fold_sheet'),
                              borderRadius: BorderRadius.circular(32),
                              child: DecoratedBox(
                                position: DecorationPosition.foreground,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(32),
                                  border: Border.all(
                                    color: Colors.white.withValues(
                                      alpha: isDark ? 0.18 : 0.45,
                                    ),
                                  ),
                                ),
                                // Складывается только маска. Содержимое
                                // остаётся полноразмерным у нижнего края:
                                // строки не прыгают и буквы не ужимаются.
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  heightFactor: (1 - foldProgress) * press,
                                  child: OverflowBox(
                                    alignment: Alignment.bottomCenter,
                                    minWidth: fullWidth,
                                    maxWidth: fullWidth,
                                    fit: OverflowBoxFit.deferToChild,
                                    child: child,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                      child: AnimatedContainer(
                        key: const ValueKey('ada_chat_fold_content'),
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        height: sheetHeight,
                        decoration: BoxDecoration(
                          // Оставляем лёгкую прозрачность, но фон меньше
                          // спорит с текстом чата. Без живого blur за листом.
                          // Стекло остаётся, но плотнее прежнего: сквозь
                          // 0.85 фон слишком спорил с текстом и резал глаза.
                          color: theme.scaffoldBackgroundColor.withValues(
                            alpha: isDark ? 0.95 : 0.97,
                          ),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              theme.scaffoldBackgroundColor.withValues(
                                alpha: isDark ? 0.96 : 0.975,
                              ),
                              theme.colorScheme.surfaceContainerLow.withValues(
                                alpha: isDark ? 0.94 : 0.96,
                              ),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(32),
                        ),
                        child: MediaQuery.removeViewInsets(
                          context: context,
                          removeBottom: true,
                          child: _detached
                              ? const SizedBox.shrink()
                              : _AiChatBody(key: _bodyKey),
                        ),
                      ),
                    );
                  },
                ),
                // Зона маркера: тащим вниз — лист складывается; отпустили
                // выше порога — доезжает до низа и закрывается.
                if (!_closing && !_edgeBackActive && foldedHeight > 8)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Listener(
                        key: const ValueKey('ada_chat_fold_handle'),
                        behavior: HitTestBehavior.translucent,
                        onPointerDown: (_) => _setFoldHandleHeld(true),
                        onPointerUp: (_) => _setFoldHandleHeld(false),
                        onPointerCancel: (_) => _setFoldHandleHeld(false),
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onVerticalDragStart: _onFoldStart,
                          onVerticalDragUpdate: (d) =>
                              _onFoldUpdate(d, sheetHeight),
                          onVerticalDragEnd: (d) => _onFoldEnd(d, sheetHeight),
                          onVerticalDragCancel: _onFoldCancel,
                          child: const SizedBox(width: 240, height: 34),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A call outlives its presentation route within this process. No audio or
/// recognizer remains active without a visible Ada route.
class _SuspendedAdaCall {
  const _SuspendedAdaCall({
    required this.ui,
    required this.language,
    required this.rate,
    required this.replies,
    required this.error,
    required this.retry,
    required this.deferredAnswer,
    required this.pending,
    required this.pendingText,
    required this.pendingGeneration,
    required this.liveReply,
  });

  final AdaCallUiState ui;
  final String language;
  final double rate;
  final List<AiMessage> replies;
  final String? error;
  final String? retry;
  final String? deferredAnswer;
  final Future<String>? pending;
  final String? pendingText;
  final int? pendingGeneration;
  final AdaLiveReply? liveReply;
}

_SuspendedAdaCall? _suspendedAdaCall;
Timer? _suspendedAdaExpiry;

class _AiChatBody extends StatefulWidget {
  const _AiChatBody({super.key});

  @override
  State<_AiChatBody> createState() => _AiChatBodyState();
}

// A reversed list normally holds its offset from the latest bubble. When
// deleting at the opposite end, preserve the reader's distance from the
// *oldest* row as the extent contracts, before painting each frame.
class _HistoryAnchorPhysics extends ScrollPhysics {
  const _HistoryAnchorPhysics(this.deleting, {super.parent});
  final bool Function() deleting;

  @override
  _HistoryAnchorPhysics applyTo(ScrollPhysics? ancestor) =>
      _HistoryAnchorPhysics(deleting, parent: buildParent(ancestor));

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    if (deleting() && !isScrolling && velocity == 0 &&
        // Old metrics can still describe the oldest row after the reader
        // has moved. Never pull a new reading position back to that edge.
        (oldPosition.pixels - newPosition.pixels).abs() < 1 &&
        oldPosition.extentAfter < 1 && oldPosition.extentBefore > 0 &&
        !oldPosition.outOfRange &&
        oldPosition.viewportDimension == newPosition.viewportDimension &&
        newPosition.maxScrollExtent.isFinite &&
        newPosition.maxScrollExtent < oldPosition.maxScrollExtent) {
      return newPosition.maxScrollExtent;
    }
    return super.adjustPositionForNewDimensions(
      oldPosition: oldPosition, newPosition: newPosition,
      isScrolling: isScrolling, velocity: velocity,
    );
  }
}

class _AiChatBodyState extends State<_AiChatBody>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  static const _historyKey = 'ai_chat_history';
  static const _pinsKey = AdaTurns.pinsKey;
  static const int _maxPins = 10;

  final _inputCtrl = WideDashController();
  final _inputEmpty = ValueNotifier<bool>(true);
  final _inputFocus = FocusNode();
  final _scrollCtrl = ScrollController();

  /// Записи истории идут СТРОГО по очереди. Без очереди две параллельные
  /// записи (отправка и очистка) завершались в произвольном порядке, и
  /// последней на диск могла лечь старая: после «Очистить чат» и
  /// перезапуска тексты возвращались.
  Future<void> _historyWriteChain = Future<void>.value();
  final List<AiMessage> _messages = [];
  String? _historySnapshot;

  /// Поколение истории: очистка чата увеличивает его, и чтение/дописывание,
  /// начатые ДО очистки, уже не имеют права вернуть старые сообщения.
  int _historyEpoch = 0;
  // Закреплённые сообщения Ады: живут отдельно от чата и НЕ стираются
  // вместе с ним — только ручным откреплением.
  final List<AiMessage> _pinned = [];
  String? _pinsSnapshot;
  // Сообщения, отмеченные сердечком (лайк). Живут отдельно от чата,
  // переживают очистку и перезапуск приложения.
  final Set<String> _liked = {};
  bool _busy = false;
  bool _preparingSend = false;
  // ── Голосовой звонок Аде ──────────────────────────────────────────────
  // Состояние звонка живёт в ValueNotifier: частичные результаты речи
  // приходят несколько раз в секунду, и setState всего чата на каждый
  // символ дёргал бы ленту сообщений. Перерисовывается только оверлей.
  final ValueNotifier<AdaCallUiState> _callUi = ValueNotifier<AdaCallUiState>(
    const AdaCallUiState(),
  );
  bool _callActive = false;
  bool _callMuted = false;
  int _callSession = 0;
  int _callListenAttempt = 0;
  bool _callToneReady = false;
  Timer? _toneCheck;
  Future<void> _checkTone() async {
    _toneCheck?.cancel();
    final ready = await AdaVoiceService.instance.callToneReady();
    if (!mounted) return;
    if (_callToneReady != ready) setState(() => _callToneReady = ready);
    if (!ready && _callAppVisible) {
      _toneCheck = Timer(const Duration(seconds: 2), _checkTone);
    }
  }

  bool _callAwaitingTts = false;
  final _callQueuedSpeech = <String>[];
  String? _playingChunk;
  bool _chunkStarted = false;
  bool _chunkRetried = false;
  bool _chunkRetryWaiting = false;
  bool _retryPlayback = false;
  AdaLiveReply? _callLiveReply;
  bool _callPreferFullAnswer = false;
  bool _callHadStreamedAudio = false;
  bool _callNativeCapture = false;
  bool _callContinuousSpeech = false;
  bool _callVoiceBargeArmed = false;
  String? _callBargeFinal;
  int _callSpeechSerial = 0;
  String? _callRetryText;
  bool _callSuspended = false;
  bool _callAcceptsRecognizerEvents = false;
  bool _callInterrupting = false;
  bool _callRouteVisible = true;
  bool _callAppVisible = true;
  bool _callAppDetached = false;
  bool _callBackgroundReady = false;
  bool _openingDeferred = false;
  static int _nextCallOpening = 0;
  bool _callOpeningPending = false;
  bool _callCheckInAvailable = false;
  bool _callInitiativeSpeaking = false;
  Timer? _callInitiativeTimer;
  String? _callSuspendedError;
  String? _callDeferredAnswer;
  Future<String>? _callPendingAnswer;
  String? _callPendingText;
  int? _callPendingGeneration;
  final List<AiMessage> _callReplies = [];
  double _callSpeechRate = 0.92;
  Timer? _callRestartTimer;
  Timer? _callHeardCommit;
  Timer? _callTtsGuard;
  Timer? _callLimitTimer;
  Timer? _callResumeLabelTimer;
  int _callErrorStreak = 0;
  StreamSubscription<AdaSpeechEvent>? _voiceSub;
  // Своя клавиатура в чате: её можно свернуть ручкой и вернуть тапом по
  // полоске. По умолчанию открыта — как обычная системная при входе в чат.
  bool _keyboardOpen = false;
  bool _error = false;
  // Повтор с плашки: плашка остаётся на месте (только кнопка становится
  // спиннером), иначе при нажатии «обновить» лента прыгала вверх — плашка
  // исчезала на мгновение и лэйаут пересобирался.
  bool _retrying = false;
  String _errorMsg = '';
  bool _storageErrorShown = false;
  // Веб-поиск: значок перед быстрыми чипами плавно включает режим,
  // при котором Ада реально ищет в интернете (DuckDuckGo + Wikipedia).
  bool _webSearch = false;
  // Контекст экрана: Ада «видит» текст активного окна другого
  // приложения (мессенджер и т.п.) и может подсказать ответ собеседнику.
  // Работает только при выданном разрешении «Специальные возможности».
  // Плавная передача эстафеты «печатает…» → ответ: индикатор сначала
  // гаснет, и только потом ответ всплывает — без резкого щелчка.
  bool _typingFade = false;

  /// Метки «только что добавлено»: пузырь въезжает плавно ровно один раз.
  /// Раньше анимацию включал индекс («последние три сообщения»), и когда
  /// награды или стрик приходили пачкой, часть появлялась без анимации —
  /// рывком. Теперь признак ставится тому сообщению, которое реально
  /// добавили, и снимается сам при перестройке.
  final Set<int> _freshTs = <int>{};

  /// Последняя выданная метка. Награды и стрик добавляются в одном кадре,
  /// и DateTime.now() отдавал им ОДИН ts — ключ пузыря совпадал, элементы
  /// переиспользовались, и появление читалось как дёрганье.
  int _lastTs = 0;

  /// Уникальная монотонная метка времени для нового сообщения.
  int _nextTs() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _lastTs = now > _lastTs ? now : _lastTs + 1;
    return _lastTs;
  }

  /// Подтянуть счётчик к уже загруженной истории, чтобы новые метки не
  /// совпали со старыми.
  void _seedLastTs() {
    for (final m in _messages) {
      final ts = m.ts;
      if (ts != null && ts > _lastTs) _lastTs = ts;
    }
  }

  /// Добавить сообщение и пометить его как новое (плавный вход).
  void _pushMessage(AiMessage m, {bool animate = true}) {
    // Ответ Ады подписываем моделью, которая его принесла: подпись живёт под
    // самим пузырём, а не общей строкой в конце чата.
    if (!m.isUser && !m.isCallSummary && (m.model ?? '').trim().isEmpty) {
      // Берём СВЕЖУЮ метку сервиса, а не показываемую плашку: та
      // публикуется с задержкой, и ответ успевал лечь в ленту без модели.
      final label = AiGuideService.lastUsedModel.trim().isNotEmpty
          ? AiGuideService.lastUsedModel.trim()
          : _modelLabel.trim();
      if (label.isNotEmpty) {
        m = AiMessage(
          isUser: false,
          text: m.text,
          ts: m.ts,
          model: label,
          replyTo: m.replyTo,
          notice: m.notice,
        );
      }
    }
    _messages.add(m);
    if (!animate) return;
    final ts = m.ts;
    if (ts == null) return;
    if (_freshTs.length > 240) _freshTs.clear();
    _freshTs.add(ts);
  }

  /// История прочитана: до этого пустую подсказку не показываем, иначе
  /// при открытии на кадр мелькал «пустой Ада».
  bool _historyLoaded = false;

  /// Последняя прочитанная история — общий кэш для ВСЕХ открытий чата.
  /// Без него каждый вход в раздел создавал пустую ленту и ждал разбора
  /// файла: окно уже въехало, а сообщения «доезжали» после — читалось как
  /// «мигает с пустого Ады и проходит путь до этого». С кэшем повторное
  /// открытие сразу рисует историю в первом кадре.
  static List<AiMessage>? _historyCache;
  // Editing or sending replaces the list and invalidates the association.
  static final _diskSnapshots = Expando<String>();
  String _lang = 'en';
  String _callLanguage = 'ru';
  int _quotaLeft = 0;
  String _modelLabel = '';

  /// В шапке — только имя провайдера. Живого статуса «отвечает…» нет:
  /// он скакал на каждом переборе провайдеров, а порой залипал, когда
  /// пользователь уже ничего не писал.

  // Preview immediately while the double-tap recognizer is deciding.
  // Only the confirmed single tap may actually erase the history.
  late final AnimationController _clearPreview = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 315),
  );
  void _previewClear(PointerUpEvent event) {
    if (_messages.isEmpty || _editingTurn || _callActive || _clearCtrl.isAnimating) return;
    _clearPreview.forward().whenComplete(() {
      if (mounted && !_clearCtrl.isAnimating) _clearPreview.reverse();
    });
  }

  // Плавная очистка чата: список гаснет, потом стирается.
  late final AnimationController _clearCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
  );
  // Троеточие тикает ТОЛЬКО пока Ада отвечает (repeat/stop в _send):
  // вечный repeat() гонял кадры даже когда индикатор не виден — на
  // слабых устройствах это постоянный расход CPU/батареи.
  late final AnimationController _dotsCtrl = AnimationController(
    // Прямой vsync, чтобы индикатор не засыпал вместе с фоновым декором.
    // За один цикл надписи волна дважды проходит по точкам.
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  );

  /// Сторож «Сочиняю…»: если значение контроллера не сдвинулось за 400 мс,
  /// пока ответ ещё идёт, дыхание перезапускается. Страховка на случай,
  /// что тикер всё же уснул (смена видимости, пауза кадров).
  Timer? _dotsWatch;
  double _dotsSeen = 0;

  void _guardDots() {
    _dotsWatch?.cancel();
    _dotsSeen = _dotsCtrl.value;
    _dotsWatch = Timer.periodic(const Duration(milliseconds: 400), (t) {
      if (!mounted || !_busy) {
        t.cancel();
        _dotsWatch = null;
        return;
      }
      if (_dotsCtrl.value == _dotsSeen) {
        _dotsCtrl
          ..stop()
          ..repeat();
      }
      _dotsSeen = _dotsCtrl.value;
    });
  }

  // Плавное выделение поля ввода при фокусе: обводка мягко разгорается
  // (цвет primary) при тапе и гаснет обратно при снятии фокуса. Раньше
  // переключалась мгновенно — @@@@@@ просто «щёлкала».
  late final AnimationController _focusAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );

  @override
  void initState() {
    super.initState();
    unawaited(AiGuideService.loadAdaStreak());
    unawaited(_checkTone());
    final lastModel = AiGuideService.lastUsedModel;
    if (lastModel.isNotEmpty) {
      _modelLabel = lastModel;
    }
    // История и закреплённые читаются ПОСЛЕ въезда окна (см.
    // _startPostTransitionWork): разбор большого JSON на каждый кадр
    // анимации открытия и был тем «лагающим входом» — выход шёл плавно,
    // потому что читать уже было нечего.
    _loadLiked();
    _busy = AdaTurns.busy;
    if (_busy && !MotionPrefs.shouldReduceMotion) _dotsCtrl.repeat();
    AdaTurns.active.addListener(_followRequest);
    // Кэш истории — сразу в первом кадре (см. _historyCache). Если кэша
    // ещё нет (первый вход за запуск), читаем файл прямо сейчас, а не
    // после въезда окна: к концу анимации лента уже на месте.
    final cached = _historyCache;
    if (cached != null) {
      _messages
        ..clear()
        ..addAll(cached);
      _seedLastTs();
      _historySnapshot = _diskSnapshots[cached] ?? jsonEncode(cached);
      _historyLoaded = true;
    } else {
      _loadHistory();
    }
    // Открытый чат слушает доставку и перечитывает историю — отчёт
    // появляется в ленте в момент доставки, без переоткрытия.
    AiGuideService.adaReportTick.addListener(_onAdaReportTick);
    _scrollCtrl.addListener(_flushReports);
    _scrollCtrl.addListener(_compactTail);
    // При фокусе сохраняем текущую позицию чтения: прокрутка одновременно
    // с движением клавиатуры давала заметный скачок ленты.
    _inputFocus.addListener(_onInputFocus);
    _inputCtrl.addListener(_updateInputEmpty);
    // Голосовой звонок: нативные события распознавания и TTS.
    _voiceSub = AdaVoiceService.instance.events.listen(_onSpeechEvent);
    AdaVoiceService.instance.level.addListener(_onCallInitiativeMicLevel);
    aiLockScreenVisible.addListener(_syncCallAvailability);
    // Модель могла смениться в мини-окошке (отдельный движок) — тик
    // приходит по мосту, перечитываем лейбл.
    AiGuideService.modelLabelTick.addListener(_onModelLabelTick);
    // Веб-поиск: запоминаем, был ли он включён — переживает перезапуск.
    try {
      _webSearch = globalPrefs.getBool('ai_web_search') ?? false;
    } catch (_) {}
    // Следим за возвратом из системных настроек: если пользователь выдал
    // разрешение «Спец. возможности» — значок включится сам; если отозвал
    // — сам выключится (не должен оставаться «включённым» без разрешения).
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _callAppVisible =
        lifecycle != AppLifecycleState.hidden &&
        lifecycle != AppLifecycleState.paused &&
        lifecycle != AppLifecycleState.detached;
    _restoreSuspendedCall();
  }

  Animation<double>? _chatRouteAnimation;
  bool _deferredInitStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _callRouteVisible = ModalRoute.isCurrentOf(context) ?? true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncCallAvailability();
    });
    final animation = ModalRoute.of(context)?.animation;
    if (identical(animation, _chatRouteAnimation)) return;
    _chatRouteAnimation?.removeStatusListener(_onChatRouteStatus);
    _chatRouteAnimation = animation;
    animation?.addStatusListener(_onChatRouteStatus);
    if (animation?.status == AnimationStatus.completed) {
      _startPostTransitionWork();
    }
  }

  void _onChatRouteStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _startPostTransitionWork();
    } else if (status == AnimationStatus.reverse ||
        status == AnimationStatus.dismissed) {
      _syncTimer?.cancel();
      _syncTimer = null;
    }
  }

  void _startPostTransitionWork() {
    if (_deferredInitStarted || !mounted) return;
    _deferredInitStarted = true;
    // Кэш даёт мгновенный первый кадр, но диск — источник правды: второй
    // движок (мини-окно) мог дописать или очистить историю, пока чат был
    // закрыт. Без этого перечитывания при повторном открытии показывалась
    // устаревшая копия — «история то исчезает, то появляется».
    _loadHistory();
    _refreshScreenPerm();
    // Остальное — на спокойном кадре. Раньше десяток setState (награды,
    // стрик, квота, модель, нудж) прилетал ровно в момент, когда лист
    // доехал, и вход в чат читался дёрганым: содержимое перестраивалось
    // поверх только что отрисованного окна.
    Future.delayed(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      _loadPins();
      _ensureReports();
      unawaited(AiGuideService.maybeDeliverAdaNudge('system'));
      SettingsService.loadLanguageCode()
          .then((language) {
            if (!mounted) return;
            if (_lang != language) setState(() => _lang = language);
            _claimRewards();
          })
          .catchError((_) {});
      AiGuideService.hfRemainingToday()
          .then((remaining) {
            if (mounted && remaining != _quotaLeft) {
              setState(() => _quotaLeft = remaining);
            }
          })
          .catchError((_) {});
      AiGuideService.currentModelLabel()
          .then((label) {
            if (mounted && label.isNotEmpty && label != _modelLabel) {
              setState(() => _modelLabel = label);
            }
          })
          .catchError((_) {});
      _startSyncPolling();
    });
  }

  void _startSyncPolling() {
    if (_syncTimer != null ||
        !_callAppVisible ||
        _chatRouteAnimation?.status != AnimationStatus.completed) {
      return;
    }
    _syncTick();
    _syncTimer = Timer.periodic(
      const Duration(milliseconds: 700),
      (_) => _syncTick(),
    );
  }

  Future<void> _refreshScreenPerm() async {}

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Inactive also covers the mic permission prompt. Once Android has
    // promoted the call service, Home no longer suspends the microphone.
    if (state == AppLifecycleState.inactive) {
      _cancelCallInitiative();
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _callAppVisible = false;
      _syncTimer?.cancel();
      _syncTimer = null;
      _toneCheck?.cancel();
      _callOpeningPending = false;
      _cancelCallInitiative();
      _callAppDetached = state == AppLifecycleState.detached;
      if (_callInitiativeSpeaking &&
          _callBackgroundReady &&
          !_callAppDetached) {
        unawaited(_interruptCallSpeech());
      }
      if (_callAppDetached && _callActive) _stopCallBackground();
      _syncCallAvailability();
    } else if (state == AppLifecycleState.resumed) {
      _callAppDetached = false;
      _callAppVisible = true;
      if (_deferredInitStarted) _startSyncPolling();
      unawaited(_checkTone());
      _syncCallAvailability();
      _armCallInitiative();
      _refreshScreenPerm();
    }
  }

  /// Догоняет пропущенный отчёт Ады (если время наступило) и подхватывает
  /// его в ленту. В фоне: история уже на экране, сообщение появится
  /// плавно, когда ИИ допишет.
  Future<void> _ensureReports() async {
    try {
      // Успешная запись уже уведомляет _onAdaReportTick.
      await AiGuideService.maybeDeliverAdaReports('');
    } catch (error, stackTrace) {
      _reportStorageFailure(error, stackTrace);
    }
  }

  void _reportStorageFailure(Object error, StackTrace stackTrace) {
    debugPrint('Ada chat history operation failed: $error\n$stackTrace');
    if (!mounted || _storageErrorShown) return;
    _storageErrorShown = true;
    showBeautifulSnackBar(
      context,
      message: Translations.t(
        'dataStorageError',
        context,
        'Local data could not be read or saved. Existing files were not changed.',
      ),
      icon: Icons.warning_amber_rounded,
      iconColor: Colors.redAccent,
      duration: const Duration(seconds: 6),
      groupKey: 'ada-history-storage',
    );
  }

  void _updateInputEmpty() {
    _inputEmpty.value = _inputCtrl.text.isEmpty;
    if (_preparingSend &&
        _departingDraft != null &&
        _inputCtrl.text.isNotEmpty &&
        _inputCtrl.text != _departingDraft) {
      setState(() => _departingDraft = null);
    }
  }

  /// Вставка символа своей клавиатурой в позицию каретки — с заменой
  /// выделенного фрагмента. Системный IME для этого не нужен.
  String? _pendingTemplate;

  void _insertChar(String ch) {
    final t = _inputCtrl.text;
    final sel = _inputCtrl.selection;
    if (_pendingTemplate == t && sel.isCollapsed && sel.end == t.length &&
        RegExp(r'^[а-яёА-ЯЁa-zA-Z0-9]').hasMatch(ch)) {
      ch = ' $ch';
    }
    _pendingTemplate = null;
    if (t.length - (sel.isValid ? sel.end - sel.start : 0) + ch.length >
        13000) {
      return;
    }
    if (sel.isValid && sel.start >= 0 && sel.end >= sel.start) {
      final newText = t.replaceRange(sel.start, sel.end, ch);
      _inputCtrl.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: sel.start + ch.length),
      );
    } else {
      _inputCtrl.value = TextEditingValue(
        text: t + ch,
        selection: TextSelection.collapsed(offset: t.length + ch.length),
      );
    }
  }

  void _backspace() {
    final t = _inputCtrl.text;
    if (t.isEmpty) return;
    final sel = _inputCtrl.selection;
    if (sel.isValid && sel.start >= 0 && sel.end > sel.start) {
      _inputCtrl.value = TextEditingValue(
        text: t.replaceRange(sel.start, sel.end, ''),
        selection: TextSelection.collapsed(offset: sel.start),
      );
    } else {
      final end = sel.isValid ? sel.start : t.length;
      if (end == 0) return;
      final start = end - t.substring(0, end).characters.last.length;
      _inputCtrl.value = TextEditingValue(
        text: t.replaceRange(start, end, ''),
        selection: TextSelection.collapsed(offset: start),
      );
    }
  }

  void _space() => _insertChar(' ');

  /// Системный «назад»/свайп: если открыта клавиатура Ады — убираем
  /// только её и говорим листу «не закрывайся». Возвращает true, если
  /// событие забрали себе.
  bool get hasKeyboardForBack =>
      adaBackStepFor(
        keyboardOpen: _keyboardOpen,
        inputFocused: _inputFocus.hasFocus,
      ) ==
      AdaBackStep.hideKeyboard;

  bool hideKeyboardForBack() {
    if (!hasKeyboardForBack) return false;
    _inputFocus.unfocus();
    _collapseKeyboard();
    return true;
  }

  void _collapseKeyboard() {
    if (!_keyboardOpen) return;
    Haptics.light();
    setState(() => _keyboardOpen = false);
  }

  void _expandKeyboard() {
    Haptics.light();
    if (!_keyboardOpen) {
      setState(() => _keyboardOpen = true);
    }
    _focusInputSoon();
  }

  /// Фокус — после кадра, в котором панель уже построена, и с парой повторов:
  /// если поле в этом кадре ещё перестраивалось, `requestFocus` терялся и
  /// клавиатура открывалась только со второго тапа.
  void _focusInputSoon([int attempt = 0]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_keyboardOpen || _inputFocus.hasFocus) return;
      _inputFocus.requestFocus();
      if (!_inputFocus.hasFocus && attempt < 2) _focusInputSoon(attempt + 1);
    });
  }

  void _onInputFocus() {
    // Плавная обводка поля ввода: разгорается при фокусе, гаснет при
    // снятии (тап по пузырю сообщения и т.п.).
    if (_inputFocus.hasFocus) {
      _focusAnim.forward();
    } else {
      _focusAnim.reverse();
    }
    // Keep the current reading position; jumping to the newest message on
    // focus competes with the keyboard's own movement.
  }

  bool _pendingReport = false;

  void _onAdaReportTick() {
    _pendingReport = true;
    _flushReports();
  }

  void _flushReports() {
    if (!_pendingReport || !mounted || _editingTurn || _ownsRequest) return;
    // В обратной ленте вставка под видимым участком сдвигает весь текст.
    // Отчёт уже сохранён на диске и войдёт, когда читатель вернётся вниз.
    if (_scrollCtrl.hasClients && _scrollCtrl.offset > 1) return;
    _pendingReport = false;
    unawaited(_loadHistory(fromReport: true));
  }

  void _onModelLabelTick() {
    _refreshModelLabel();
  }

  Timer? _syncTimer;
  int _lastSyncAvatar = -1;
  int? _syncRevision;
  String _lastSyncModel = '';

  /// Опрос файла синхронизации: применяет смену аватарки/модели из
  /// мини-окошка (отдельный движок пишет в тот же файл).
  bool _syncReading = false;
  Future<void> _syncTick() async {
    if (_syncReading) return;
    _syncReading = true;
    try {
      final s = await readAdaSyncState();
      if (s.isEmpty) return;
      final revision = s['historyRev'];
      if (revision is int && revision != _syncRevision) {
        _syncRevision = revision;
        _onAdaReportTick();
      }
      final av = s['avatar'];
      if (av is int && av >= 0 && av != _lastSyncAvatar) {
        _lastSyncAvatar = av;
        if (av != adaAvatarVariant.value) setAdaAvatarVariant(av);
      }
      final m = s['model'];
      if (m is String && m.isNotEmpty && m != _lastSyncModel) {
        _lastSyncModel = m;
        AiGuideService.recordModelUsed(m);
      }
    } catch (_) {
      // The next poll retries a transient read failure.
    } finally {
      _syncReading = false;
    }
  }

  void _refreshModelLabel() {
    AiGuideService.currentModelLabel()
        .then((m) {
          if (mounted && m.isNotEmpty && m != _modelLabel) {
            setState(() => _modelLabel = m);
          }
        })
        .catchError((_) {});
  }

  void _cycleAvatar() {
    // adaAvatarVariant сам уведомляет все аватарки. Не вызываем setState
    // всего чата: это лишний полный rebuild ленты на слабом телефоне.
    cycleAdaAvatar();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AdaTurns.active.removeListener(_followRequest);
    AiGuideService.adaReportTick.removeListener(_onAdaReportTick);
    AiGuideService.modelLabelTick.removeListener(_onModelLabelTick);
    _chatRouteAnimation?.removeStatusListener(_onChatRouteStatus);
    _toneCheck?.cancel();
    _syncTimer?.cancel();
    _voiceSub?.cancel();
    AdaVoiceService.instance.level.removeListener(_onCallInitiativeMicLevel);
    _cancelCallInitiative();
    aiLockScreenVisible.removeListener(_syncCallAvailability);
    _stashSuspendedCall();
    if (_callActive) _stopCallBackground();
    _callUi.dispose();
    _chatDisposed.complete();
    _deleteClock.dispose();
    _clearPreview.dispose();
    _clearCtrl.dispose();
    _dotsWatch?.cancel();
    _dotsCtrl.dispose();
    _focusAnim.dispose();
    _inputCtrl.dispose();
    _inputEmpty.dispose();
    _inputFocus.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadHistory({bool fromReport = false}) async {
    final epoch = _historyEpoch;
    try {
      final raw = await JsonFile.read(_historyKey);
      if (_historyLoaded && raw == _historySnapshot && raw != null) return;
      if (epoch != _historyEpoch) return;
      if (raw == null || raw.isEmpty) _historySnapshot = raw;
      if (raw != null && raw.isNotEmpty) {
        final clearedAt = await AiGuideService.chatClearedAtFresh();
        // Отсекаем только то, что старше явной очистки чата. При
        // clearedAt == 0 фильтр по метке выбрасывал ВСЕ старые сообщения
        // без ts — человек выходил из чата и возвращался в пустую ленту.
        final parsed = raw.length < 64000
            ? AiChatStore.parse(raw)
            : await compute(AiChatStore.parse, raw, debugLabel: 'Ada history');
        final loaded = parsed
            .where((m) => AiGuideService.visibleInChat(m, clearedAt))
            .toList();
        if (mounted && epoch == _historyEpoch) {
          // НЕ заменяем ленту копией с диска: файл может отставать от
          // экрана (запись ещё в очереди, второй движок писал позже).
          // Замена выкидывала только что отправленные сообщения — человек
          // видел, как они «сами стираются». Объединяем.
          final local = _messages
              .where((m) => AiGuideService.visibleInChat(m, clearedAt))
              .toList();
          if (fromReport && _scrollCtrl.hasClients && _scrollCtrl.offset > 1) {
            _pendingReport = true;
            return;
          }
          if (_editingTurn || (fromReport && _ownsRequest)) {
            _pendingReport = true;
            return;
          }
          final merged = AiChatStore.reconcile(loaded, local, _historySnapshot);
          _historySnapshot = raw;
          if (fromReport || _historyLoaded) {
            final known = {for (final m in local) AiChatStore.identity(m)};
            for (final m in merged.reversed.take(3)) {
              if (m.ts != null && !known.contains(AiChatStore.identity(m))) {
                _freshTs.add(m.ts!);
              }
            }
          }
          setState(() {
            // Лимит истории — держим ПОСЛЕДНИЕ 1000 сообщений, а не стираем
            // ленту целиком. Раньше на тысячном сообщении чат при открытии
            // становился пустым («сам снёсся»), а следующая запись
            // возвращала часть сообщений с диска («воскрес»).
            _messages
              ..clear()
              ..addAll(
                merged.length > 1000
                    ? merged.sublist(merged.length - 1000)
                    : merged,
              );
            // Всё, что было загружено при открытии, НЕ анимирует вход —
            // только сообщения, добавленные после (см. animate ниже).
            // Подтягиваем счётчик меток к объединённой ленте: иначе
            // новое сообщение получит ts, уже занятый сообщением из
            // другого движка, ключ пузыря совпадёт и вход не анимируется.
            _seedLastTs();
          });
          // История была длиннее лимита: подрезаем файл до хвоста.
          if (merged.length > 1000) _saveHistory();
          // reverse:true уже открывается внизу. Повторное чтение не скроллит.
        }
      }
    } catch (error, stackTrace) {
      _reportStorageFailure(error, stackTrace);
    }
    if (!mounted || epoch != _historyEpoch) return;
    _historyCache = List<AiMessage>.of(_messages);
    _diskSnapshots[_historyCache!] = _historySnapshot;
    if (!_historyLoaded) setState(() => _historyLoaded = true);
  }

  Future<void> _saveHistory() {
    // Кэш повторного открытия обновляем тем же кадром: иначе после
    // закрытия чат показывал историю на момент прошлой загрузки, а не
    // только что отправленные сообщения.
    _historyCache = List<AiMessage>.of(_messages);
    // Снимок делаем СРАЗУ: к моменту записи список уже может быть очищен.
    final snapshot = _historySnapshot;
    final gen = adaChatGeneration;
    final next = _historyWriteChain.then((_) async {
      try {
        final saved = await AiChatStore.persist(_messages, snapshot);
        _historySnapshot = saved.snapshot;
        _storageErrorShown = false;
        _adoptSavedHistory(saved.messages, gen);
      } catch (error, stackTrace) {
        _reportStorageFailure(error, stackTrace);
      }
    });
    _historyWriteChain = next;
    return next;
  }

  /// Принять слияние, которое вернул диск.
  ///
  /// Второй движок (мини-окно или оверлей) пишет ту же историю, и слияние
  /// возвращает сообщения, которых ещё нет в памяти. Если их не принять,
  /// следующая запись считает их удалёнными и стирает — чат после
  /// перезахода оказывался пустым.
  void _adoptSavedHistory(List<AiMessage> saved, int gen) {
    if (saved.isEmpty || !mounted || gen != adaChatGeneration) return;
    final known = {for (final m in _messages) AiChatStore.identity(m)};
    if (saved.every((m) => known.contains(AiChatStore.identity(m)))) return;
    final clearedAt = AiGuideService.chatClearedAt();
    final visible = saved
        .where((m) => AiGuideService.visibleInChat(m, clearedAt))
        .toList();
    final merged = AiChatStore.adopt(_messages, visible);
    setState(() {
      _messages
        ..clear()
        ..addAll(merged);
      _seedLastTs();
    });
    _historyCache = List<AiMessage>.of(_messages);
    // Saving/merging history must not interrupt a scroll in progress.
  }

  Future<void> _loadPins() async {
    try {
      final raw = await JsonFile.read(_pinsKey);
      _pinsSnapshot = raw;
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List;
        final loaded = list
            .map((e) => AiMessage.fromJson(e as Map<String, dynamic>))
            .toList();
        if (mounted) {
          setState(() {
            _pinned
              ..clear()
              ..addAll(loaded.take(_maxPins));
          });
        }
      }
    } catch (error, stackTrace) {
      _reportStorageFailure(error, stackTrace);
    }
  }

  Future<void> _savePins() async {
    try {
      final value = jsonEncode(_pinned.map((m) => m.toJson()).toList());
      final resolved = await JsonFile.writeWithSnapshotRetrying(
        _pinsKey,
        value,
        _pinsSnapshot,
      );
      if (resolved == value) _pinsSnapshot = resolved;
      _storageErrorShown = false;
    } catch (error, stackTrace) {
      _reportStorageFailure(error, stackTrace);
    }
  }

  /// Ключ сообщения для лайков/закрепления — текст+автор (сообщения в чате
  /// неизменны, так что совпадений между разными сообщениями нет).
  String _msgKey(AiMessage m) => '${m.text.hashCode}_${m.isUser}';

  /// Лайки переживают перезапуск (хранятся отдельно key => ключ сообщения).
  void _loadLiked() {
    final raw = globalPrefs.getStringList('ai_liked_messages');
    if (raw != null) {
      _liked
        ..clear()
        ..addAll(raw);
    }
  }

  void _saveLiked() {
    globalPrefs.setStringList('ai_liked_messages', _liked.toList());
  }

  /// Сердечко на сообщении Ады: пустое ↔ залитое, плавно и навсегда.
  void _toggleLike(AiMessage m) {
    final k = _msgKey(m);
    final unliking = _liked.contains(k);
    setState(() {
      if (unliking) {
        _liked.remove(k);
      } else {
        _liked.add(k);
      }
    });
    _saveLiked();
    // Лайк — это «говори со мной в этом тоне»: ответ попадает в системный
    // промпт как образец голоса Ады. Снятый лайк убирает образец обратно,
    // чтобы Ада вернулась к обычной манере.
    if (!m.isUser) {
      if (unliking) {
        AiGuideService.forgetLikedPattern(m.text);
      } else {
        AiGuideService.rememberLikedPattern(m.text);
      }
    }
    Haptics.select();
  }

  bool _isPinned(AiMessage m) =>
      _pinned.any((p) => AiChatStore.identity(p) == AiChatStore.identity(m));

  /// Копировать сообщение Ады — всегда доступно кнопкой на пузыре, даже если
  /// системный тулбар выделения не появился.
  Future<void> _copyMessage(AiMessage m) async {
    await Clipboard.setData(ClipboardData(text: m.displayText));
    if (!mounted) return;
    showBeautifulSnackBar(
      context,
      message: Translations.t('copied', context, 'Скопировано'),
      icon: Icons.copy,
      iconColor: Colors.lightBlueAccent,
      groupKey: 'ada_copy',
    );
  }

  /// Зажать сообщение Ады — закрепить (плавно уезжает вверх, до 10 штук).
  /// Повторное зажатие открепляет.
  void _togglePin(AiMessage m) {
    if (m.isUser) return;
    var limitHit = false;
    setState(() {
      final idx = _pinned.indexWhere(
        (p) => AiChatStore.identity(p) == AiChatStore.identity(m),
      );
      if (idx >= 0) {
        _pinned.removeAt(idx);
      } else if (_pinned.length < _maxPins) {
        _pinned.add(m);
      } else {
        limitHit = true;
      }
    });
    _savePins();
    if (limitHit) {
      // Лимит 10: ничего не стираем, просто мягко подсказываем.
      showBeautifulSnackBar(
        context,
        message: Translations.t(
          'pinLimit',
          context,
          'You can pin up to 10 messages',
        ),
        icon: Icons.push_pin_outlined,
        iconColor: Theme.of(context).colorScheme.primary,
        groupKey: 'ada_pin_limit',
      );
      Haptics.select();
    }
  }

  void _scrollToBottom({bool animate = true}) {
    // Лента с reverse:true — индекс 0 это низ чата, открытие сразу
    // показывает последнее сообщение БЕЗ итеративных прыжков (раньше
    // цикл сходимости из 14 jumpTo дёргал layout и «лагал» появление).
    // Новые сообщения появляются у низа автоматически; animate — плавный
    // возврат к низу, если пользователь листал историю вверх.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients || _preparingSend) return;
      if (animate) {
        unawaited(_glideToComposerBeforeSend());
      } else if (_scrollCtrl.offset > 0) {
        _scrollCtrl.jumpTo(0);
      }
    });
  }

  String? _departingDraft;

  Future<void> _leaveComposer() async {
    final original = _inputCtrl.text;
    _departingDraft = original;
    // Keep the viewport fixed while gliding from an older message.
    if (!_scrollCtrl.hasClients || _scrollCtrl.offset <= 1) {
      _keyboardOpen = false;
      if (_inputFocus.hasFocus) _inputFocus.unfocus();
    }
    final movement = _glideToComposerBeforeSend();
    if (original.isNotEmpty &&
        !MotionPrefs.shouldReduceMotion &&
        !MediaQuery.disableAnimationsOf(context)) {
      await Future<void>.delayed(const Duration(milliseconds: 195));
    }
    // Clearing a multiline editor changes the list viewport. Hold its
    // measured height until the scroll reaches the newest message.
    await movement;
    if (mounted && _inputCtrl.text == original) _inputCtrl.clear();
  }

  Future<void> _glideToComposerBeforeSend() async {
    if (!_scrollCtrl.hasClients || _scrollCtrl.offset <= 1) return;
    if (MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context)) {
      _scrollCtrl.jumpTo(0);
      return;
    }
    // A reversed list shifts the old rows when new rows are inserted at
    // index zero. Move first, with the old rows and keyboard still in place;
    // then add the message and close the keyboard at the anchored bottom.
    final distance = _scrollCtrl.offset;
    final duration = Duration(
      milliseconds:
          (274 + 4.1 * math.sqrt(distance) + .060 * math.max(0, distance - 900))
              .clamp(320, 1850)
              .round(),
    );
    await _scrollCtrl.animateTo(
      0,
      duration: duration,
      curve: Curves.easeInOutSine,
    );
  }

  String _friendlyAiError(Object error) {
    final raw = error.toString().toLowerCase();
    if (raw.contains('timeout') || raw.contains('timed out')) {
      return Translations.t(
        'aiErrorTimeout',
        context,
        'Ада не успела получить ответ. Попробуй ещё раз через мгновение.',
      );
    }
    if (raw.contains('429') || raw.contains('rate')) {
      return Translations.t(
        'aiErrorBusy',
        context,
        'Ада сейчас занята — я уже попробую другой бесплатный канал.',
      );
    }
    // Один упавший канал — ещё не «все недоступны»: раньше строка
    // `unavailable` от любого провайдера показывала плашку про все
    // бесплатные каналы и пугала даже при рабочем ключе.
    if (raw.contains('все провайдеры') ||
        raw.contains('all providers') ||
        raw.contains('all configured')) {
      return Translations.t(
        'aiErrorAllDown',
        context,
        'Все бесплатные каналы сейчас недоступны. Проверь интернет — '
            'или вставь свой ключ Poolside в настройках, и нажми «обновить».',
      );
    }
    return Translations.t(
      'aiErrorDisconnected',
      context,
      'Связь с Адой прервалась. Нажми обновить — я попробую снова.',
    );
  }

  /// Отправляет сообщение. [text] — если null, берём из поля ввода.
  /// Мелкий круглый значок веб-поиска: листается вместе с таблетками
  /// (вставлен первым элементом в горизонтальный список), включается и
  /// выключается плавно — заливается фирменным цветом, появляется
  /// свечение, иконка мягко меняется (fade + лёгкий scale БЕЗ перелёта).
  /// Фон свой (нейтральный), НЕ таблетный — значок всегда различим.
  Widget _buildWebSearchToggle(BuildContext context, ThemeData theme) {
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return SmoothTooltip(
      message: Translations.t(
        _webSearch ? 'aiWebSearchOn' : 'aiWebSearch',
        context,
        _webSearch ? 'Web search ON' : 'Web search',
      ),
      waitDuration: const Duration(milliseconds: 300),
      child: PressScale(
        scrollAxis: Axis.horizontal,
        pressDelay: const Duration(milliseconds: 75),
        minTapProgress: .32,
        pressedScale: 0.95,
        enableTilt: true,
        duration: const Duration(milliseconds: 140),
        releaseDuration: const Duration(milliseconds: 220),
        // Растровый слой: переключение перекрашивает только этот кружок,
        // соседние таблетки и фон списка не перерисовываются.
        child: RepaintBoundary(
          child: AnimatedContainer(
            // Переключение как у «Ада видит экран»: перетекают только
            // заливка и кромка. Раньше анимировалась ещё и тень с
            // меняющимся blurRadius — она «раздувалась» за границы кружка,
            // и включение/выключение читалось как дёрганье фона вокруг.
            // 340 мс easeInOutCubic: при быстрых тапах туда-обратно
            // перекраска успевает развернуться в полёте, а не мигает кадром.
            duration: const Duration(milliseconds: 340),
            curve: Curves.easeInOutCubic,
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _webSearch
                  ? cs.primary.withValues(alpha: isDark ? 0.24 : 0.16)
                  : cs.surfaceContainerHigh.withValues(
                      alpha: isDark ? 0.32 : 0.42,
                    ),
              border: Border.all(
                color: _webSearch
                    ? cs.primary.withValues(alpha: 0.85)
                    : cs.outlineVariant.withValues(alpha: isDark ? 0.22 : 0.30),
                width: _webSearch ? 1.5 : 1.0,
              ),
            ),
            child: Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                customBorder: const CircleBorder(),
                splashColor: Colors.white.withValues(alpha: 0.24),
                highlightColor: Colors.white.withValues(alpha: 0.12),
                onTap: () {
                  Haptics.light();
                  setState(() {
                    _webSearch = !_webSearch;
                    try {
                      globalPrefs.setBool('ai_web_search', _webSearch);
                    } catch (_) {}
                  });
                },
                child: Center(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) =>
                        FadeTransition(opacity: animation, child: child),
                    child: Icon(
                      _webSearch ? Icons.travel_explore : Icons.public,
                      key: ValueKey('web_toggle_icon_$_webSearch'),
                      size: 20,
                      color: _webSearch ? cs.primary : cs.onSurfaceVariant,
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

  /// [keepUserBubble] — true при повторной отправке с плашки «ИИ на курорте»:
  /// сообщение уже на экране, дубликат не добавляем.
  Future<void> _send({
    String? text,
    bool keepUserBubble = false,
    int? callSession,
  }) async {
    if (callSession != null) {
      if (callSession == _callSession && text != null) {
        _sendCallTurn(text, keepUserBubble: keepUserBubble);
      }
      return;
    }
    final message = (text ?? _inputCtrl.markdownText).trim();
    if (message.isEmpty ||
        _clearCtrl.isAnimating ||
        _busy ||
        _preparingSend ||
        AdaTurns.busy ||
        _editingTurn) {
      return;
    }
    final gen = adaChatGeneration;
    final retry = keepUserBubble
        ? _messages.lastIndexWhere((m) => m.isUser && m.text == message)
        : -1;
    final question = retry >= 0
        ? _messages[retry]
        : AiMessage(isUser: true, text: message, ts: _nextTs());
    final prior = _messages
        .take(retry >= 0 ? retry : _messages.length)
        .toList();
    _ownsRequest = true;
    setState(() => _preparingSend = true);
    Haptics.light();
    _departingDraft = null;
    final glide = keepUserBubble
        ? null
        : text == null
        ? _leaveComposer()
        : _glideToComposerBeforeSend();
    final ready = _presentQuestion(
      question,
      glide,
      gen,
      keepUserBubble,
      text == null,
    );
    try {
      final result = await AdaTurns.send(
        question: question,
        history: prior,
        language: _lang,
        web: _webSearch,
        screenAware: false,
        replay: keepUserBubble,
        onNotice: (notice) async {
          await ready;
          if (mounted && gen == adaChatGeneration) {
            setState(() => _pushMessage(notice));
          }
        },
      );
      await ready;
      if (gen != adaChatGeneration) return;
      if (!mounted) {
        _historyCache = null;
        return;
      }
      if (result == null) throw StateError('No answer');
      // The reader can scroll away while waiting for the reply. Inserting a
      // new row into the reversed list up there shifts every visible bubble.
      if (_scrollCtrl.hasClients && _scrollCtrl.offset > 1 && !_editingTurn) {
        await _glideToComposerBeforeSend();
        if (!mounted || gen != adaChatGeneration) return;
      }
      setState(() {
        _typingFade = true;
        if (!_messages.any((m) => m.replyTo == question.ts)) {
          _pushMessage(result);
        }
        _seedLastTs();
        if (_messages.length > 1000) {
          _messages.removeRange(0, _messages.length - 1000);
        }
        _error = false;
        _retrying = false;
      });
      _historyCache = List.of(_messages);
      _historySnapshot = jsonEncode(_messages);
      if (!MotionPrefs.shouldReduceMotion) {
        await Future.delayed(adaChatTurnDuration);
      }
      if (!mounted || gen != adaChatGeneration) return;
      AiGuideService.hfRemainingToday().then((n) {
        if (mounted) setState(() => _quotaLeft = n);
      });
      _refreshModelLabel();
    } catch (e) {
      await ready;
      if (!mounted || gen != adaChatGeneration) return;
      setState(() {
        _error = true;
        _errorMsg = _friendlyAiError(e);
        _retrying = false;
      });
    } finally {
      _ownsRequest = false;
      _flushReports();
      if (mounted && gen == adaChatGeneration) {
        _dotsCtrl.stop();
        _dotsWatch?.cancel();
        setState(() {
          _busy = false;
          _preparingSend = false;
          _typingFade = false;
        });
      }
    }
  }

  bool _ownsRequest = false;
  bool _editingTurn = false;
  int? _regenerating;
  final _deleting = <String>{};
  late final _anchorPhysics = _HistoryAnchorPhysics(() => _deleting.isNotEmpty || _retiredSlots > 0);

  // A reverse SliverList loses the layout offset of its first cached row
  // if earlier, unmounted children change index. Keep only zero-size slots
  // until the reader reaches the bottom, never the deleted messages.
  int _retiredSlots = 0;
  void _compactTail() {
    if (_retiredSlots == 0 ||
        !_scrollCtrl.hasClients ||
        _scrollCtrl.offset > 1) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _retiredSlots > 0 &&
          _scrollCtrl.hasClients &&
          _scrollCtrl.offset <= 1) {
        setState(() => _retiredSlots = 0);
      }
    });
  }

  // Every disappearing row, even one first built during a fling, follows
  // the same clock. A timer could remove a half-open row on a slow frame.
  late final _deleteClock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 590),
  );
  late final _deleteVisibility = ReverseAnimation(
    _deleteClock.drive(CurveTween(curve: Curves.easeInOutSine)),
  );

  Future<void> _collapseDeletedRows() async {
    final moving = _scrollCtrl.hasClients
        ? _scrollCtrl.position.isScrollingNotifier
        : null;
    final done = Completer<void>();
    void run() {
      if (!mounted || done.isCompleted) return;
      if (moving?.value ?? false) {
        _deleteClock.stop();
      } else {
        _deleteClock.forward().then((_) {
          if (!done.isCompleted) done.complete();
        });
      }
    }

    moving?.addListener(run);
    try {
      run();
      await Future.any([done.future, _chatDisposed.future]);
    } finally {
      moving?.removeListener(run);
    }
  }

  final _chatDisposed = Completer<void>();

  void _followRequest() {
    if (!mounted ||
        _ownsRequest ||
        _callActive ||
        _editingTurn ||
        _clearCtrl.isAnimating) {
      return;
    }
    setState(() => _busy = AdaTurns.busy);
    if (_busy) {
      if (!MotionPrefs.shouldReduceMotion) _dotsCtrl.repeat();
    } else {
      _dotsCtrl.stop();
      _dotsWatch?.cancel();
      unawaited(_loadHistory(fromReport: true));
    }
  }

  Future<void> _presentQuestion(
    AiMessage row,
    Future<void>? glide,
    int gen,
    bool retry,
    bool collapse,
  ) async {
    if (glide != null) await glide;
    if (!mounted || gen != adaChatGeneration) return;
    collapse = collapse && _inputCtrl.text.isEmpty;
    if (collapse) _inputFocus.unfocus();
    setState(() {
      _preparingSend = false;
      if (collapse) _keyboardOpen = false;
      if (!retry && !_messages.any((m) => m.isUser && m.ts == row.ts)) {
        _pushMessage(row);
      }
      _busy = true;
      _error = false;
    });
    _historyCache = List.of(_messages);
    if (!MotionPrefs.shouldReduceMotion &&
        !MediaQuery.disableAnimationsOf(context)) {
      _dotsCtrl
        ..reset()
        ..repeat();
      _guardDots();
    }
  }

  Future<void> _regenerate(AiMessage previous) async {
    if (_busy ||
        _preparingSend ||
        _editingTurn ||
        AdaTurns.busy ||
        _callActive) {
      return;
    }
    final at = _messages.indexOf(previous);
    if (at < 0 || at != AdaTurns.latestReply(_messages)) return;
    final index = AdaTurns.questionIndex(_messages, at);
    if (index < 0) return;
    final gen = adaChatGeneration;
    setState(() {
      _editingTurn = true;
      _regenerating = previous.ts;
    });
    final reduced =
        MotionPrefs.shouldReduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    if (!reduced) _dotsCtrl.repeat();
    final started = Stopwatch()..start();
    try {
      final replacement = await AdaTurns.send(
        question: _messages[index],
        history: _messages.take(index).toList(),
        language: _lang,
        web: _webSearch,
        replace: previous,
      );
      final remaining = adaChatTurnDuration - started.elapsed;
      if (!reduced && remaining > Duration.zero) {
        await Future<void>.delayed(remaining);
      }
      if (!mounted) {
        _historyCache = null;
        return;
      }
      if (gen != adaChatGeneration || replacement == null) return;
      final target = _messages.indexWhere(
        (m) => AiChatStore.identity(m) == AiChatStore.identity(previous),
      );
      if (target < 0) return;
      setState(() {
        _messages[target] = replacement;
        final pin = _pinned.indexWhere(
          (m) => AiChatStore.identity(m) == AiChatStore.identity(previous),
        );
        if (pin >= 0) {
          _pinned[pin] = replacement;
          unawaited(_savePins());
        }
      });
      _historyCache = List.of(_messages);
      _historySnapshot = jsonEncode(_messages);
    } catch (e) {
      if (mounted && gen == adaChatGeneration) {
        showBeautifulSnackBar(context, message: _friendlyAiError(e));
      }
    } finally {
      if (mounted) {
        setState(() {
          _editingTurn = false;
          _regenerating = null;
          if (!_busy) _dotsCtrl.stop();
        });
        _flushReports();
      }
    }
  }

  Future<void> _deleteLastTwo() async {
    if (_messages.isEmpty || _editingTurn || _clearCtrl.isAnimating || _callActive) return;
    _editingTurn = true;
    _historyEpoch++;
    final pendingQuestion = AdaTurns.active.value;
    if (_busy || _preparingSend || AdaTurns.busy) {
      // A late response must not recreate its deleted question.
      if (_busy && _scrollCtrl.hasClients && _scrollCtrl.offset > 1) {
        _retiredSlots++;
      }
      adaChatGeneration++;
      AdaTurns.invalidate();
      _dotsCtrl.stop();
      _dotsWatch?.cancel();
      setState(() {
        _preparingSend = false;
        _busy = false;
        _typingFade = false;
      });
    }
    final gen = adaChatGeneration;
    try {
      await _historyWriteChain;
      if (gen != adaChatGeneration) return;
      final saved = await AdaTurns.deleteLastTwo(
        pendingQuestion: pendingQuestion,
      );
      if (gen != adaChatGeneration) return;
      _historyCache = List.of(saved.messages);
      if (!mounted) return;
      _historySnapshot = saved.snapshot;
      final removed = saved.removed.map(AiChatStore.identity).toSet();
      _deleteClock.reset();
      setState(() {
        _deleting.addAll(removed);
        _error = false;
        _retrying = false;
      });
      if (removed.isNotEmpty &&
          !MotionPrefs.shouldReduceMotion &&
          !MediaQuery.disableAnimationsOf(context)) {
        await _collapseDeletedRows();
      }
      if (!mounted || gen != adaChatGeneration) return;
      setState(() {
        if (_scrollCtrl.hasClients &&
            _scrollCtrl.offset > 1 &&
            saved.messages.isNotEmpty) {
          _retiredSlots += math.max(
            0,
            _messages.length - saved.messages.length,
          );
        } else {
          _retiredSlots = 0;
        }
        _messages
          ..clear()
          ..addAll(saved.messages);
        _freshTs.removeAll(saved.removed.map((m) => m.ts).whereType<int>());
        _historyLoaded = true;
        _seedLastTs();
      });
    } catch (e, stack) {
      if (mounted) _reportStorageFailure(e, stack);
    } finally {
      _deleting.clear();
      _editingTurn = false;
      _flushReports();
    }
  }

  // ── Голосовой звонок Аде ──────────────────────────────────────────────

  void _syncCallAvailability() {
    if (!_callActive) return;
    if (_callAppDetached ||
        (!_callAppVisible && !_callBackgroundReady) ||
        !_callRouteVisible ||
        aiLockScreenVisible.value) {
      _suspendCall();
      return;
    }
    if (!_callSuspended) return;
    final started = _callUi.value.startedAt;
    if (started != null &&
        DateTime.now().difference(started) >= adaCallMaximumDuration) {
      _endCall();
      return;
    }
    _callSuspended = false;
    unawaited(AdaVoiceService.instance.setCallAudioEngaged(true));
    final error = _callSuspendedError;
    _callSuspendedError = null;
    if (error != null) {
      _setCallError(error);
      return;
    }
    if (_callPendingAnswer != null) {
      _setCallStatus(AdaCallStatus.thinking);
      return;
    }
    if (!_callMuted && _playDeferredCallAnswer()) return;
    _setCallStatus(_callMuted ? AdaCallStatus.muted : AdaCallStatus.connecting);
    if (!_callMuted) _restartListeningSoon();
  }

  void _stopCallBackground() {
    _callBackgroundReady = false;
    unawaited(AdaVoiceService.instance.endBackgroundCall());
  }

  void _suspendCall() {
    if (!_callActive || _callSuspended) return;
    _callSuspended = true;
    _callOpeningPending = false;
    _cancelCallInitiative();
    _resetCallContinuousSpeech();
    _callAcceptsRecognizerEvents = false;
    _callListenAttempt++;
    _callRestartTimer?.cancel();
    _callRestartTimer = null;
    _callHeardCommit?.cancel();
    _callHeardCommit = null;
    _callResumeLabelTimer?.cancel();
    _callResumeLabelTimer = null;
    _callTtsGuard?.cancel();
    _callTtsGuard = null;
    if (_callAwaitingTts && !_callInterrupting && !_callInitiativeSpeaking) {
      final answer = _callUi.value.lastAnswer;
      if (answer.isNotEmpty) _callDeferredAnswer = answer;
    }
    _clearCallReplyAudio();
    _callPreferFullAnswer = true;
    final error = _callUi.value.error;
    if (error.isNotEmpty) _callSuspendedError = error;
    final voice = AdaVoiceService.instance;
    unawaited(voice.setCallAudioEngaged(false));
    unawaited(voice.cancel());
    unawaited(voice.stopSpeaking());
    voice.level.value = 0;
    _callUi.value = _callUi.value.copyWith(
      status: AdaCallStatus.paused,
      partial: '',
      error: '',
      resumingMic: false,
    );
  }

  void _stashSuspendedCall() {
    if (!_callActive) return;
    _suspendCall();
    _callLimitTimer?.cancel();
    _callLimitTimer = null;
    final snapshot = _SuspendedAdaCall(
      ui: _callUi.value,
      language: _callLanguage,
      rate: _callSpeechRate,
      replies: List<AiMessage>.of(_callReplies),
      error: _callSuspendedError,
      retry: _callRetryText,
      deferredAnswer: _callDeferredAnswer,
      pending: _callPendingAnswer,
      pendingText: _callPendingText,
      pendingGeneration: _callPendingGeneration,
      liveReply: _callLiveReply,
    );
    _suspendedAdaCall = snapshot;
    _suspendedAdaExpiry?.cancel();
    _suspendedAdaExpiry = Timer(
      adaCallMaximumDuration -
          DateTime.now().difference(snapshot.ui.startedAt!),
      () {
        if (identical(_suspendedAdaCall, snapshot)) {
          snapshot.liveReply?.cancel();
          _suspendedAdaCall = null;
          _suspendedAdaExpiry = null;
        }
      },
    );
  }

  void _restoreSuspendedCall() {
    final session = _suspendedAdaCall;
    if (session == null) return;
    _suspendedAdaCall = null;
    _suspendedAdaExpiry?.cancel();
    _suspendedAdaExpiry = null;
    _callSession++;
    _callActive = true;
    _callSuspended = true;
    _callMuted = session.ui.muted;
    _callLanguage = session.language;
    _callSpeechRate = session.rate;
    _callReplies.addAll(session.replies);
    _callSuspendedError = session.error;
    _callRetryText = session.retry;
    _callDeferredAnswer = session.deferredAnswer;
    _callUi.value = session.ui;
    _armCallLimit(session.ui.startedAt!);
    final pending = session.pending;
    if (pending != null && session.pendingGeneration == adaChatGeneration) {
      _busy = true;
      _callPendingAnswer = pending;
      _callLiveReply = session.liveReply;
      _callPreferFullAnswer = true;
      _callPendingText = session.pendingText;
      _callPendingGeneration = session.pendingGeneration;
      unawaited(_resolveCallTurn(pending, _callSession, adaChatGeneration));
    } else {
      session.liveReply?.cancel();
    }
  }

  void _armCallLimit(DateTime started) {
    final activeSession = _callSession;
    _callLimitTimer?.cancel();
    _callLimitTimer = Timer(
      adaCallMaximumDuration - DateTime.now().difference(started),
      () {
        if (_callActive && activeSession == _callSession && mounted) {
          _endCall();
        }
      },
    );
  }

  void _sendCallTurn(String raw, {required bool keepUserBubble}) {
    final message = raw.trim();
    if (!_callActive || _callSuspended || message.isEmpty || _busy) return;
    AiMessage? userRow;
    if (!keepUserBubble) {
      final row = AiMessage(isUser: true, text: message, ts: _nextTs());
      userRow = row;
      _callReplies.add(row);
      unawaited(AdaCallHistory.append(row));
    } else {
      final last = _callReplies.lastOrNull;
      if (last != null && last.isUser && last.text == message) userRow = last;
    }
    final now = DateTime.now();
    final history = _callReplies
        .where((m) => !identical(m, userRow) && AdaCallHistory.visible(m, now))
        .toList();
    final lang = _callLanguage;
    final useWebSearch = _webSearch;
    final session = _callSession;
    final generation = adaChatGeneration;
    _callPreferFullAnswer = _callMuted;
    _callHadStreamedAudio = false;
    late final AdaLiveReply liveReply;
    liveReply = AdaLiveReply((chunk) {
      if (!mounted ||
          !_callActive ||
          session != _callSession ||
          generation != adaChatGeneration ||
          _callSuspended ||
          _callPreferFullAnswer ||
          !identical(liveReply, _callLiveReply)) {
        return false;
      }
      if (_callMuted && !_callHadStreamedAudio) {
        _callPreferFullAnswer = true;
        return false;
      }
      final previous = _callHadStreamedAudio ? _callUi.value.lastAnswer : '';
      _callHadStreamedAudio = true;
      _callUi.value = _callUi.value.copyWith(
        lastAnswer: previous.isEmpty ? chunk : '$previous $chunk',
        error: _retryPlayback ? _callUi.value.error : '',
      );
      final wasEmpty = _callQueuedSpeech.isEmpty;
      _callQueuedSpeech.addAll(adaSpeechChunks(chunk));
      if (wasEmpty && _callAwaitingTts && _callQueuedSpeech.isNotEmpty) {
        unawaited(
          AdaVoiceService.instance.prefetch(
            _callQueuedSpeech.first,
            _callSpeechRate,
          ),
        );
      }
      _playNextCallChunk();
      return true;
    });
    _callLiveReply = liveReply;
    Future<String> request() async {
      return AiGuideService.send(
        userText: message,
        history: history,
        languageCode: lang,
        useWebSearch: useWebSearch,
        screenContext: null,
        screenAware: false,
        spokenReply: true,
        shareConversation: true,
        beforeCallTurn: userRow?.ts,
        liveReply: liveReply,
      );
    }

    setState(() => _busy = true);
    Haptics.light();
    final pending = request();
    _callPendingAnswer = pending;
    _callPendingText = message;
    _callPendingGeneration = generation;
    unawaited(_resolveCallTurn(pending, session, generation));
  }

  Future<void> _resolveCallTurn(
    Future<String> pending,
    int session,
    int generation,
  ) async {
    bool belongs() =>
        mounted &&
        _callActive &&
        session == _callSession &&
        identical(pending, _callPendingAnswer);
    try {
      final result = await pending;
      if (!mounted || !belongs()) return;
      if (generation != adaChatGeneration) {
        if (!_callSuspended) _restartListeningSoon();
        return;
      }
      final answer = result.trim().isEmpty
          ? Translations.t(
              'aiEmptyAnswer',
              context,
              'Хм, я не смогла собрать ответ. Попробуй ещё раз!',
            )
          : result;
      final row = AiMessage(isUser: false, text: answer, ts: _nextTs());
      _callReplies.add(row);
      unawaited(AdaCallHistory.append(row));
      if (!_callHadStreamedAudio || _callPreferFullAnswer) {
        _handleCallAnswer(answer);
      } else {
        _callUi.value = _callUi.value.copyWith(lastAnswer: answer);
      }
    } on AdaLiveReplyCancelled {
      // The user interrupted. Do not recover with a second provider or error.
    } catch (error) {
      if (!belongs()) return;
      if (generation != adaChatGeneration) {
        if (!_callSuspended) _restartListeningSoon();
        return;
      }
      _callRetryText = _callPendingText;
      _setCallError(_friendlyAiError(error));
    } finally {
      if (belongs()) {
        _callPendingAnswer = null;
        _callLiveReply = null;
        _callPendingText = null;
        _callPendingGeneration = null;
        setState(() => _busy = false);
        if (!_trySendCallBargeFinal() &&
            !_callSuspended &&
            !_callMuted &&
            !_callAwaitingTts &&
            !_callInterrupting &&
            (_callHadStreamedAudio ||
                _callUi.value.status == AdaCallStatus.thinking)) {
          _playNextCallChunk();
        }
      }
    }
  }

  void _startCall() {
    if (!_callToneReady ||
        _callActive ||
        !_callAppVisible ||
        !_callRouteVisible ||
        aiLockScreenVisible.value) {
      return;
    }
    if (_busy || _preparingSend) {
      showBeautifulSnackBar(
        context,
        message: Translations.t(
          'adaCallWait',
          context,
          'Ада ещё отвечает — позвони через секунду.',
        ),
        icon: Icons.hourglass_top_rounded,
        duration: const Duration(seconds: 2),
        groupKey: 'ada-call-wait',
      );
      return;
    }
    Haptics.light();
    // Меню выделения живёт в корневом Overlay, то есть поверх звонка.
    // Закрываем именно меню поля, не меняя текст, выделение и панель ввода.
    _inputFocus.context
        ?.findAncestorStateOfType<EditableTextState>()
        ?.hideToolbar();
    _callSpeechRate = AdaCallHistory.preferredRate;
    _callActive = true;
    _openingDeferred = false;
    _callOpeningPending = true;
    _callCheckInAvailable = true;
    _callReplies.clear();
    _callSession++;
    final started = DateTime.now();
    _armCallLimit(started);
    unawaited(AdaVoiceService.instance.setCallAudioEngaged(true));
    _callMuted = false;
    _callRetryText = null;
    _callErrorStreak = 0;
    _callUi.value = AdaCallUiState(
      active: true,
      status: AdaCallStatus.connecting,
      startedAt: started,
    );
    // Никакого setState: он перестраивал всю ленту чата перед появлением
    // звонка. Кнопка звонка следит за _callUi сама, а оверлей анимируется
    // от ValueNotifier. Инициализация распознавателя и TTS уходит в нативную
    // сторону, где откладывается до конца входной анимации.
    _callLanguage = LocaleProvider.of(context).languageCode;
    final session = _callSession;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_callActive ||
          session != _callSession ||
          _callSuspended ||
          _callMuted) {
        return;
      }
      unawaited(AdaVoiceService.instance.prepareTts(languageCode: 'ru'));
      unawaited(_startListening());
    });
  }

  void _endCall() {
    if (!_callActive) return;
    if (_compactCall?.currentState == this) _removeCompactCall();
    final started = _callUi.value.startedAt;
    if (started != null) {
      final seconds = DateTime.now().difference(started).inSeconds;
      _messages.removeWhere((message) => message.isCallSummary);
      _pushMessage(
        AiMessage(
          isUser: false,
          text: '',
          ts: _nextTs(),
          callSeconds: seconds.clamp(0, adaCallMaximumDuration.inSeconds),
        ),
      );
      unawaited(_saveHistory());
    }
    _callActive = false;
    _cancelCallInitiative();
    _callOpeningPending = false;
    _callCheckInAvailable = false;
    _resetCallContinuousSpeech();
    _stopCallBackground();
    _callSuspended = false;
    _callSuspendedError = null;
    _callDeferredAnswer = null;
    if (_callPendingAnswer != null) _busy = false;
    _callLiveReply?.cancel();
    _callLiveReply = null;
    _clearCallReplyAudio();
    _callPendingAnswer = null;
    _callPendingText = null;
    _callPendingGeneration = null;
    _callAcceptsRecognizerEvents = false;
    _callInterrupting = false;
    unawaited(AdaVoiceService.instance.setCallAudioEngaged(false));
    _callReplies.clear();
    _callSession++;
    _callListenAttempt++;
    _callAwaitingTts = false;
    _callMuted = false;
    _callRetryText = null;
    _callErrorStreak = 0;
    _callLimitTimer?.cancel();
    _callLimitTimer = null;
    _callResumeLabelTimer?.cancel();
    _callResumeLabelTimer = null;
    _callRestartTimer?.cancel();
    _callRestartTimer = null;
    _callHeardCommit?.cancel();
    _callHeardCommit = null;
    _callTtsGuard?.cancel();
    _callTtsGuard = null;
    unawaited(AdaVoiceService.instance.cancel());
    unawaited(AdaVoiceService.instance.stopSpeaking());
    AdaVoiceService.instance.level.value = 0;
    _callUi.value = const AdaCallUiState();
    if (mounted) setState(() {});
  }

  void _toggleMute() {
    if (!_callActive || _callSuspended) return;
    Haptics.light();
    _cancelCallInitiative();
    if (!_callMuted && _callInitiativeSpeaking) {
      unawaited(_interruptCallSpeech());
    }
    _callMuted = !_callMuted;
    final status = _callUi.value.status;
    final inTurn =
        status == AdaCallStatus.thinking || status == AdaCallStatus.speaking;
    if (_callMuted) {
      _callAcceptsRecognizerEvents = false;
      _callListenAttempt++;
      if (_callNativeCapture || _acceptsSpeech(status)) {
        unawaited(AdaVoiceService.instance.cancel());
      }
      _resetCallContinuousSpeech();
      AdaVoiceService.instance.level.value = 0;
    }
    _callUi.value = _callUi.value.copyWith(
      muted: _callMuted,
      status: inTurn || status == AdaCallStatus.error
          ? status
          : (_callMuted ? AdaCallStatus.muted : AdaCallStatus.connecting),
      partial: '',
    );
    if (!_callMuted && !inTurn && status != AdaCallStatus.error) {
      if (!_playDeferredCallAnswer()) _restartListeningSoon();
    }
  }

  bool _playDeferredCallAnswer() {
    final answer = _callDeferredAnswer;
    if (answer == null) return false;
    _callDeferredAnswer = null;
    _handleCallAnswer(answer);
    return true;
  }

  bool _acceptsSpeech(AdaCallStatus status) =>
      status == AdaCallStatus.connecting || status == AdaCallStatus.listening;

  Future<void> _startListening() async {
    if (!_callActive || _callSuspended || _callMuted || _callAwaitingTts) {
      return;
    }
    _callRestartTimer?.cancel();
    final attempt = ++_callListenAttempt;
    await AdaVoiceService.instance.callRouteReady;
    if (!mounted ||
        attempt != _callListenAttempt ||
        !_callActive ||
        _callSuspended ||
        _callMuted ||
        _callAwaitingTts) {
      return;
    }
    _callAcceptsRecognizerEvents = true;
    AdaVoiceService.instance.level.value = 0;
    final ok = await AdaVoiceService.instance.start(
      languageCode: _callLanguage,
    );
    if (!mounted ||
        !_callActive ||
        _callSuspended ||
        _callMuted ||
        attempt != _callListenAttempt ||
        !_acceptsSpeech(_callUi.value.status)) {
      return;
    }
    if (!ok) {
      _callAcceptsRecognizerEvents = false;
      _setCallError(
        Translations.t(
          'adaCallUnavailable',
          context,
          'Распознавание речи недоступно на этом устройстве.',
        ),
      );
    }
  }

  void _restartListeningSoon({
    Duration delay = const Duration(milliseconds: 260),
  }) {
    _callRestartTimer?.cancel();
    if (!_callActive || _callSuspended || _callMuted || _callAwaitingTts) {
      return;
    }
    _callRestartTimer = Timer(delay, () {
      if (!_callActive || _callSuspended || _callMuted || _callAwaitingTts) {
        return;
      }
      if (_busy) {
        _restartListeningSoon();
        return;
      }
      if (!_acceptsSpeech(_callUi.value.status)) {
        _setCallStatus(AdaCallStatus.connecting);
      }
      unawaited(_startListening());
    });
  }

  void _onSpeechEvent(AdaSpeechEvent event) {
    if (!_callActive) return;
    if (event.type == AdaSpeechEventType.backgroundHangUp) {
      _endCall();
      return;
    }
    if (event.type == AdaSpeechEventType.backgroundReady ||
        event.type == AdaSpeechEventType.backgroundLost) {
      _callBackgroundReady = event.type == AdaSpeechEventType.backgroundReady;
      _syncCallAvailability();
      return;
    }
    if (_callSuspended) return;
    if (event.type == AdaSpeechEventType.continuousCaptureReady ||
        event.type == AdaSpeechEventType.continuousReady) {
      if (!_callMuted && _callAcceptsRecognizerEvents) {
        _callNativeCapture = true;
        if (event.type == AdaSpeechEventType.continuousReady) {
          _callContinuousSpeech = true;
        }
        _callRestartTimer?.cancel();
      }
      return;
    }
    if (event.type == AdaSpeechEventType.continuousLost) {
      _callNativeCapture = false;
      _callContinuousSpeech = false;
      _callVoiceBargeArmed = false;
      if (!_trySendCallBargeFinal() &&
          !_busy &&
          !_callAwaitingTts &&
          !_callInterrupting) {
        _restartListeningSoon();
      }
      return;
    }
    if (event.type == AdaSpeechEventType.bargeStarted) {
      if (_callContinuousSpeech && !_callMuted) {
        _noteCallUserSpeech();
        // The last spoken syllable may have just ended. Keep the confirmed
        // new segment even when there is no longer anything to fade.
        _callVoiceBargeArmed = true;
        if (!_callInterrupting && (_callAwaitingTts || _callHadStreamedAudio)) {
          unawaited(_interruptCallSpeech());
        }
      }
      return;
    }
    if (event.type == AdaSpeechEventType.bargeFinal) {
      if (_callContinuousSpeech && !_callMuted && _callVoiceBargeArmed) {
        _callVoiceBargeArmed = false;
        _callBargeFinal = event.text.trim();
        _trySendCallBargeFinal();
      }
      return;
    }
    if (event.type == AdaSpeechEventType.ttsStarted) {
      if (_chunkRetryWaiting) return;
      if (_callAwaitingTts && !_callInterrupting && !_callMuted) {
        _chunkStarted = true;
        _setCallStatus(AdaCallStatus.speaking);
      }
      return;
    }
    if (event.type == AdaSpeechEventType.ttsError) {
      // Cancelling playback may report an error before stopSpeaking returns.
      _recoverPlaybackStart();
      return;
    }
    if (event.type == AdaSpeechEventType.ttsDone) {
      if (!_callInterrupting && !_chunkRetryWaiting) _completeCallSpeechChunk();
      return;
    }
    if (event.type == AdaSpeechEventType.finalResult &&
        _callContinuousSpeech &&
        !_callMuted &&
        !_callAwaitingTts &&
        !_callInterrupting &&
        _callPendingAnswer != null &&
        (_callUi.value.status == AdaCallStatus.thinking ||
            _callUi.value.status == AdaCallStatus.speaking)) {
      final next = formatAdaCallTranscript(event.text, _callLanguage);
      if (next.isNotEmpty && next != _callUi.value.lastUser) {
        // A stop while the model thinks is call control, not a new message.
        // Detach the old request immediately so no late provider completion
        // can speak after the caller has taken the floor.
        final stopOnly = _bareCallStop.hasMatch(next);
        _callBargeFinal = stopOnly ? null : next;
        _detachPendingCallReply();
        _clearCallReplyAudio();
        _finishCallSpeech();
      }
      return;
    }
    // Запоздалые события распознавателя не должны перебить ответ Ады
    // или повторно отправить ту же фразу.
    if (!_callAcceptsRecognizerEvents ||
        _callMuted ||
        !_acceptsSpeech(_callUi.value.status)) {
      return;
    }
    switch (event.type) {
      case AdaSpeechEventType.ready:
        _setCallStatus(AdaCallStatus.listening);
        _armCallInitiative();
      case AdaSpeechEventType.speaking:
        // Android can report speech for room noise before any words.
        _setCallStatus(AdaCallStatus.listening);
        _armCallInitiative();
        _onCallInitiativeMicLevel();
        _callErrorStreak = 0;
      case AdaSpeechEventType.partial:
        if (event.text.trim().isNotEmpty) {
          _noteCallUserSpeech();
        }
        _callErrorStreak = 0;
        if (_callUi.value.partial == event.text &&
            _callUi.value.status == AdaCallStatus.listening) {
          // Repeated hypotheses must not postpone the same phrase forever.
          return;
        }
        _callUi.value = _callUi.value.copyWith(
          status: AdaCallStatus.listening,
          partial: event.text,
          error: '',
          resumingMic: false,
        );
        _armCallHeardCommit();
      case AdaSpeechEventType.finalResult:
        _callErrorStreak = 0;
        _callVoiceBargeArmed = false;
        _onCallFinal(
          event.text.trim().isEmpty ? _callUi.value.partial : event.text,
        );
      case AdaSpeechEventType.end:
        AdaVoiceService.instance.level.value = 0;
        _armCallEndWatch();
      case AdaSpeechEventType.error:
        _onSpeechError(event.code);
      case AdaSpeechEventType.ttsStarted:
      case AdaSpeechEventType.ttsDone:
      case AdaSpeechEventType.ttsError:
      case AdaSpeechEventType.backgroundReady:
      case AdaSpeechEventType.backgroundLost:
      case AdaSpeechEventType.backgroundHangUp:
      case AdaSpeechEventType.continuousCaptureReady:
      case AdaSpeechEventType.continuousReady:
      case AdaSpeechEventType.continuousLost:
      case AdaSpeechEventType.bargeStarted:
      case AdaSpeechEventType.bargeFinal:
        break;
    }
  }

  void _resetCallContinuousSpeech() {
    _callNativeCapture = false;
    _callContinuousSpeech = false;
    _callVoiceBargeArmed = false;
    _callBargeFinal = null;
  }

  bool _trySendCallBargeFinal() {
    final text = _callBargeFinal;
    if (text == null ||
        text.isEmpty ||
        !_callActive ||
        _callSuspended ||
        _callMuted ||
        _callInterrupting ||
        _callAwaitingTts ||
        _busy) {
      return false;
    }
    _callBargeFinal = null;
    _callVoiceBargeArmed = false;
    _onCallFinal(text);
    return true;
  }

  void _armCallHeardCommit() {
    _callHeardCommit?.cancel();
    if (!_callActive || _callMuted) return;
    final session = _callSession;
    _callHeardCommit = Timer(const Duration(milliseconds: 1200), () {
      _callHeardCommit = null;
      _commitHeardCall(session);
    });
  }

  void _armCallEndWatch() {
    _callHeardCommit?.cancel();
    if (!_callActive || _callMuted) return;
    final session = _callSession;
    final wait = _callUi.value.partial.trim().isEmpty
        ? const Duration(milliseconds: 1500)
        : const Duration(milliseconds: 450);
    _callHeardCommit = Timer(wait, () {
      _callHeardCommit = null;
      if (!_commitHeardCall(session) && !_callNativeCapture) {
        _restartListeningSoon();
      }
    });
  }

  bool _commitHeardCall(int session) {
    if (!mounted || session != _callSession || !_callActive || _callMuted) {
      return true;
    }
    if (!_callAcceptsRecognizerEvents ||
        !_acceptsSpeech(_callUi.value.status)) {
      return true;
    }
    final text = _callUi.value.partial.trim();
    if (text.isEmpty) return false;
    _onCallFinal(text);
    return true;
  }

  void _onCallFinal(String raw) {
    _callHeardCommit?.cancel();
    _callHeardCommit = null;
    if (!_callActive || _callMuted) return;
    final text = formatAdaCallTranscript(raw, _callLanguage);
    if (text.isEmpty) {
      _restartListeningSoon();
      return;
    }
    _noteCallUserSpeech();
    _callRestartTimer?.cancel();
    if (!_callNativeCapture && _callAcceptsRecognizerEvents) {
      _callAcceptsRecognizerEvents = false;
      _callListenAttempt++;
      unawaited(AdaVoiceService.instance.cancel());
    }
    _callRetryText = null;
    _callUi.value = _callUi.value.copyWith(
      status: AdaCallStatus.thinking,
      partial: '',
      lastUser: text,
      error: '',
    );
    unawaited(_send(text: text, callSession: _callSession));
  }

  void _onSpeechError(int code) {
    if (!_callActive || _callMuted) return;
    final heard = _callUi.value.partial.trim();
    // Часть прошивок отдаёт текст кусками и закрывает сессию без onResults.
    // Без этого звонок навсегда остаётся на «Слушаю» и не отвечает.
    if (heard.isNotEmpty && (code == 6 || code == 7 || code == 8)) {
      _onCallFinal(heard);
      return;
    }
    // Several OEM recognizers close an otherwise healthy session on silence.
    // Wait a beat before reopening (some engines beep at every start), and
    // reserve the failure streak for real speech errors / busy clients.
    if (code == 6 || code == 7) {
      _callErrorStreak = 0;
      _callAcceptsRecognizerEvents = false;
      AdaVoiceService.instance.level.value = 0;
      _restartListeningSoon(delay: const Duration(milliseconds: 350));
      return;
    }
    if (code == 10) {
      // Android throttles back-to-back recognizer sessions. Give the
      // provider time to recover, with a bounded number of attempts.
      _callAcceptsRecognizerEvents = false;
      if (++_callErrorStreak < 4) {
        _restartListeningSoon(delay: Duration(seconds: 2 * _callErrorStreak));
        return;
      }
    }
    if (const {1, 2, 3, 4, 5, 8, 11}.contains(code)) {
      _callAcceptsRecognizerEvents = false;
      _callErrorStreak++;
      if (_callErrorStreak >= 4) {
        _setCallError(
          Translations.t(
            'adaCallError',
            context,
            'Не расслышала. Попробуй ещё раз.',
          ),
        );
      } else {
        _restartListeningSoon(
          delay: Duration(milliseconds: 300 * _callErrorStreak),
        );
      }
      return;
    }
    if (code == 9 || code == -2) {
      _setCallError(
        Translations.t(
          'adaCallPermission',
          context,
          'Разреши доступ к микрофону, чтобы позвонить Аде.',
        ),
      );
      return;
    }
    _setCallError(
      code == -1
          ? Translations.t(
              'adaCallUnavailable',
              context,
              'Распознавание речи недоступно на этом устройстве.',
            )
          : Translations.t(
              'adaCallError',
              context,
              'Не расслышала. Попробуй ещё раз.',
            ),
    );
  }

  // A greeting and one context-neutral check-in use the existing call audio
  // path. They are never sent to a provider or stored as conversation history.
  bool get _callCanInitiate =>
      mounted &&
      _callActive &&
      _callAppVisible &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      _callRouteVisible &&
      !aiLockScreenVisible.value &&
      !_callSuspended &&
      !_callMuted &&
      !_busy &&
      !_callAwaitingTts &&
      !_callInterrupting &&
      _callPendingAnswer == null &&
      _callAcceptsRecognizerEvents &&
      _callUi.value.status == AdaCallStatus.listening;

  void _cancelCallInitiative() {
    _callInitiativeTimer?.cancel();
    _callInitiativeTimer = null;
  }

  void _noteCallUserSpeech() {
    _callOpeningPending = false;
    _cancelCallInitiative();
  }

  void _onCallInitiativeMicLevel() {
    // Voice-level evidence usually arrives before results, especially on the
    // continuous recognizer. Never fire a prompt across those first syllables.
    if (_callInitiativeTimer == null || !_callCanInitiate) return;
    if (AdaVoiceService.instance.level.value < .22) return;
    if (_callOpeningPending && _openingDeferred) return;
    _openingDeferred = true;
    _cancelCallInitiative();
    _armCallInitiative();
  }

  void _armCallInitiative() {
    if (!_callCanInitiate || _callInitiativeTimer != null) return;
    final opening = _callOpeningPending;
    if (!opening && (!_callCheckInAvailable || _callReplies.isEmpty)) return;
    final session = _callSession;
    _callInitiativeTimer = Timer(
      opening
          ? const Duration(milliseconds: 1800)
          : const Duration(seconds: 35),
      () {
        _callInitiativeTimer = null;
        if (session != _callSession || !_callCanInitiate) return;
        final voice = AdaVoiceService.instance;
        if (voice.level.value >= .22 && !(opening && _openingDeferred)) {
          _openingDeferred = true;
          _armCallInitiative();
          return;
        }
        final prompt = opening
            ? AdaCallChannel.opening(_callLanguage, _nextCallOpening++)
            : switch (_callLanguage) {
                'fr' => 'On reprend, ou tu veux changer de sujet ?',
                'en' => 'Want to pick up where we left off?',
                _ => 'Продолжим с того места или сменим тему?',
              };
        _callOpeningPending = false;
        if (!opening) _callCheckInAvailable = false;
        _callInitiativeSpeaking = true;
        _callRestartTimer?.cancel();
        if (!_callNativeCapture) {
          _callAcceptsRecognizerEvents = false;
          _callListenAttempt++;
          unawaited(voice.cancel());
        }
        _handleCallAnswer(prompt);
      },
    );
  }

  void _handleCallAnswer(String answer) {
    if (!_callActive) return;
    if (_callSuspended || _callMuted) {
      _callDeferredAnswer = answer;
      _callUi.value = _callUi.value.copyWith(
        status: _callSuspended ? AdaCallStatus.paused : AdaCallStatus.muted,
        lastAnswer: answer,
        resumingMic: false,
      );
      return;
    }
    _callUi.value = _callUi.value.copyWith(
      status: AdaCallStatus.thinking,
      partial: '',
      lastAnswer: answer,
      error: '',
    );
    _callQueuedSpeech.addAll(adaSpeechChunks(answer));
    _playNextCallChunk();
  }

  // A transient synthesis failure before the first sound gets one
  // retry. Never automatically repeat a phrase the caller already heard.
  void _recoverPlaybackStart() {
    if (!_callActive ||
        !_callAwaitingTts ||
        _callInterrupting ||
        _callSuspended ||
        _chunkRetryWaiting) {
      return;
    }
    final text = _playingChunk;
    if (_chunkStarted || _chunkRetried || text == null) {
      _pauseFailedPlayback();
      return;
    }
    _chunkRetried = true;
    _chunkRetryWaiting = true;
    final serial = ++_callSpeechSerial;
    final session = _callSession;
    _callTtsGuard?.cancel();
    _callTtsGuard = Timer(const Duration(milliseconds: 420), () {
      _chunkRetryWaiting = false;
      if (!_callActive ||
          !_callAwaitingTts ||
          _callSuspended ||
          _callInterrupting ||
          _callSession != session ||
          serial != _callSpeechSerial) {
        return;
      }
      unawaited(_speakCallAnswer(text, session, serial));
    });
  }

  void _pauseFailedPlayback() {
    if (!_callActive || !_callAwaitingTts || _callInterrupting) return;
    _callTtsGuard?.cancel();
    _callSpeechSerial++;
    _callAwaitingTts = false;
    final chunk = _playingChunk;
    if (chunk != null) _callQueuedSpeech.insert(0, chunk);
    _playingChunk = null;
    _retryPlayback = true;
    if (_callNativeCapture) {
      unawaited(AdaVoiceService.instance.setReplyPlayback(false));
    }
    _setCallError(switch (_callLanguage) {
      'en' => 'Could not play the reply. Try again.',
      'fr' => 'Lecture impossible. Réessaie.',
      _ => 'Не удалось озвучить ответ. Нажми «Повторить».',
    });
  }

  void _playNextCallChunk() {
    if (_retryPlayback) return;
    if (!_callActive ||
        _callSuspended ||
        _callAwaitingTts ||
        _callInterrupting) {
      return;
    }
    if (_callQueuedSpeech.isEmpty) {
      // Resume the same PCM capture in a quiet gap between generated
      // sentences. Legacy ASR remains stopped until the whole turn ends.
      if (_callPendingAnswer == null) {
        _finishCallSpeech();
      } else if (_callNativeCapture) {
        unawaited(AdaVoiceService.instance.setReplyPlayback(false));
      }
      return;
    }
    _callAwaitingTts = true;
    final chunk = _callQueuedSpeech.removeAt(0);
    _chunkStarted = false;
    _chunkRetried = false;
    _chunkRetryWaiting = false;
    _playingChunk = chunk;
    unawaited(_speakCallAnswer(chunk, _callSession, ++_callSpeechSerial));
  }

  Future<void> _speakCallAnswer(String text, int session, int serial) async {
    bool belongs() =>
        _callActive &&
        session == _callSession &&
        serial == _callSpeechSerial &&
        _callAwaitingTts &&
        !_callInterrupting;
    _callTtsGuard?.cancel();
    // Xenia allows 25 s for cold inference alone, before audio starts.
    final startup = _callLanguage == 'ru' ? 30000 : 14500;
    final ms = (text.length * 130 + startup).clamp(16000, 180000).toInt();
    _callTtsGuard = Timer(Duration(milliseconds: ms), () async {
      if (!belongs()) return;
      await AdaVoiceService.instance.stopSpeaking().timeout(
        const Duration(seconds: 1),
        onTimeout: () {},
      );
      if (belongs()) _pauseFailedPlayback();
    });
    final voice = AdaVoiceService.instance;
    if (_callNativeCapture) {
      await voice.setReplyPlayback(true, text: text);
      if (!belongs()) return;
    }
    final ok = await voice.speak(
      text,
      languageCode: _callLanguage,
      rate: _callSpeechRate,
    );
    if (belongs() && !ok) _recoverPlaybackStart();
    if (belongs() && ok && _callQueuedSpeech.isNotEmpty) {
      unawaited(voice.prefetch(_callQueuedSpeech.first, _callSpeechRate));
    }
  }

  static final _bareCallStop = RegExp(
    r'^[^\p{L}\p{N}]*(?:стоп|stop)[^\p{L}\p{N}]*$',
    caseSensitive: false,
    unicode: true,
  );

  void _detachPendingCallReply() {
    _callLiveReply?.cancel();
    _callLiveReply = null;
    if (_callPendingAnswer == null) return;
    _callPendingAnswer = null;
    _callPendingText = null;
    _callPendingGeneration = null;
    setState(() => _busy = false);
  }

  Future<void> _interruptCallSpeech() async {
    if (!_callActive ||
        _callSuspended ||
        _callMuted ||
        _callInterrupting ||
        (!_callAwaitingTts && !_callHadStreamedAudio)) {
      return;
    }
    final session = _callSession;
    _callInterrupting = true;
    _detachPendingCallReply();
    _callQueuedSpeech.clear();
    _callTtsGuard?.cancel();
    await AdaVoiceService.instance
        .stopSpeaking(gentle: true)
        .timeout(const Duration(seconds: 1), onTimeout: () {});
    if (!mounted || !_callActive || session != _callSession || _callSuspended) {
      return;
    }
    _clearCallReplyAudio();
    _finishCallSpeech();
  }

  void _clearCallReplyAudio() {
    _playingChunk = null;
    _retryPlayback = false;
    _callAwaitingTts = false;
    _callInterrupting = false;
    _callHadStreamedAudio = false;
    _callInitiativeSpeaking = false;
    _callQueuedSpeech.clear();
    _callSpeechSerial++;
  }

  void _completeCallSpeechChunk() {
    _playingChunk = null;
    if (!_callActive || !_callAwaitingTts) return;
    _callAwaitingTts = false;
    _callSpeechSerial++;
    _callTtsGuard?.cancel();
    _callTtsGuard = null;
    _playNextCallChunk();
  }

  void _finishCallSpeech() {
    if (!_callActive || _callSuspended) return;
    _callHadStreamedAudio = false;
    _callInitiativeSpeaking = false;
    if (_callNativeCapture) {
      unawaited(AdaVoiceService.instance.setReplyPlayback(false));
    }
    if (_callMuted) {
      _setCallStatus(AdaCallStatus.muted);
    } else if (_trySendCallBargeFinal()) {
      return;
    } else if (_callNativeCapture) {
      _callAcceptsRecognizerEvents = true;
      _setCallStatus(AdaCallStatus.listening);
      _armCallInitiative();
    } else {
      final session = _callSession;
      _callUi.value = _callUi.value.copyWith(
        status: AdaCallStatus.connecting,
        error: '',
        resumingMic: true,
      );
      _callResumeLabelTimer?.cancel();
      _callResumeLabelTimer = Timer(const Duration(milliseconds: 900), () {
        if (_callActive &&
            session == _callSession &&
            _callUi.value.resumingMic) {
          _callUi.value = _callUi.value.copyWith(resumingMic: false);
        }
      });
      _restartListeningSoon();
    }
  }

  void _retryCall() {
    if (!_callActive || _callSuspended || _busy) return;
    if (_retryPlayback) {
      _retryPlayback = false;
      _setCallStatus(AdaCallStatus.thinking);
      _playNextCallChunk();
      return;
    }
    final last = _callRetryText;
    _callRetryText = null;
    if (last != null) {
      _setCallStatus(AdaCallStatus.thinking);
      unawaited(
        _send(text: last, callSession: _callSession, keepUserBubble: true),
      );
      return;
    }
    _callErrorStreak = 0;
    _setCallStatus(_callMuted ? AdaCallStatus.muted : AdaCallStatus.connecting);
    if (!_callMuted) unawaited(_startListening());
  }

  void _setCallStatus(AdaCallStatus status) {
    if (!_callActive) return;
    if (_callUi.value.status == status && _callUi.value.error.isEmpty) return;
    _callResumeLabelTimer?.cancel();
    _callUi.value = _callUi.value.copyWith(
      status: status,
      error: '',
      resumingMic: false,
    );
  }

  void _setCallError(String message) {
    if (!_callActive) return;
    _cancelCallInitiative();
    if (_callSuspended) {
      _callSuspendedError = message;
      return;
    }
    _callResumeLabelTimer?.cancel();
    _callUi.value = _callUi.value.copyWith(
      status: AdaCallStatus.error,
      error: message,
      resumingMic: false,
    );
  }

  /// Кнопка «Повторить» на плашке: переотправляет ПОСЛЕДНЕЕ сообщение
  /// пользователя БЕЗ дубликата — пузырь остаётся на месте, плашка гаснет,
  /// идёт новая отправка того же текста.
  void _retryLast() {
    final lastUser = _messages.lastWhere(
      (m) => m.isUser,
      orElse: () => AiMessage(isUser: true, text: ''),
    );
    if (lastUser.text.isEmpty) return;
    if (_busy) return;
    // Плашка гаснет СРАЗУ и плавно (AnimatedSize/AnimatedSwitcher), а не
    // висит поднятой до конца ответа: раньше она «дёргала» ленту и при
    // повторной ошибке поднималась ещё раз. Спиннер остаётся только в
    // самой плашке на время до её ухода.
    setState(() {
      _retrying = true;
      _error = false;
      _errorMsg = '';
    });
    _send(text: lastUser.text, keepUserBubble: true);
  }

  /// «Отменить последнее действие» — удаляет созданное Адой или
  /// восстанавливает удалённое. Результат появляется в чате как ответ Ады.
  Future<void> _undoLast() async {
    final result = await AiGuideService.undoLastAction();
    if (!mounted) return;
    setState(() {
      _pushMessage(AiMessage(isUser: false, text: result, ts: _nextTs()));
    });
    _saveHistory();
    _scrollToBottom();
  }

  /// Плавная очистка всего чата: список гаснет (350мс), потом стирается.
  void _clearChat() {
    if (_messages.isEmpty || _editingTurn || _clearCtrl.isAnimating || _callActive) return;
    _dotsWatch?.cancel();
    _dotsCtrl.stop();
    setState(() => _busy = false);
    // Старые «летящие» ответы больше не имеют права вернуться в пустой чат.
    adaChatGeneration++;
    AdaTurns.invalidate();
    _preparingSend = false;
    _typingFade = false;
    // ...и чтение файла, начатое до очистки, тоже. Раньше `_loadHistory`
    // из соседнего тика успевал прочитать СТАРЫЙ файл и возвращал ленту.
    _historyEpoch++;
    // Очистка НЕ должна зависеть от того, дожил ли лист до конца анимации:
    // раньше при закрытии чата в эти 350 мс `mounted` становился false и
    // файл оставался нетронутым — «чат не удаляется». Метку ставим и
    // пишем пустой список сразу, в общей очереди записей.
    _historyCache = <AiMessage>[];
    unawaited(AiGuideService.markChatCleared().then((_) => _clearHistory()));
    final start = .23 * _clearPreview.value;
    _clearPreview.reset();
    _clearCtrl.forward(from: start).then((_) {
      if (!mounted) return;
      setState(() {
        _retiredSlots = 0;
        _messages.clear();
        _busy = false;
        _error = false;
      });
      _pendingReport = false;
      _freshTs.clear();
      _dotsCtrl.stop();
      _clearCtrl.reset();
    });
  }

  /// Очистка чата пишется В ОЧЕРЕДЬ записей (иначе старая запись,
  /// завершившись позже, вернула бы стёртое) и мимо союза с диском — см.
  /// [AiChatStore.clear].
  Future<void> _clearHistory() {
    final next = _historyWriteChain.then((_) async {
      try {
        await AiChatStore.clear();
        _historySnapshot = '[]';
      } catch (error, stackTrace) {
        _reportStorageFailure(error, stackTrace);
      }
    });
    _historyWriteChain = next;
    return next;
  }

  /// Свернуть чат в плавающее окошко / выключить окошко (обратное нажатие).
  ///
  /// На Android — СИСТЕМНЫЙ оверлей поверх ДРУГИХ приложений (живёт даже
  /// после выхода из приложения): сначала окно-чат, тап по «Ада, ничего
  /// не надо» сворачивает его в пузырь, который сам катается по экрану.
  /// На web — внутриприложенный пузырь (плагин оверлея не поддерживает web).
  Future<void> _toggleFloating() async {
    final next = !aiFloating.value;
    if (next) {
      if (!kIsWeb) {
        // Android: сразу показываем системный оверлей (с запросом
        // разрешения «поверх других приложений», если его ещё нет).
        final ctx = context;
        final dpr = View.of(ctx).devicePixelRatio;
        final size = MediaQuery.sizeOf(ctx);
        final shown = await ensureAdaOverlay(
          devicePixelRatio: dpr,
          screenWidth: size.width,
          screenHeight: size.height,
          // Верхний запретный пояс (статус-бар + шапка + таблетка
          // разделов): окно Ады лежит НАД приложением, и без него при
          // перетаскивании вверх окошко залезало на категории.
          topKeepout: adaTopKeepout(MediaQuery.paddingOf(ctx).top),
        );
        if (!shown) {
          // Разрешение не дали — показываем подсказку и остаёмся в чате.
          if (ctx.mounted) {
            showBeautifulSnackBar(
              ctx,
              message: Translations.t(
                'aiOverlayPermissionHint',
                ctx,
                'Allow Agysha to draw over other apps to enable the mini window',
              ),
              icon: Icons.warning_amber_rounded,
              iconColor: Theme.of(ctx).colorScheme.error,
              duration: const Duration(seconds: 3),
              groupKey: 'ada_window',
            );
          }
          return;
        }
      }
      aiFloating.value = true;
      globalPrefs.setBool('ai_floating', true);
      if (!mounted) return;
      showBeautifulSnackBar(
        context,
        message: Translations.t(
          'aiWindowHint',
          context,
          'Collapsed to a mini window — tap it to return',
        ),
        icon: Icons.picture_in_picture_alt_outlined,
        iconColor: Theme.of(context).colorScheme.primary,
        duration: const Duration(seconds: 2),
        groupKey: 'ada_window',
      );
      final sheet = context.findAncestorStateOfType<_AiChatSheetState>();
      if (sheet != null) {
        sheet._requestClose();
      } else {
        Navigator.pop(context);
      }
    } else {
      // Выключили — окошко исчезает (включая системный оверлей), чат
      // остаётся открытым.
      await disableAdaFloating();
    }
  }

  /// Открепить сообщение (тап на крестик в панели закреплённых).
  void _unpin(AiMessage m) {
    setState(() {
      _pinned.removeWhere(
        (p) => AiChatStore.identity(p) == AiChatStore.identity(m),
      );
    });
    _savePins();
  }

  /// Награды Ады (стрики, все задачи выполнены) появляются в чате первым
  /// сообщением при открытии. Каждая награда выдаётся только один раз.
  Future<void> _claimRewards() async {
    try {
      final rewards = await AiGuideService.collectRewards(_lang);
      if (!mounted || rewards.isEmpty) return;
      // По одному пузырю с паузой: пачка наград одним setState появлялась
      // рывком и читалась как «экран мигнул».
      for (var i = 0; i < rewards.length; i++) {
        if (!mounted) return;
        setState(() {
          _pushMessage(
            AiMessage(
              isUser: false,
              notice: true,
              text: rewards[i],
              ts: _nextTs(),
            ),
          );
        });
        _scrollToBottom();
        if (i < rewards.length - 1) {
          await Future<void>.delayed(const Duration(milliseconds: 340));
        }
      }
      _saveHistory();
    } catch (_) {
      // Награды — не критично: сбой не должен ронять чат.
    }
  }

  Widget _buildHeaderButton({
    required Widget icon,
    required String tooltip,
    required VoidCallback onTap,
    VoidCallback? onDoubleTap,
    required ColorScheme cs,
    required bool isDark,
  }) {
    final button = SmoothTooltip(
      message: tooltip,
      preferredAbove: false,
      waitDuration: const Duration(milliseconds: 300),
      child: PressScale(
        pressedScale: 0.88,
        pressTint: onDoubleTap == null ? null : cs.primary,
        pressTintRadius: BorderRadius.circular(32),
        minTapProgress: onDoubleTap == null ? 0 : .64,
        enableTilt: true,
        duration: Duration(milliseconds: onDoubleTap == null ? 180 : 105),
        releaseDuration: const Duration(milliseconds: 260),
        child: Container(
          decoration: BoxDecoration(
            color: cs.surfaceContainerHigh.withValues(
              alpha: isDark ? 0.65 : 0.85,
            ),
            shape: BoxShape.circle,
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: isDark ? 0.40 : 0.60),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.12 : 0.04),
                blurRadius: 4,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: const CircleBorder(),
              splashColor: cs.primary.withValues(alpha: 0.085),
              highlightColor: cs.primary.withValues(alpha: 0.045),
              onTap: onTap,
              onDoubleTap: _messages.isEmpty || onDoubleTap == null ? null : () {
                _clearPreview.reverse();
                onDoubleTap();
              },
              child: Padding(
                padding: const EdgeInsets.all(7),
                child: IconTheme(
                  data: IconThemeData(size: 20, color: cs.onSurfaceVariant),
                  child: icon,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return onDoubleTap == null ? button : Listener(onPointerUp: _previewClear, child: button);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final latestReply = AdaTurns.latestReply(_messages);
    // Build at most one lookup for the mounted rows of this list revision.
    // Avoid re-scanning the full chat for every bubble on each rebuild.
    Map<(int, bool), int>? rowIndexes;
    // Тело чата НЕ читает viewInsets: клавиатуру обслуживает лёгкая
    // оболочка _AiChatSheet. Здесь — только содержимое, которое
    // пересобирается по собственным setState, а не при каждом кадре
    // анимации клавиатуры. Лента дополнительно изолирована
    // (RepaintBoundary + removeViewInsets в _buildMessages).
    return Stack(
      children: [
        // The entire sheet already enters with motion. Holding the star
        // field static avoids repainting it for 2.2 s, including when a call
        // is opened immediately and its own transition overlaps the sheet.
        const Positioned.fill(child: AdaSpaceBackdrop()),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Ручка — та же, что у выбора иконки привычки (пикер иконок):
            // полупрозрачная красная полоска той же ширины, а не серая полоска
            // темы. Один «язык» у всех выезжающих листов.
            Container(
              margin: const EdgeInsets.only(top: 10),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: BrandColors.blood.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            // Шапка — Ада. Тап по имени/аватарке меняет её значок.
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 8, 6),
              child: Row(
                children: [
                  Semantics(
                    button: true,
                    label: Translations.t(
                      'profilePickAvatar',
                      context,
                      'Avatar',
                    ),
                    child: PressScale(
                      pressedScale: 0.90,
                      enableTilt: false,
                      duration: const Duration(milliseconds: 180),
                      child: Material(
                        color: Colors.transparent,
                        shape: const CircleBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          splashColor: cs.primary.withValues(alpha: 0.085),
                          highlightColor: cs.primary.withValues(alpha: 0.045),
                          onTap: _cycleAvatar,
                          child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: ValueListenableBuilder<int>(
                              valueListenable: adaAvatarVariant,
                              builder: (context, idx, _) => _AdaPortraitSwitch(
                                child: AdaAvatar(
                                  variantIndex: idx,
                                  key: ValueKey('ada_avatar_$idx'),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    // Имя — БЕЗ тапа: раньше значок Ады менялся и по нажатию на
                    // подпись, что владелец считал багом. Теперь меняются только
                    // аватарки: здесь и слева от сообщений.
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Заголовок: «Ада Край (Cry 0.72)»
                        Text(
                          Translations.t(
                            'adaCryTitle',
                            context,
                            'Ада Край (Cry 0.72)',
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        // Строка статуса: «Ада отвечает…» — только пока идёт
                        // ответ, и «провайдер · модель» — когда она молчит.
                        // Меняется мягким кросс-фейдом, без скачков высоты.
                        AdaStatusLine(
                          busy: _busy,
                          model: _modelLabel,
                          vip: _modelLabel.trim().toLowerCase().startsWith(
                            'agnes',
                          ),
                          style:
                              theme.textTheme.labelSmall ?? const TextStyle(),
                        ),
                      ],
                    ),
                  ),
                  _buildHeaderButton(
                    icon: const AdaRoadmapIcon(),
                    tooltip: Translations.t(
                      'adaRoadmapTooltip',
                      context,
                      'Итоги Ады и дорожная карта🏍️',
                    ),
                    onTap: Haptics.light,
                    cs: cs,
                    isDark: isDark,
                  ),
                  const SizedBox(width: 4),
                  _buildHeaderButton(
                    icon: const Icon(Icons.delete_sweep_outlined),
                    tooltip: Translations.t(
                      'clearChatGesture',
                      context,
                      'Двойное удаляет последние два',
                    ),
                    onTap: _clearChat,
                    onDoubleTap: _deleteLastTwo,
                    cs: cs,
                    isDark: isDark,
                  ),
                  const SizedBox(width: 4),
                  // Свернуть чат в плавающее окошко (режим «в окне»)
                  ValueListenableBuilder<bool>(
                    valueListenable: aiFloating,
                    builder: (context, floating, _) => _buildHeaderButton(
                      icon: Icon(
                        floating
                            ? Icons.picture_in_picture_alt
                            : Icons.picture_in_picture_alt_outlined,
                      ),
                      tooltip: Translations.t(
                        'aiFloatingMode',
                        context,
                        'Режим в окне',
                      ),
                      onTap: _toggleFloating,
                      cs: cs,
                      isDark: isDark,
                    ),
                  ),
                  const SizedBox(width: 4),
                  // Крестика закрытия здесь нет: чат Ады закрывается системным
                  // «назад» или сворачиванием в плавающее окошко. Раньше справа
                  // висел третий крестик подряд — он читался как часть истории,
                  // а не как выход.
                ],
              ),
            ),
            const Divider(height: 1),
            // Закреплённые сообщения Ады — живут над чатом, не стираются
            // очисткой. Открепляются тапом на крестик.
            AnimatedSwitcher(
              duration:
                  MediaQuery.disableAnimationsOf(context) ||
                      MotionPrefs.shouldReduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 360),
              switchInCurve: Curves.easeInOutSine,
              switchOutCurve: Curves.easeInOutSine,
              transitionBuilder: (child, anim) => SizeTransition(
                sizeFactor: anim,
                alignment: Alignment.topCenter,
                child: FadeTransition(opacity: anim, child: child),
              ),
              child: _pinned.isEmpty
                  ? const SizedBox.shrink()
                  : _PinnedBar(
                      pinned: List.unmodifiable(_pinned),
                      onUnpin: _unpin,
                    ),
            ),
            // Сообщения (гаснут при очистке).
            //
            // Лента изолирована от изменений MediaQuery (RepaintBoundary +
            // MediaQuery.removeViewInsets): при поднятии/опускании клавиатуры
            // viewInsets меняются покадрово, и БЕЗ изоляции тяжёлая лента
            // (сотни сообщений) пересобиралась на каждом кадре — отсюда
            // «дёрганое тормозное» поднятие клавиатуры в чате. Теперь
            // двигается только лёгкая оболочка (Padding + Container), а лента
            // остаётся готовой текстурой.
            Expanded(
              child: MediaQuery.removeViewInsets(
                context: context,
                removeBottom: true,
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_clearCtrl, _clearPreview]),
                    builder: (context, child) =>
                        Opacity(opacity: (1.0 - _clearCtrl.value - .23 * _clearPreview.value).clamp(0.0, 1.0), child: child),
                    // Stack: лента ВСЕГДА на месте, подсказка поверх с
                    // AnimatedOpacity. БЕЗ AnimatedSwitcher — при стирании чата
                    // и при первом сообщении не мигает (не было двойного fade
                    // «лента гаснет + подсказка вспыхивает»).
                    child: AnimatedOpacity(
                      // История читается из файла уже после выезда листа. Без
                      // фейда сообщения «выскакивали» одним кадром поверх пустой
                      // ленты — вход читался дёрганым.
                      opacity: _historyLoaded ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOut,
                      child: SelectionAbove(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // Тап по пустому месту над клавиатурой сворачивает её:
                            // так же, как ручка на панели. Жесты пузырей (копия,
                            // закрепление) остаются у них.
                            GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onTap: _collapseKeyboard,
                              child: ListView.builder(
                                controller: _scrollCtrl,
                                physics: _anchorPhysics,
                                // reverse:true — индекс 0 это НИЗ чата: открытие сразу
                                // показывает последние сообщения, никаких прыжков.
                                reverse: true,
                                // В низком окне оставляем место для самих сообщений:
                                // последнее сообщение не ложится вровень с полем.
                                // Паддинг не зависит от клавиатуры — лента не
                                // пересчитывается при её анимации.
                                padding: EdgeInsets.only(
                                  left: 14,
                                  right: 14,
                                  top: 12,
                                  bottom:
                                      MediaQuery.sizeOf(context).height < 700
                                      ? 8
                                      : 116,
                                ),
                                itemCount:
                                    _messages.length +
                                    _retiredSlots +
                                    (_busy ? 1 : 0),
                                // Ключ пузыря — метка времени, а не индекс. В
                                // reverse-ленте новая реплика вставляется в 0 и
                                // сдвигает все индексы: без этого колбэка лента
                                // пересоздавала пузыри и мигала при отправке,
                                // появлении ответа и повторе.
                                findChildIndexCallback: (key) {
                                  if (key == const ValueKey('typing_slot')) {
                                    return _busy ? 0 : null;
                                  }
                                  if (key is! ValueKey<(int?, bool)>) return null;
                                  final index = rowIndexes ??= {
                                    for (var i = _messages.length - 1; i >= 0; i--)
                                      if (_messages[i].ts != null)
                                        (_messages[i].ts!, _messages[i].isUser): i,
                                  };
                                  final mi = index[key.value];
                                  if (mi == null) return null;
                                  return _retiredSlots +
                                      _messages.length -
                                      1 -
                                      mi +
                                      (_busy ? 1 : 0);
                                },
                                // Элементы уже обёрнуты в RepaintBoundary ниже;
                                // не добавляем вторую границу для каждого пузыря.
                                addRepaintBoundaries: false,
                                itemBuilder: (context, i) {
                                  if (_busy && i == 0) {
                                    final reduced =
                                        MotionPrefs.shouldReduceMotion ||
                                        MediaQuery.disableAnimationsOf(context);
                                    final indicator = _TypingIndicator(
                                      animation: reduced
                                          ? const AlwaysStoppedAnimation(0.0)
                                          : _dotsCtrl,
                                    );
                                    if (reduced) {
                                      return KeyedSubtree(
                                        key: const ValueKey('typing_slot'),
                                        child: _typingFade
                                            ? const SizedBox.shrink()
                                            : indicator,
                                      );
                                    }
                                    return AdaChatReveal(
                                      key: const ValueKey('typing_slot'),
                                      visible: !_typingFade,
                                      child: indicator,
                                    );
                                  }
                                  // Индекс в исходном массиве (0 = последнее сообщение).
                                  final row =
                                      i - (_busy ? 1 : 0) - _retiredSlots;
                                  if (row < 0) return const SizedBox.shrink();
                                  final mi = _messages.length - 1 - row;
                                  final m = _messages[mi];
                                  // Сосед ВЫШЕ в ленте (следующий по истории).
                                  final above = mi + 1 < _messages.length
                                      ? _messages[mi + 1]
                                      : null;
                                  // Анимация входа — ТОЛЬКО у сообщений, добавленных
                                  // ПОСЛЕ открытия чата (последние 3 из них). Сообщения
                                  // истории при открытии НЕ анимируются: лист уже выезжает,
                                  // и пузыри не «прыгают» поверх. Также не анимируются
                                  // старые пузыри при скролле большого чата.
                                  final msgTs = m.ts;
                                  final animate =
                                      msgTs != null && _freshTs.contains(msgTs);
                                  // Моё сообщение «прочитано», когда сразу за ним в
                                  // истории идёт ответ Ады (она обработала сообщение).
                                  // Время прочтения — метка ответа Ады.
                                  final reply = m.isUser
                                      ? AdaTurns.replyIndex(_messages, mi)
                                      : -1;
                                  final read = reply >= 0;
                                  final readAt = read
                                      ? _messages[reply].ts
                                      : null;
                                  final canRegenerate =
                                      !m.isUser && mi == latestReply;
                                  final bubbleKey = ValueKey((m.ts, m.isUser));
                                  if (m.isCallSummary) {
                                    if (animate &&
                                        !MotionPrefs.shouldReduceMotion &&
                                        !MediaQuery.disableAnimationsOf(
                                          context,
                                        )) {
                                      return AdaChatReveal(
                                        key: bubbleKey,
                                        visible: true,
                                        onEnd: () => _freshTs.remove(msgTs),
                                        child: _AdaCallRecord(message: m),
                                      );
                                    }
                                    final removing = _deleting.isNotEmpty &&
                                        _deleting.contains(AiChatStore.identity(m));
                                    final visibility = removing ? _deleteVisibility : const AlwaysStoppedAnimation<double>(1);
                                    return SizeTransition(
                                      key: bubbleKey,
                                      sizeFactor: visibility,
                                      child: FadeTransition(opacity: visibility, child: _AdaCallRecord(message: m)),
                                    );
                                  }
                                  final deleting =
                                      _deleting.isNotEmpty &&
                                      _deleting.contains(
                                        AiChatStore.identity(m),
                                      );
                                  final visibility = deleting
                                      ? _deleteVisibility
                                      : const AlwaysStoppedAnimation<double>(1);
                                  return RepaintBoundary(
                                    key: bubbleKey,
                                    child: SizeTransition(
                                      alignment: Alignment.bottomCenter,
                                      sizeFactor: visibility,
                                      child: FadeTransition(
                                        opacity: deleting
                                            ? visibility.drive(
                                                CurveTween(
                                                  curve: Curves.easeInCubic,
                                                ),
                                              )
                                            : visibility,
                                        child: _MessageBubble(
                                          composing:
                                              !m.isUser &&
                                                  _regenerating != null &&
                                                  _regenerating == m.ts
                                              ? _dotsCtrl
                                              : null,
                                          onRegenerate: canRegenerate
                                              ? () => _regenerate(m)
                                              : null,
                                          message: m,
                                          firstInGroup:
                                              above == null ||
                                              above.isUser != m.isUser,
                                          animate: animate,
                                          onRevealed: () =>
                                              _freshTs.remove(msgTs),
                                          read: read,
                                          readAt: readAt,
                                          liked: _liked.contains(_msgKey(m)),
                                          pinned: _isPinned(m),
                                          onToggleLike: () => _toggleLike(m),
                                          onCopy: () => _copyMessage(m),
                                          // Зажать аватарку Ады — закрепить/открепить (до 10).
                                          onLongPress: m.isUser
                                              ? null
                                              : () => _togglePin(m),
                                          onTogglePin: m.isUser
                                              ? null
                                              : () => _togglePin(m),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                            // Подсказка пустого чата: плавно появляется, когда
                            // сообщений нет, и гаснет при первом сообщении.
                            TweenAnimationBuilder<double>(
                              tween: Tween(
                                begin: 0.0,
                                end:
                                    _historyLoaded &&
                                        _messages.isEmpty &&
                                        !_busy
                                    ? 1.0
                                    : 0.0,
                              ),
                              duration: const Duration(milliseconds: 560),
                              curve: Curves.easeInOutSine,
                              builder: (_, opacity, child) =>
                                  Opacity(opacity: opacity, child: child),
                              child: IgnorePointer(
                                ignoring:
                                    !(_historyLoaded &&
                                        _messages.isEmpty &&
                                        !_busy),
                                // TickerMode: пока подсказка скрыта, её «дыхание»
                                // (GentleFloat) не крутится. Раньше невидимый
                                // виджет всё равно будил движок каждый кадр, и в
                                // чате с сотней сообщений это отнимало кадровое
                                // время у прокрутки и анимаций под Impeller.
                                child: TickerMode(
                                  enabled:
                                      _historyLoaded &&
                                      _messages.isEmpty &&
                                      !_busy,
                                  child: const _EmptyChatPlaceholder(),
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
            ),
            // Плашка «ИИ на курорте» (с кодом ошибки для диагностики).
            _AnimatedErrorPlaque(
              visible: _error,
              retrying: _retrying,
              errorMsg: _errorMsg,
              onRetry: _retryLast,
            ),
            // Быстрые действия: чип заполняет поле ввода шаблоном — дальше
            // локальный парсер выполнит команду мгновенно, без сети.
            _QuickChips(
              // Значки веб-поиска и контекста экрана — первые элементы
              // списка, листаются вместе с таблетками (не приклеены
              // столбом слева).
              leading: [_buildWebSearchToggle(context, theme)],
              onTap: (template) {
                _pendingTemplate = template;
                _inputCtrl.value = TextEditingValue(
                  text: template,
                  selection: TextSelection.collapsed(offset: template.length),
                );
                _expandKeyboard();
              },
            ),
            // Подсказка про лимит Ады.
            if (_quotaLeft > 0 && _quotaLeft <= 5)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
                child: Row(
                  children: [
                    const Icon(
                      Icons.auto_awesome,
                      size: 12,
                      color: Color(0xFFB06AB3),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: ClipRect(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 300),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, animation) {
                            final t = Curves.easeOutCubic.transform(
                              animation.value,
                            );
                            return FadeTransition(
                              opacity: animation,
                              child: Transform.translate(
                                offset: Offset(0, 10 * (1 - t)),
                                child: child,
                              ),
                            );
                          },
                          child: Text(
                            Translations.t(
                              'adaQuota',
                              context,
                              'Ada: N free left today',
                            ).replaceFirst('N', '$_quotaLeft'),
                            key: ValueKey('quota_$_quotaLeft'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            // «Отменить последнее действие» — появляется/исчезает плавно
            // после того, как Ада что-то создала или удалила.
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SizeTransition(
                  sizeFactor: animation,
                  alignment: AlignmentDirectional.topCenter,
                  child: child,
                ),
              ),
              child: (AiGuideService.lastAction == null || _busy)
                  ? const SizedBox.shrink(key: ValueKey('undo_none'))
                  : Padding(
                      key: const ValueKey('undo_chip'),
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: PressScale(
                          pressedScale: .83,
                          softTilt: true,
                          maxTiltAngle: .20,
                          minTapProgress: .72,
                          duration: const Duration(milliseconds: 300),
                          releaseDuration: const Duration(milliseconds: 490),
                          child: ActionChip(
                            avatar: const Icon(Icons.undo, size: 16),
                            label: TiltLabel(
                              stable: true,
                              child: Text(
                                '${Translations.t('aiUndo', context, 'Undo')}: '
                                '${AiGuideService.lastAction!.label}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            onPressed: _busy ? null : _undoLast,
                            visualDensity: VisualDensity.compact,
                            side: BorderSide(
                              color: cs.primary.withValues(alpha: 0.35),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
            // Поле ввода.
            SafeArea(
              top: false,
              // Клавиатура уже отступает лист на свою высоту: нижний системный
              // отступ в этот момент дал бы двойную щель под полем.
              bottom: MediaQuery.viewInsetsOf(context).bottom == 0,
              child: RepaintBoundary(
                // Поле имеет постоянный размер при движении IME. Отдельный
                // слой позволяет сдвигать его вместе с листом без полной
                // перерисовки поля на каждом кадре клавиатуры.
                // Listener стоит только на САМОМ ПОЛЕ: кнопки звонка и отправки
                // не должны раскрывать/сворачивать клавиатуру — они не ввод.
                // Сырой pointer-down нужен потому, что после сворачивания панели
                // первое касание поля иногда не доходило до TextField.onTap.
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 15, 14, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Listener(
                          behavior: HitTestBehavior.translucent,
                          onPointerDown: (_) {
                            if (!_keyboardOpen) _expandKeyboard();
                          },
                          // Обводка поля плавно «разгорается» при фокусе и гаснет
                          // при снятии (короткая 220мс анимация, чтобы не тормозить
                          // клавиатуру, но и не «щёлкать» цветом).
                          child: AnimatedBuilder(
                            animation: _focusAnim,
                            builder: (context, child) {
                              final t = Curves.easeOutCubic.transform(
                                _focusAnim.value,
                              );
                              final field = Container(
                                clipBehavior: Clip.antiAlias,
                                decoration: BoxDecoration(
                                  color: cs.surfaceContainerHigh.withValues(
                                    alpha: theme.brightness == Brightness.dark
                                        ? 0.70
                                        : 0.85,
                                  ),
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(
                                    color: Color.lerp(
                                      cs.outlineVariant.withValues(alpha: 0.45),
                                      cs.primary.withValues(alpha: 0.75),
                                      t,
                                    )!,
                                    width: 1.5 + t * 0.4,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha:
                                            theme.brightness == Brightness.dark
                                            ? 0.16
                                            : 0.05,
                                      ),
                                      blurRadius: 10,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: child,
                              );
                              return AdaSnow(child: field);
                            },
                            // Поле растёт и сжимается по строке за раз. Без
                            // AnimatedSize высота TextField менялась кадром —
                            // на переносе строки поле «прыгало». Нижний край
                            // плашки стоит на месте, поэтому растёт вверх.
                            child: AnimatedSize(
                              // Follow the moving top edge. Bottom alignment put the
                              // paragraph at its final Y on the first frame of a wrap.
                              duration: const Duration(milliseconds: 345),
                              reverseDuration: const Duration(
                                milliseconds: 305,
                              ),
                              curve: Curves.easeInOutSine,
                              alignment: Alignment.topCenter,
                              clipBehavior: Clip.hardEdge,
                              child: Stack(
                                children: [
                                  // Каждую букву рисует SmoothTyping: она проявляется
                                  // из пустоты и плавно гаснет при стирании. Само поле
                                  // ниже — обычный редактор системной клавиатуры: оно
                                  // отвечает за каретку, выделение и ввод.
                                  AnimatedOpacity(
                                    key: const ValueKey('ada_draft_fade'),
                                    duration:
                                        MotionPrefs.shouldReduceMotion ||
                                            MediaQuery.disableAnimationsOf(
                                              context,
                                            )
                                        ? Duration.zero
                                        : const Duration(milliseconds: 165),
                                    curve: Curves.easeInOutSine,
                                    opacity:
                                        _preparingSend &&
                                            _departingDraft != null
                                        ? 0
                                        : 1,
                                    child: SmoothTyping(
                                      ghosts: !_preparingSend,
                                      controller: _inputCtrl,
                                      smoothCursor: true,
                                      cursorColor: cs.primary,
                                      style: TextStyle(
                                        fontSize: 18,
                                        height: 1.4,
                                        color: cs.glassText,
                                      ),
                                      builder: (style) => SmoothCaret(
                                        followEnd: _inputCtrl,
                                        builder: (context, caret) => TextField(
                                          scrollController: caret,
                                          style: style,
                                          magnifierConfiguration:
                                              TextMagnifierConfiguration
                                                  .disabled,
                                          controller: _inputCtrl,
                                          focusNode: _inputFocus,
                                          // Ввод идёт своей панелью, поэтому системный
                                          // IME не поднимается: поле остаётся только
                                          // кареткой и выделением.
                                          readOnly: true,
                                          showCursor:
                                              !SmoothTyping.animatedCaret(
                                                context,
                                              ),
                                          selectionControls: SmoothTyping.balls(
                                            context,
                                          ),
                                          onTap: _expandKeyboard,
                                          textInputAction: TextInputAction.send,
                                          onSubmitted: (_) => _send(),
                                          minLines: 1,
                                          maxLines: 4,
                                          maxLength: 13000,
                                          inputFormatters: [
                                            WideDashFormatter(),
                                          ],
                                          spellCheckConfiguration:
                                              SpellCheckConfiguration.disabled(),
                                          enableSuggestions: false,
                                          autocorrect: false,
                                          // Своё меню: в readOnly-поле
                                          // системное не показывает «Вставить».
                                          contextMenuBuilder:
                                              (context, editor) => _callActive
                                              ? const SizedBox.shrink()
                                              : adaInputContextMenuBuilder(
                                                  context,
                                                  editor,
                                                ),
                                          scrollPadding: EdgeInsets.zero,
                                          cursorOpacityAnimates: true,
                                          decoration: InputDecoration(
                                            counterText: '',
                                            border: InputBorder.none,
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                  horizontal: 18,
                                                  vertical: 12,
                                                ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  // Плавная подсказка модели: гаснет, когда
                                  // начинаешь вводить, и мягко возвращается, когда
                                  // поле пустое — вместо резкого щелчка.
                                  IgnorePointer(
                                    child: ValueListenableBuilder<bool>(
                                      valueListenable: _inputEmpty,
                                      builder: (context, empty, _) =>
                                          AnimatedOpacity(
                                            opacity: empty && !_preparingSend
                                                ? 1.0
                                                : 0.0,
                                            duration: Duration(
                                              milliseconds: empty ? 520 : 120,
                                            ),
                                            curve: Curves.easeInOutSine,
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 18,
                                                    vertical: 12,
                                                  ),
                                              child: Text(
                                                Translations.t(
                                                  'aiGuideHint',
                                                  context,
                                                  'Модель AloeShat 2.1?',
                                                ),
                                                style: TextStyle(
                                                  fontSize: 18,
                                                  height: 1.4,
                                                  color: cs.onSurfaceVariant
                                                      .withValues(alpha: 0.8),
                                                ),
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
                      const SizedBox(width: 8),
                      // The button changes with the overlay; keep its ink
                      // animation from repainting the chat behind the fade.
                      RepaintBoundary(
                        child: ValueListenableBuilder<AdaCallUiState>(
                          valueListenable: _callUi,
                          builder: (_, ui, _) => AdaCallButton(
                            active: ui.active,
                            enabled: _callToneReady && !_busy && !_preparingSend,
                            waitingForVoice: !_callToneReady,
                            onTap: _startCall,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _SendButton(busy: _busy, onTap: () => _send()),
                    ],
                  ),
                ),
              ),
            ),
            // The input itself reopens the keyboard. Leave no collapsed bar.
            InlineKeyboardShelf(
              showHandle: false,
              sentenceInput: _inputCtrl,
              keyHeight: ((MediaQuery.sizeOf(context).height - 420) / 6).clamp(
                30.0,
                46.0,
              ),
              open: _keyboardOpen,
              onExpand: _expandKeyboard,
              onCollapse: _collapseKeyboard,
              onChar: _insertChar,
              onBackspace: _backspace,
              onSpace: _space,
            ),
          ],
        ),
        // Голосовой звонок — поверх тела чата. Лента и поле ввода остаются
        // под ним; частичные результаты речи перерисовывают только оверлей.
        Positioned.fill(
          child: AdaCallTransition(
            state: _callUi,
            child: AdaCallOverlay(
              key: const ValueKey('ada_call_overlay'),
              state: _callUi,
              onMute: _toggleMute,
              onEnd: () => _endCall(),
              onRetry: _retryCall,
              onInterrupt: () => unawaited(_interruptCallSpeech()),
            ),
          ),
        ),
      ],
    );
  }
}

/// Подсказка в пустом чате: ПО ЦЕНТРУ, две строки жирным, с переводом.
/// Под текстом — горячий стрик общения с Адой (мелкий огонёк с числом
/// дней подряд): не мусорит в шапке, живёт только в пустом чате.

/// Строка статуса под именем Ады.
///
/// Пока идёт ответ — «Ада отвечает…»; когда она молчит — «провайдер ·
/// модель». Высота фиксирована, поэтому шапка не прыгает при смене строки,
/// а сама смена идёт кросс-фейдом: без «скачущего статуса», на который
/// владелец жаловался в прошлых сборках.
class AdaStatusLine extends StatelessWidget {
  final bool busy;
  final String model;
  final TextStyle style;

  /// Свой ключ Agnes: VIP-таблетка стоит в одной строке с моделью.
  final bool vip;

  const AdaStatusLine({
    super.key,
    required this.busy,
    required this.model,
    required this.style,
    this.vip = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = busy
        ? Translations.t('adaReplying', context, 'Ада отвечает…')
        : model;
    final showVip = vip && !busy && text.isNotEmpty;
    return SizedBox(
      height: 16,
      child: ClipRect(
        child: AnimatedSwitcher(
          duration: MotionPrefs.shouldReduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 340),
          switchInCurve: Curves.easeInOutCubic,
          switchOutCurve: Curves.easeInOutCubic,
          layoutBuilder: (current, previous) => Stack(
            alignment: AlignmentDirectional.centerStart,
            children: [...previous, ?current],
          ),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.35),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: text.isEmpty
              ? const SizedBox.shrink(key: ValueKey('ada_status_empty'))
              : Row(
                  key: ValueKey('$busy|$text|$showVip'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.copyWith(
                          fontSize: 11,
                          color: cs.onSurfaceVariant.withValues(alpha: 0.72),
                        ),
                      ),
                    ),
                    if (showVip) ...[
                      const SizedBox(width: 4),
                      const AdaVipBadge(),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

class _AdaPortraitSwitch extends StatelessWidget {
  const _AdaPortraitSwitch({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: .67,
    child: AnimatedSwitcher(
      duration:
          MotionPrefs.shouldReduceMotion ||
              MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 780),
      switchInCurve: Curves.easeInOutSine,
      switchOutCurve: Curves.easeInOutSine,
      layoutBuilder: (current, old) => Stack(
        alignment: Alignment.center,
        children: [if (old.isNotEmpty) old.last, ?current],
      ),
      transitionBuilder: (portrait, fade) => FadeTransition(
        opacity: fade,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, .035),
            end: Offset.zero,
          ).animate(fade),
          child: RepaintBoundary(child: portrait),
        ),
      ),
      child: child,
    ),
  );
}
