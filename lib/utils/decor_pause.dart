import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Признак «поверх экрана лежит модальный слой»: нижний лист, диалог, меню,
/// всплывающее окно выбора.
///
/// Зачем отдельный флаг. Flutter сам гасит тикеры у роутов, которые целиком
/// накрыты НЕПРОЗРАЧНЫМ роутом, — но `PopupRoute` (а это и
/// `ModalBottomSheetRoute`, и диалоги) непрозрачным не считается: под листом
/// видно затемнённый экран. Поэтому вечные декоративные циклы продолжали
/// тикать под открытой модалкой и перерисовывали полноэкранные слои, которых
/// никто не видит. На слабом GPU это ровно те кадры, что попадают в отчёт
/// «тормозит: ModalBottomSheetRoute».
///
/// Пауза безопасна для картинки: контроллеры не сбрасываются, а значения
/// берутся из абсолютного `elapsed` (см. `AmbientVsync`), поэтому после
/// закрытия модалки движение продолжается без рывка.
final ValueNotifier<bool> decorCoveredByModal = ValueNotifier<bool>(false);

/// Признак «пользователь сейчас листает список».
///
/// Зачем. Декор (фон, медальоны, блики) тикает непрерывно, и каждый его тик —
/// это полноэкранный кадр: перерисовка живого фона плюс пересборка сцены.
/// Пока палец тянет список, тот же GPU нужен самому списку. На слабом
/// телефоне эти две работы складываются, и прокрутка читается как
/// «подтормаживание» даже когда кадр формально влезает в бюджет.
///
/// Пауза не видна: значения декора берутся из абсолютного `elapsed`
/// (см. `AmbientVsync`), поэтому после конца прокрутки движение продолжается
/// с того места, где должно быть, без рывка.
final ValueNotifier<bool> decorScrolling = ValueNotifier<bool>(false);

/// Декор можно не тикать: он под модалкой или поверх идёт прокрутка.
bool get decorPaused => decorCoveredByModal.value || decorScrolling.value;

/// Ловит прокрутку во всём приложении и держит [decorScrolling].
///
/// Вешается один раз над навигатором: списки живут в разных ветках дерева, и
/// подписываться на каждый — значит однажды забыть новый экран.
class DecorPauseOnScroll extends StatefulWidget {
  final Widget child;

  const DecorPauseOnScroll({super.key, required this.child});

  @override
  State<DecorPauseOnScroll> createState() => _DecorPauseOnScrollState();
}

class _DecorPauseOnScrollState extends State<DecorPauseOnScroll> {
  Timer? _release;

  @override
  void dispose() {
    _release?.cancel();
    decorScrolling.value = false;
    super.dispose();
  }

  void _hold() {
    if (!decorScrolling.value) decorScrolling.value = true;
    // Снимаем паузу и по тишине, а не только по `ScrollEndNotification`:
    // конца прокрутки можно не дождаться (список ушёл с экрана вместе с
    // маршрутом, жест перехвачен, инерция оборвалась). Тогда флаг висел бы
    // до перезапуска приложения, и ВЕСЬ декор — медальоны, свечение, значок
    // отправки — стоял бы намертво.
    _scheduleRelease();
  }

  /// Прокрутка кончилась. Небольшая задержка: между инерционными
  /// «порциями» бывают мгновенные паузы, и дёргать декор на каждой —
  /// значит вернуть ровно тот рваный темп, от которого уходили.
  void _scheduleRelease() {
    _release?.cancel();
    _release = Timer(const Duration(milliseconds: 400), () {
      if (mounted) decorScrolling.value = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n is ScrollStartNotification ||
            n is ScrollUpdateNotification ||
            n is OverscrollNotification) {
          _hold();
        } else if (n is ScrollEndNotification) {
          _scheduleRelease();
        }
        return false;
      },
      child: widget.child,
    );
  }
}
