import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import '../l10n/translations.dart';
import '../models/habit.dart';
import 'json_file.dart';
import 'notification_service_instance.dart';
import 'score_service.dart';
import 'settings_service.dart';

class HabitService extends ChangeNotifier {
  static final HabitService _instance = HabitService._();
  factory HabitService() => _instance;
  HabitService._();

  List<Habit> _habits = [];
  String? _snapshot;
  bool _loaded = false;
  static const _key = 'habits';

  List<Habit> get habits => List.unmodifiable(_habits);

  /// Данные уже загружены с диска (в main() до первого кадра).
  bool get isLoaded => _loaded;

  /// Текущий момент по Москве (UTC+3, без DST). Все сравнения
  /// «отмечено сегодня» идут через него, чтобы галочка сбрасывалась
  /// ровно в 00:00 МСК независимо от часового пояса телефона.
  static DateTime mskNow() =>
      DateTime.now().toUtc().add(const Duration(hours: 3));

  /// Дата по Москве (без времени).
  static DateTime mskToday() {
    final m = mskNow();
    return DateTime(m.year, m.month, m.day);
  }

  /// Перепроверяет в памяти флаг doneToday на основе MSK-даты.
  /// Вызывается из app-resume (главный state) — если пользователь
  /// оставил приложение открытым через полночь, галочки сбросятся
  /// корректно даже без перезапуска процесса.
  void normalizeIfDayChanged() {
    if (!_loaded) return;
    bool changed = false;
    final out = <Habit>[];
    for (final h in _habits) {
      final n = _normalizeForToday(h);
      // Сравниваем и стрик, и ДАТУ: _normalizeForToday чинит «осиротевший»
      // streak>0 без lastDoneDate и «сироту» streak=0 с датой-сегодня
      // (след старого бага снятия галочки) — и этот ремонт тоже должен
      // записаться на диск.
      if (n.doneToday != h.doneToday ||
          n.streak != h.streak ||
          n.bestStreak != h.bestStreak ||
          n.lastDoneDate != h.lastDoneDate) {
        changed = true;
      }
      out.add(n);
    }
    if (!changed) return;
    _habits = out;
    notifyListeners();
    _save();
  }

  /// Серия, которую честно показывать СЕЙЧАС. Нормализация обычно успевает
  /// раньше, но карточка не должна показывать мёртвый стрик ни одного кадра:
  /// если после последней отметки пропущен хотя бы один «положенный» день,
  /// цепочка оборвана и счётчик читается как 0 — даже если таймер смены дня
  /// ещё не сработал или экран собран из устаревшего состояния.
  int displayStreak(Habit h) {
    if (h.lastDoneDate == null || h.streak <= 0) return 0;
    final today = mskToday();
    final last = h.lastDoneDate!;
    final todayUtc = DateTime.utc(today.year, today.month, today.day);
    final lastUtc = DateTime.utc(last.year, last.month, last.day);
    if (lastUtc.isAfter(todayUtc)) return 0;
    if (lastUtc == todayUtc) return h.streak;
    return _missedDueDays(lastUtc, todayUtc, h.activeDays) > 0 ? 0 : h.streak;
  }

  /// Сбрасывает doneToday, если привычка НЕ была отмечена по Москве
  /// сегодня. Пропущенный день завершает серию, сохраняя рекорд.
  Habit _normalizeForToday(Habit h) {
    if (h.lastDoneDate == null) {
      // Никогда не отмечалась (или был сброс стрика). Флага doneToday
      // быть не должно. Плюс ремонт «осиротевшего» стрика: streak>0 без
      // lastDoneDate — мёртвые данные (старая версия/импорт). Если их не
      // обнулить, первая же отметка «оживит» старый счётчик и стрик
      // поведёт себя так, будто сброса не было. Обнуляем честно, чтобы
      // первая отметка начала новую серию с 1 (см. тест 'осиротевший стрик').
      return h.copyWith(doneToday: false, streak: 0);
    }
    final today = mskToday();
    final lastDay = DateTime(
      h.lastDoneDate!.year,
      h.lastDoneDate!.month,
      h.lastDoneDate!.day,
    );
    if (today.year == lastDay.year &&
        today.month == lastDay.month &&
        today.day == lastDay.day) {
      // «Осиротевший» след старого бага: дата — сегодня, но стрик 0 и
      // галочка снята. Такое состояние оставлял старый код снятия (null
      // в lastDoneDate игнорировался copyWith): пользователь снял галочку,
      // стрик обнулился, а дата осталась «сегодня». Если его не починить,
      // следующая отметка застрянет в ветке re-mark со стриком 0 —
      // «снял галочку — стрик умер». Возвращаем честное состояние
      // «не отмечено»: дата стирается, отметка пойдёт по ветке «первая»
      // (стрик = 1). Нормальное состояние re-mark (doneToday + streak>=1)
      // не трогаем.
      if (!h.doneToday && h.streak <= 0) {
        return h.copyWith(lastDoneDate: null);
      }
      return h;
    }
    final todayUtc = DateTime.utc(today.year, today.month, today.day);
    final lastDayUtc = DateTime.utc(lastDay.year, lastDay.month, lastDay.day);
    final missedDue = _missedDueDays(lastDayUtc, todayUtc, h.activeDays);
    if (lastDayUtc.isAfter(todayUtc)) {
      return h.copyWith(doneToday: false, streak: 0, lastDoneDate: null);
    }
    final record = h.type == 'good' ? h.record : h.bestStreak;
    if (missedDue > 0) {
      return h.copyWith(
        doneToday: false,
        bestStreak: record,
        streak: 0,
        lastDoneDate: null,
      );
    }
    return h.copyWith(doneToday: false, bestStreak: record);
  }

  /// Сброс состояния для тестов: без него синглтон «перетекает»
  /// между тестами (JsonFile в тестах не читается, load() оставляет
  /// старые привычки в памяти).
  @visibleForTesting
  Future<void> debugClear() async {
    _habits = [];
    _snapshot = null;
    _loaded = false;
    // Reset JSON file cache so next load starts fresh
    await JsonFile.remove(_key);
  }


  /// «Сбросить всё» из настроек: удаляем и файл, и память. Одного удаления
  /// файла мало — [load] на пустом файле оставляет прежний список в памяти,
  /// и синглтон после refreshApp показал бы старые записи.
  Future<void> resetAll() async {
    _habits = [];
    _snapshot = null;
    _loaded = false;
    notifyListeners();
    await JsonFile.remove(_key);
  }

  Future<void> load() async {
    List<Habit>? normalized;
    final raw = await JsonFile.read(_key);
    _snapshot = raw;
    if (raw != null && raw.isNotEmpty) {
      normalized = habitsFromJson(raw).map(_normalizeForToday).toList();
    }
    _habits = normalized ?? _habits;
    // _loaded должен стать true ДО _save(), иначе _save() выйдет по гарду
    // и нормализованное состояние не запишется на диск.
    _loaded = true;
    _normalizeOrder();
    if (normalized != null) {
      // фиксируем нормализацию один раз, чтобы при следующем запуске не считать diff заново
      await _save();
    }
    notifyListeners();
  }

  Future<void> _save() async {
    if (!_loaded) return;
    final value = habitsToJson(_habits);
    if (_snapshot != null && value == _snapshot) return;
    // Ретрай по конфликту и обязательное принятие снимка — здесь была
    // причина «метка сохранения есть, а правки нет». Если между load() и
    // записью файл менялся (импорт/бэкап, второй движок с плавающим
    // окошком), старая база давала конфликт слияния на том же поле,
    // исключение улетало в необработанный future (экран правки не ждёт
    // сохранения), и правка молча пропадала. Снимок при этом не двигался,
    // поэтому каждая следующая запись конфликтовала так же — «автосохранение
    // не работает вообще».
    final resolved = await JsonFile.writeWithSnapshotRetrying(
      _key,
      value,
      _snapshot,
    );
    _snapshot = resolved;
    if (resolved != value) {
      // Слияние добавило чужие изменения: принимаем их в память, иначе
      // следующая запись снова пошла бы от устаревшего состояния.
      _habits = habitsFromJson(resolved).map(_normalizeForToday).toList();
      _normalizeOrder();
      notifyListeners();
    }
  }

  /// Keeps pinned habits at the top of the list while preserving the
  /// user-defined relative order inside each group.
  ///
  /// Вредную привычку закрепить нельзя: «закрепить» — значит держать перед
  /// глазами, а перед глазами держат то, что хотят сделать. Флаг снимается
  /// здесь же, иначе он остался бы висеть в файле и привычка вернулась бы на
  /// верх после перезагрузки.
  void _normalizeOrder() {
    final pinned = <Habit>[];
    final unpinned = <Habit>[];
    for (final h in _habits) {
      if (h.pinned && h.type != 'good') h.pinned = false;
      if (h.pinned) {
        pinned.add(h);
      } else {
        unpinned.add(h);
      }
    }
    _habits = [...pinned, ...unpinned];
  }

  /// Детерминированный id уведомления привычки (10000–16383): от него
  /// откладываются 8 слотов — 0 = «каждый день», 1–7 = дни недели.
  static int _notifBase(String habitId) => 10000 + (habitId.hashCode & 0x3fff);

  Future<void> add(Habit habit, {int? index}) async {
    // Нормализуем на входе, как это делает load()/toggle(): иначе привычка,
    // пришедшая из формы, импорта или ИИ, встаёт в список с «мёртвым»
    // стриком (streak>0 при пропущенном дне) и живёт так до следующего
    // load() — «часть счётчиков сбросилась, часть нет».
    final normalized = _normalizeForToday(habit);
    final targetIndex = index == null
        ? _habits.length
        : math.max(0, math.min(index, _habits.length));
    _habits.insert(targetIndex, normalized);
    _normalizeOrder();
    notifyListeners();
    await _save();
    await _scheduleReminder(normalized);
  }

  Future<void> remove(String id) async {
    _habits.removeWhere((h) => h.id == id);
    notifyListeners();
    await _save();
    await cancelReminderFor(id);
  }

  Future<void> toggle(String id) async {
    final idx = _habits.indexWhere((h) => h.id == id);
    if (idx == -1) return;
    final h = _normalizeForToday(_habits[idx]);

    // Отметка уже стоит за сегодня — ниже снимаем её (ветка h.doneToday).
    // Снятие откатывает сегодняшний день: стрик уменьшается на 1
    // («минус один кружок»), дата возвращается к дню по расписанию.
    if (h.doneToday) {
      // Снимаем отметку «сегодня»: галочка прячется, стрик укорачивается
      // на 1 («минус один кружок» в карточке) — сегодняшний день больше не
      // засчитан. Возвращаем предыдущий плановый день (а если стрик
      // обнулился — на null, точки пропадают).
      if (h.type == 'good' && h.streak > 0) {
        final newStreak = h.streak - 1;
        final today = mskToday();
        var previous = DateTime(today.year, today.month, today.day - 1);
        for (var back = 2; back <= 7 && h.activeDays.isNotEmpty &&
            !h.activeDays.contains(previous.weekday); back++) {
          previous = DateTime(today.year, today.month, today.day - back);
        }
        _habits[idx] = h.copyWith(
          doneToday: false,
          streak: newStreak,
          lastDoneDate: newStreak > 0 ? previous : null,
        );
      } else {
        _habits[idx] = h.copyWith(doneToday: false);
      }
      _normalizeOrder();
      notifyListeners();
      await _save();
      return;
    }

    // Ставим отметку «сегодня». newStreak/newLastDate получают
    // разумные дефолты — все реальные ветки (ниже) их перебивают,
    // а Dart-овский анализатор определённого присвоения видит, что
    // переменные уже присвоены и не требует завершающего else.
    final today = mskToday();
    int newStreak = h.streak;
    DateTime newLastDate = today;

    if (h.type != 'good') {
      // Вредная привычка: цепочки нет, только фикс даты.
      newStreak = h.streak;
      newLastDate = today;
    } else if (h.lastDoneDate == null) {
      // Первая в жизни отметка: streak начинается с 1.
      newStreak = 1;
      newLastDate = today;
    } else if (_sameLocalDay(h.lastDoneDate!, today)) {
      // Re-mark в тот же день: стрик и lastDone уже учтены. Защита от
      // «осиротевшего» состояния (streak 0 + дата сегодня): если стрик
      // упал до нуля, а дата осталась — отметка сегодня означает минимум
      // 1 день цепочки, иначе стрик навсегда застревает на нуле.
      newStreak = h.streak < 1 ? 1 : h.streak;
      newLastDate = h.lastDoneDate!;
    } else {
      // Соседний день или пропуск. Сравниваем через UTC-midnight,
      // а не LOCAL, чтобы расчёт не плавал вокруг 00:00 в часовых
      // поясах вроде UTC-10..UTC+14 (раньше .inDays мог округлить
      // 23-часовой или 25-часовой гэп к 0, и код считал, что
      // «уже отмечено сегодня» → стрик молча оставался прежним).
      final todayDayUtc = DateTime.utc(today.year, today.month, today.day);
      final lastDayUtc = DateTime.utc(
        h.lastDoneDate!.year,
        h.lastDoneDate!.month,
        h.lastDoneDate!.day,
      );
      final gap = todayDayUtc.difference(lastDayUtc).inDays;
      // СТРОГОЕ ПРАВИЛО: стрик продолжается ТОЛЬКО пока ни один
      // «положенный» день не пропущен. Пропуск хотя бы одного такого
      // дня (missedDue >= 1) обрывает цепочку — новая серия стартует с 1.
      // Для ежедневных привычек это значит: пропуск 1 дня = сброс.
      // Для расписаний (activeDays) «положен» только свой день недели,
      // поэтому пропуск чужих дней НЕ рвёт стрик.
      final missedDue = _missedDueDays(lastDayUtc, todayDayUtc, h.activeDays);
      if (gap <= 0) {
        // Защита от глитча часовых поясов: дата в будущем или та же.
        newStreak = h.streak;
        newLastDate = h.lastDoneDate!;
      } else if (missedDue == 0) {
        // Все «положенные» дни между последней отметкой и сегодня
        // выполнены — цепочка продолжает расти.
        newStreak = h.streak + 1;
        newLastDate = today;
      } else {
        // Пропущен хотя бы 1 «положенный» день (missedDue >= 1) —
        // цепочка оборвана, новая серия начинается с 1.
        newStreak = 1;
        newLastDate = today;
      }
    }

    _habits[idx] = h.copyWith(
      doneToday: true,
      streak: newStreak,
      lastDoneDate: newLastDate,
    );
    _normalizeOrder();
    notifyListeners();
    await _save();
    // Очки за отметку: за хорошую привычку — по длине стрика (дольше серия,
    // больше награда), за вредную — фиксированно. Только ПРИБАВЛЯЕМ: снятие
    // отметки копилку не трогает, достижения не отбираем.
    if (h.type == 'good') {
      await ScoreService().award(ScoreKind.habit, math.max(1, newStreak));
    } else {
      await ScoreService().award(ScoreKind.habit);
    }
  }

  static bool _sameLocalDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Сколько «положенных» дней пропущено МЕЖДУ последней отметкой и
  /// сегодня (границы не считаются: lastDay уже отмечен, today
  /// отмечается прямо сейчас). Для привычек без activeDays «положен»
  /// каждый день — результат = календарный gap − 1. Для привычек с
  /// расписанием считаются только дни, чей weekday входит в activeDays.
  /// Loop ограничен 366 итерациями: за год каждый weekday встречается,
  /// дальнейший подсчёт не имеет смысла.
  static int _missedDueDays(
    DateTime lastDayUtc,
    DateTime todayUtc,
    List<int> activeDays,
  ) {
    if (activeDays.isEmpty) {
      return todayUtc.difference(lastDayUtc).inDays - 1;
    }
    var missed = 0;
    var d = lastDayUtc.add(const Duration(days: 1));
    for (var i = 0; i < 366 && d.isBefore(todayUtc); i++) {
      if (activeDays.contains(d.weekday)) missed++;
      d = d.add(const Duration(days: 1));
    }
    return missed;
  }

  Future<void> update(Habit habit) async {
    final idx = _habits.indexWhere((h) => h.id == habit.id);
    if (idx != -1) {
      // Нормализуем, как load()/toggle(): форма редактирования присылает
      // привычку с прежними streak/lastDoneDate, и без этого «мёртвая»
      // серия (пропущен положенный день) сохранялась бы на диск и висела
      // до следующей загрузки — рассинхрон сброса между привычками.
      // Resolve missed days under the old schedule before applying edits.
      final previous = _normalizeForToday(_habits[idx]);
      final unchangedMark = habit.lastDoneDate == _habits[idx].lastDoneDate &&
          habit.streak == _habits[idx].streak;
      final normalized = _normalizeForToday(habit.copyWith(
        bestStreak: math.max(previous.bestStreak, habit.bestStreak),
        streak: unchangedMark ? previous.streak : habit.streak,
        lastDoneDate: unchangedMark ? previous.lastDoneDate : habit.lastDoneDate,
      ));
      _habits[idx] = normalized;
      _normalizeOrder();
      notifyListeners();
      await _save();
      await cancelReminderFor(normalized.id);
      await _scheduleReminder(normalized);
    }
  }

  /// Планирует напоминание «Вспомнить всё» для привычки (если задано
  /// время): каждый день или по выбранным дням недели.
  Future<void> _scheduleReminder(Habit h, {String? lang}) async {
    final time = h.reminderTime;
    if (time == null || !time.contains(':')) return;
    final parts = time.split(':');
    final hour = int.tryParse(parts[0]) ?? 8;
    final minute = int.tryParse(parts[1]) ?? 0;
    final base = _notifBase(h.id);
    // Текст напоминания в списке привычек НЕ показываем — он живёт
    // в самом уведомлении: если задан «текст напоминания», показываем
    // его, иначе стандартное «Пора вспомнить: <имя>».
    // Язык можно передать готовым: rescheduleAllReminders читает настройки
    // один раз на весь проход, а не по разу на каждую привычку.
    final String resolvedLang;
    if (lang != null) {
      resolvedLang = lang;
    } else {
      var code = 'ru';
      try {
        code = await SettingsService.loadLanguageCode();
      } catch (_) {}
      resolvedLang = code;
    }
    final custom = h.reminderText?.trim();
    final body = (custom != null && custom.isNotEmpty)
        ? custom
        : Translations.tFor(
            resolvedLang,
            'habitReminderBody',
            'Пора вспомнить: {name}',
          ).replaceAll('{name}', h.name);
    final localTitle = _reminderTitle(h.name, resolvedLang);
    if (h.activeDays.isEmpty) {
      await notificationService.scheduleHabitReminder(
        base,
        0,
        hour,
        minute,
        localTitle,
        body,
        payload: 'habit:${h.id}',
      );
    } else {
      // Дни недели независимы (у каждого свой id) — планируем параллельно:
      // по очереди это до семи round-trip к плагину на одну привычку.
      await Future.wait([
        for (final day in h.activeDays)
          notificationService.scheduleHabitReminder(
            base + day,
            day,
            hour,
            minute,
            localTitle,
            body,
            payload: 'habit:${h.id}',
          ),
      ]);
    }
  }

  /// Отменяет все напоминания привычки (все слоты).
  Future<void> cancelReminderFor(String habitId) async {
    final base = _notifBase(habitId);
    // Слоты независимы: восемь отмен разом, а не восемь ожиданий подряд.
    // cancelReminder глушит свои ошибки, поэтому Future.wait не падает.
    await Future.wait([
      for (var d = 0; d <= 7; d++) notificationService.cancelReminder(base + d),
    ]);
  }

  /// Перепланирует напоминания всех привычек (старт приложения / возврат
  /// из фона) — система могла потерять их, пока приложение не работало.
  Future<void> rescheduleAllReminders() async {
    if (!_loaded) await load();
    if (_habits.isEmpty) return;
    var lang = 'ru';
    try {
      lang = await SettingsService.loadLanguageCode();
    } catch (_) {}
    // Привычки друг от друга не зависят (у каждой свой диапазон id), а
    // вызовов плагина здесь 8N+; последовательный проход на возврате из
    // фона складывался в заметную паузу. Внутри привычки порядок прежний:
    // сначала отмена, потом планирование.
    await Future.wait(_habits.map((h) => _rescheduleOne(h, lang)));
  }

  Future<void> _rescheduleOne(Habit h, String lang) async {
    await cancelReminderFor(h.id);
    await _scheduleReminder(h, lang: lang);
  }

  /// Заголовок напоминания в локали приложения.
  static String _reminderTitle(String habitName, String lang) {
    final prefix = lang == 'ru'
        ? 'Вспомнить всё'
        : lang == 'fr'
        ? 'Rappelle-toi'
        : 'Remember';
    return '$prefix 🌱 $habitName';
  }

  Future<void> reorder(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _habits.length) return;
    if (newIndex < 0 || newIndex > _habits.length) return;
    final destination = newIndex == _habits.length ? newIndex - 1 : newIndex;
    if (oldIndex == destination) return;
    // Pinned-привычки живут в начале списка. Не-pinned, которую пытаются
    // перетащить в pinned-зону (выше), не пускаем: порядок pinned сохранён.
    // Pinned между собой переставляются свободно.
    final pinnedCount = _habits.where((h) => h.pinned).length;
    if (!_habits[oldIndex].pinned && destination < pinnedCount) return;
    // The UI uses ReorderableListView.onReorderItem, which already gives
    // newIndex for the list after the dragged item is removed.
    final item = _habits.removeAt(oldIndex);
    _habits.insert(destination, item);
    _normalizeOrder();
    notifyListeners();
    await _save();
  }

  Future<void> forceSave() async {
    await _save();
  }
}
