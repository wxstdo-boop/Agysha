// Отчёты, стрик Ады, похвалы: тексты, уходящие в чат.

part of 'ai_guide_service.dart';

/// Пересчитывает стрик из сохранённого состояния: если последний раз
/// писали сегодня или вчера — стрик жив; если был перерыв — 0.
Future<void> _loadAdaStreakImpl() async {
  try {
    final last = globalPrefs.getString(AiGuideService._adaStreakLastKey);
    final count = globalPrefs.getInt(AiGuideService._adaStreakKey) ?? 0;
    if (last == null || count <= 0) {
      AiGuideService.adaStreak.value = 0;
      return;
    }
    final today = localDayKey();
    final yesterday = localDayKey(
      DateTime.now().subtract(const Duration(days: 1)),
    );
    AiGuideService.adaStreak.value = (last == today || last == yesterday)
        ? count
        : 0;
  } catch (_) {
    AiGuideService.adaStreak.value = 0;
  }
}

/// Вызывается при каждом сообщении пользователя. Растит стрик один раз
/// в день (первое сообщение нового дня). Когда стрик вырос (≥2 дней),
/// возвращает горячую фразу для чата — вызывающий код вставляет её сам,
/// чтобы сообщение не перечитывалось из файла и не терялось.
Future<String?> _bumpAdaStreakImpl() async {
  try {
    final today = localDayKey();
    final last = globalPrefs.getString(AiGuideService._adaStreakLastKey);
    final count = globalPrefs.getInt(AiGuideService._adaStreakKey) ?? 0;
    var newCount = count;
    var grew = false;
    if (last == today) {
      // Уже писали сегодня — стрик не растёт.
    } else if (last ==
        localDayKey(DateTime.now().subtract(const Duration(days: 1)))) {
      newCount = count + 1;
      grew = true;
    } else {
      newCount = 1;
      grew = true;
    }
    await globalPrefs.setString(AiGuideService._adaStreakLastKey, today);
    await globalPrefs.setInt(AiGuideService._adaStreakKey, newCount);
    AiGuideService.adaStreak.value = newCount;
    // Очки за общение с Адой: каждое сообщение пользователя. Плюс отметка
    // активного дня — «зашёл и поговорил» тоже считается достижением.
    await ScoreService().award(ScoreKind.ai);
    await ScoreService().markActiveDay();
    if (grew && newCount >= 2) {
      final lang = await SettingsService.resolveLanguageCode();
      return adaStreakLine(newCount, ru: lang == 'ru');
    }
    return null;
  } catch (_) {
    return null;
  }
}

/// Дописывает сообщения в файл истории чата (до 1000, как в UI).
/// Сама запись с повтором после гонки — в [AiGuideService._appendChatMessages].
Future<void> _appendToChatHistory(List<AiMessage> msgs) =>
    AiGuideService._appendChatMessages(msgs);

String adaMorningGreeting(String plan, int day) {
  const starts = [
    'Доброе утро! ☀️ Как спалось?',
    'С добрым утром! 🌿 С чего хочется начать день?',
    'Доброе утро! ☕ Пусть сегодня хватит времени и на себя.',
    'Привет, доброе утро! 🌤️ Что тебя сегодня порадует?',
    'Доброе утро! 🌱 Давай начнём без спешки.',
    'С добрым утром! ☀️ Какие у тебя планы на сегодня?',
    'Доброе утро! 🍊 Как настроение?',
  ];
  final body = plan.isEmpty
      ? 'В плане пока пусто. Можно выбрать что-нибудь для себя.'
      : plan;
  return '${starts[day % starts.length]}\n\n$body';
}

/// The system already shows the greeting in the title. Keep the first
/// useful sentence visible even when Android collapses the notification.
String adaReminderBody(String report, String lang, {required bool morning}) {
  var body = report.trim();
  if (lang == 'ru') {
    body = body.replaceFirst(
      morning
          ? RegExp(
              r'^(?:Привет, доброе утро|С добрым утром|Доброе утро)!\s*(?:☀️|🌿|☕|🌤️|🌱|🍊)?\s*',
            )
          : RegExp(r'^🌙 Вечерний разбор\s*'),
      '',
    );
  }
  final words = RegExp(r'[\p{L}\p{N}]', unicode: true);
  body = body
      .split('\n')
      .map((line) => line.trim())
      .where(words.hasMatch)
      .join('\n');
  if (body.isNotEmpty) return body;
  return switch (lang) {
    'ru' =>
      morning
          ? 'Как спалось? Давай подумаем, с чего начать день.'
          : 'Как прошёл день? Что запомнилось больше всего?',
    'fr' =>
      morning
          ? 'Par quoi veux-tu commencer la journée ?'
          : 'Comment s’est passée ta journée ?',
    _ =>
      morning
          ? 'What would you like to start with today?'
          : 'How was your day?',
  };
}

Future<String> _morningReportTextImpl(String languageCode) async {
  if (languageCode == 'system') {
    languageCode = await SettingsService.resolveLanguageCode();
  }
  final cacheKey = 'ada_report_morning_v4_${languageCode}_${localDayKey()}';
  final cached = globalPrefs.getString(cacheKey);
  if (cached != null && cached.trim().isNotEmpty) return cached;
  final text = await _morningReportBody(languageCode);
  await globalPrefs.setString(cacheKey, text);
  return text;
}

Future<String> _morningReportBody(String languageCode) async {
  try {
    await Future.wait([
      TaskService().load(),
      HabitService().load(),
      AlarmService().load(),
    ]);
  } catch (_) {}
  final tasks = TaskService().tasks;
  final habits = HabitService().habits;
  final alarms = AlarmService().alarms;
  final ru = languageCode == 'ru';
  final taskNames = tasks.where((t) => !t.done).map((t) => t.title).toList();
  final habitNames = habits
      .where((h) => h.isDueToday && !h.doneToday)
      .map((h) => h.name)
      .toList();
  final alarmTimes = alarms
      .where((a) => a.enabled)
      .map((a) => formatHmValues(a.time.hour, a.time.minute))
      .toList();
  final disabledAlarmTimes = alarms
      .where((a) => !a.enabled)
      .map((a) => formatHmValues(a.time.hour, a.time.minute))
      .toList();
  // Список дел подставляем САМИ: модель переписывала названия по-своему
  // («Уборка И Стрижка», «30 объектов Для Тестов», «Гуляй С BIBINT»), и
  // человек читал искажённые названия своих же задач и привычек.
  final plan = adaMorningPlan(
    ru: ru,
    tasks: taskNames,
    habits: habitNames,
    alarmTimes: alarmTimes,
    disabledAlarmTimes: disabledAlarmTimes,
  );
  if (ru) {
    final now = DateTime.now();
    return adaMorningGreeting(
      plan,
      DateTime.utc(
        now.year,
        now.month,
        now.day,
      ).difference(DateTime.utc(2020)).inDays,
    );
  }
  final names = [...taskNames, ...habitNames];
  try {
    final raw = await AiGuideService.send(
      userText:
          'Ты — Ада, тёплый женский проводник приложения Agysha. Напиши 1–2 '
          'живые фразы на утро: настроение дня и один маленький шаг. Списки '
          'задач, привычек и будильников подставит само приложение, поэтому '
          'НЕ перечисляй их и не называй — просто поддержи. Пиши по-русски '
          'грамотно: с заглавной буквы, целыми предложениями, КАЖДОЕ СЛОВО '
          'отдельно (никаких склеенных слов вроде «сегодняснова»). Без '
          'markdown, без звёздочек, без списков, без заголовков, без кавычек '
          'вокруг всего текста. Не больше одного эмодзи. Обращайся тепло, '
          'по-дружески, на «ты», без канцелярита и без архаизмов.',
      history: const [],
      languageCode: languageCode,
    );
    var warm = polishAdaText(raw);
    warm = lowerStrayCapitals(quoteKnownNames(warm, names));
    if (warm.isNotEmpty) {
      final mentioned = names
          .where(
            (n) =>
                n.trim().isNotEmpty &&
                warm.toLowerCase().contains(n.trim().toLowerCase()),
          )
          .length;
      // Модель всё-таки перечислила дела — они уже в кавычках, второй
      // список не нужен.
      if (mentioned >= 2 || plan.isEmpty) return warm;
      return '$warm\n\n$plan';
    }
  } catch (_) {
    // ИИ недоступен — ниже оффлайн-шаблон.
  }
  if (plan.isEmpty) {
    return 'Good morning! ☀️ Nothing planned yet — add your first task or habit!';
  }
  return 'Good morning! ☀️\n\n$plan';
}

/// План на сегодня для утреннего отчёта. Названия — ДОСЛОВНО и в кавычках,
/// по три штуки: у человека бывает и тридцать задач, и весь список в
/// сообщении читать невозможно.
String adaMorningPlan({
  required bool ru,
  required List<String> tasks,
  required List<String> habits,
  required List<String> alarmTimes,
  List<String> disabledAlarmTimes = const [],
  int limit = 3,
}) {
  final and = ru ? 'и' : 'and';
  final lines = <String>[];
  if (tasks.isNotEmpty) {
    lines.add(
      ru
          ? 'Из открытых задач: ${quotedList(tasks, limit: limit)}.'
          : 'Tasks: ${quotedList(tasks, limit: limit, conjunction: and)}.',
    );
  }
  if (habits.isNotEmpty) {
    lines.add(
      ru
          ? 'Из привычек на сегодня: ${quotedList(habits, limit: limit)}.'
          : 'Habits: ${quotedList(habits, limit: limit, conjunction: and)}.',
    );
  }
  if (alarmTimes.isEmpty && disabledAlarmTimes.isNotEmpty) {
    // Выключенные будильники — тоже часть плана: человек видит, что они
    // есть и что сейчас молчат.
    final shown = disabledAlarmTimes.take(3).join(', ');
    final rest = disabledAlarmTimes.length - 3;
    lines.add(
      ru
          ? 'Будильники выключены: $shown${rest > 0 ? ' $and ещё $rest' : ''}.'
          : 'Alarms off: $shown${rest > 0 ? ' $and $rest more' : ''}.',
    );
  } else if (alarmTimes.isNotEmpty) {
    if (alarmTimes.length == 1) {
      lines.add(
        ru
            ? 'Будильник на ${alarmTimes.first}.'
            : 'Alarm at ${alarmTimes.first}.',
      );
    } else {
      final shown = alarmTimes.take(3).join(', ');
      final rest = alarmTimes.length - 3;
      lines.add(
        ru
            ? 'Будильники заведены на $shown${rest > 0 ? ' $and ещё $rest' : ''}.'
            : 'Alarms: $shown${rest > 0 ? ' $and $rest more' : ''}.',
      );
    }
  }
  return lines.join('\n');
}

/// Текст вечернего разбора: сначала живой текст от встроенного ИИ
/// (по итогам дня), при недоступности — оффлайн-шаблон.
Future<String> _eveningReportTextImpl(String languageCode) async {
  if (languageCode == 'system') {
    languageCode = await SettingsService.resolveLanguageCode();
  }
  final cacheKey = 'ada_report_evening_v3_${languageCode}_${localDayKey()}';
  final cached = globalPrefs.getString(cacheKey);
  if (cached != null && cached.trim().isNotEmpty) return cached;
  final text = await _eveningReportBody(languageCode);
  await globalPrefs.setString(cacheKey, text);
  return text;
}

Future<String> _eveningReportBody(String languageCode) async {
  try {
    await Future.wait([HabitService().load(), TaskService().load()]);
  } catch (_) {}
  final habits = HabitService().habits;
  final tasks = TaskService().tasks;
  final ru = languageCode == 'ru';
  final done = habits.where((h) => h.doneToday).length;
  final left = tasks.where((t) => !t.done).length;
  if (ru) {
    return adaRussianEveningReview(
      done: done,
      total: habits.where((h) => h.isDueToday || h.doneToday).length,
      left: left,
      hasTasks: tasks.isNotEmpty,
    );
  }
  // Живой текст от ИИ.
  try {
    final ctx = StringBuffer();
    if (habits.isNotEmpty) {
      ctx.write('Выполнено привычек: $done из ${habits.length}. ');
    }
    if (left > 0) {
      ctx.write('Незакрытых задач: $left. ');
    }
    final raw = await AiGuideService.send(
      userText:
          'Ты — Ада, тёплый женский проводник приложения Agysha. Напиши '
          'короткий вечерний разбор дня (2–3 предложения): итоги по данным '
          '(${ctx.toString().trim()}) и один добрый вопрос, как прошёл день. '
          'Пиши по-русски грамотно: с заглавной буквы, целыми '
          'предложениями, без обрывов слов. Без markdown, без звёздочек, '
          'без списков, без заголовков, без кавычек вокруг всего текста. '
          'Не больше одного эмодзи. Обращайся тепло, по-дружески, на «ты», '
          'без канцелярита.',
      history: const [],
      languageCode: languageCode,
    );
    final t = lowerStrayCapitals(
      quoteKnownNames(polishAdaText(raw), [
        ...habits.map((h) => h.name),
        ...tasks.map((t) => t.title),
      ]),
    );
    if (t.isNotEmpty) return t;
  } catch (_) {
    // ИИ недоступен — ниже шаблон.
  }
  final buf = StringBuffer('Evening review 🌙 ');
  if (habits.isNotEmpty) buf.write('$done of ${habits.length} habits done. ');
  if (left > 0) buf.write('$left tasks left. ');
  buf.write('How was your day?');
  return buf.toString();
}

/// Builds the Russian review from local facts rather than a model paraphrase.
String adaRussianEveningReview({
  required int done,
  required int total,
  required int left,
  required bool hasTasks,
}) {
  final facts = [
    if (total > 0)
      done == total
          ? 'Все привычки на сегодня отмечены.'
          : 'Сегодня по привычкам: $done из $total.',
    if (left == 1)
      'Осталась одна задача.'
    else if (left > 1)
      'В списке ещё $left ${pluralRu(left, 'задача', 'задачи', 'задач')}.'
    else if (hasTasks)
      'Все задачи закрыты.',
  ];
  return [
    '🌙 Вечерний разбор',
    if (facts.isNotEmpty) facts.join(' '),
    'Как прошёл твой день?',
  ].join('\n\n');
}

/// Награды Ады: одноразовые поздравления за достижения.
/// - Стрики привычек на вехах 3/7/14/30/60/100/150/200/300/365 дней
///   (награждается КАЖДАЯ веха, ключ = habit.id + streak — повторно
///   не выдаётся, пока серия не дорастёт до следующей вехи).
/// - «Все задачи выполнены» — раз в день.
/// Возвращает тексты наград и помечает их выданными (globalPrefs).
Future<List<String>> _collectRewardsImpl(String languageCode) async {
  // 'system' (язык устройства) должен превращаться в конкретный код —
  // иначе награды всегда на английском (startsWith('ru') не сработает).
  if (languageCode == 'system') {
    languageCode = await SettingsService.resolveLanguageCode();
  }
  final ru = languageCode.startsWith('ru');
  final fr = languageCode.startsWith('fr');
  final rewards = <String>[];
  try {
    await Future.wait([HabitService().load(), TaskService().load()]);
  } catch (_) {}
  final done = (globalPrefs.getStringList('ai_rewards_done') ?? <String>[])
      .toSet();
  var changed = false;
  String text(String ruT, String frT, String enT) =>
      ru ? ruT : (fr ? frT : enT);
  // Ежедневная награда Ады: КАЖДЫЙ день, пока чат открывается, Ада
  // говорит что-то тёплое и «выдаёт торт». Сообщения чередуются по дню
  // года — каждый день новое, повторов не бывает чаще раза в цикл.
  final dailyKey = 'daily_${AiGuideService._todayKey()}';
  if (!done.contains(dailyKey)) {
    done.add(dailyKey);
    changed = true;
    const dailyRu = [
      '🎁 Хорошо держишься, держи торт! 🎂',
      '🎁 Новый день — новый шаг вперёд. Ты молодец! 🌟',
      '🎁 С возвращением! Я скучала по тебе 🤗',
      '🎁 Отличный день, чтобы быть собой. Держи награду! 🍀',
      '🎁 Ты здесь — это уже победа. Награда твоя! 🏅',
      '🎁 Продолжай в том же духе, я горжусь тобой 💪',
      '🎁 Сегодня твой день. Наслаждайся! 🌈',
      '🎁 Ты делаешь больше, чем думаешь. Держи печеньку! 🍪',
    ];
    const dailyFr = [
      '🎁 Tiens bon, voilà un gâteau ! 🎂',
      '🎁 Un nouveau jour, un pas en avant. Bravo ! 🌟',
      '🎁 Ravie de te revoir ! Tu m\'as manqué 🤗',
      '🎁 Un beau jour pour être toi-même. Voici ta récompense ! 🍀',
      '🎁 Tu es là, c\'est déjà une victoire. Récompense à toi ! 🏅',
      '🎁 Continue comme ça, je suis fière de toi 💪',
      '🎁 Aujourd\'hui est ton jour. Profites-en ! 🌈',
      '🎁 Tu fais plus que tu ne crois. Tiens, un cookie ! 🍪',
    ];
    const dailyEn = [
      '🎁 Keep it up, here\'s a cake! 🎂',
      '🎁 A new day, a step forward. Well done! 🌟',
      '🎁 Welcome back! I missed you 🤗',
      '🎁 A great day to be yourself. Here\'s your reward! 🍀',
      '🎁 You\'re here — that\'s already a win. Reward yours! 🏅',
      '🎁 Keep going, I\'m proud of you 💪',
      '🎁 Today is your day. Enjoy! 🌈',
      '🎁 You do more than you think. Here\'s a cookie! 🍪',
    ];
    final now = DateTime.now();
    final dayOfYear = DateTime(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime(now.year, 1, 1)).inDays;
    final list = ru ? dailyRu : (fr ? dailyFr : dailyEn);
    rewards.add(list[dayOfYear % list.length]);
  }
  // Вехи стриков.
  const milestones = [3, 7, 14, 30, 60, 100, 150, 200, 300, 365];
  final habitService = HabitService();
  for (final h in habitService.habits) {
    // Медаль за веху — только за живую серию: пропущенный день гасит
    // счётчик на карточке, и награда за него выглядела бы враньём.
    final streak = habitService.displayStreak(h);
    if (streak > 0 && milestones.contains(streak)) {
      final key = 'streak_${h.id}_$streak';
      if (!done.contains(key)) {
        done.add(key);
        changed = true;
        rewards.add(
          text(
            '🎖️ ${h.name}: серия ${_streakUnit(streak, ru)} — $streak! Ты настоящий герой, я горжусь тобой ❤️',
            '🎖️ ${h.name} : série de $streak jours ! Tu es un vrai héros, je suis fière de toi ❤️',
            '🎖️ ${h.name}: $streak-day streak! You are a true hero, I am so proud of you ❤️',
          ),
        );
      }
    }
  }
  // Все задачи выполнены — раз в день.
  final tasks = TaskService().tasks;
  if (tasks.isNotEmpty && tasks.every((t) => t.done)) {
    final key = 'all_done_${AiGuideService._todayKey()}';
    if (!done.contains(key)) {
      done.add(key);
      changed = true;
      rewards.add(
        text(
          '🏆 Все задачи выполнены! День закрыт на отлично. Обнимаю тебя 💛',
          '🏆 Toutes les tâches sont terminées ! Journée parfaite. Gros câlin 💛',
          '🏆 All tasks done! Day closed perfectly. Big hug 💛',
        ),
      );
    }
  }
  // Первые создания — одноразовые награды.
  if (HabitService().habits.isNotEmpty && !done.contains('first_habit')) {
    done.add('first_habit');
    changed = true;
    rewards.add(
      text(
        '🎁 Первая привычка создана! Ты начал(а) — это уже половина победы 💪',
        '🎁 Première habitude créée ! Tu as commencé — c’est déjà une victoire 💪',
        '🎁 First habit created! Starting is half the battle 💪',
      ),
    );
  }
  if (tasks.isNotEmpty && !done.contains('first_task')) {
    done.add('first_task');
    changed = true;
    rewards.add(
      text(
        '🎁 Первая задача создана! Держи план и иди к нему 🚀',
        '🎁 Première tâche créée ! Garde le cap 🚀',
        '🎁 First task created! Stay on track 🚀',
      ),
    );
  }
  // Вехи общего количества выполненных задач (счётчик нарастает всю жизнь).
  final doneTotal = globalPrefs.getInt('ai_tasks_done_total') ?? 0;
  const taskMilestones = [5, 10, 25, 50, 100, 200, 365];
  // Если счётчик уменьшился (пользователь снял галочки ниже вехи),
  // честно стираем выданные награды за эту веху — иначе Ада наврёт.
  final expired = done
      .where(
        (k) =>
            k.startsWith('tasks_done_') &&
            doneTotal < int.parse(k.substring('tasks_done_'.length)),
      )
      .toList();
  if (expired.isNotEmpty) {
    done.removeAll(expired);
    changed = true;
  }
  for (final n in taskMilestones) {
    if (doneTotal >= n && !done.contains('tasks_done_$n')) {
      done.add('tasks_done_$n');
      changed = true;
      rewards.add(
        text(
          '🎖️ $doneTotal задач выполнено за всё время — ты машина! 🔥',
          '🎖️ $doneTotal tâches accomplies en tout — tu es une machine ! 🔥',
          '🎖️ $doneTotal tasks completed in total — you are a machine! 🔥',
        ),
      );
    }
  }
  if (changed) {
    await globalPrefs.setStringList('ai_rewards_done', done.toList());
  }
  return rewards;
}

String _streakUnit(int n, bool ru) {
  if (!ru) return 'days';
  final m10 = n % 10, m100 = n % 100;
  if (m10 == 1 && m100 != 11) return 'день';
  if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return 'дня';
  return 'дней';
}

// ---- Короткая похвала за выполненную задачу ----

const _taskPraiseKey = 'ai_task_praise_idx';

/// Одна короткая строка похвалы за выполненную задачу.
///
/// Требования: ровно ОДНА строка (снекбар читается за один взгляд, без
/// переносов) и разнообразие — варианты чередуются по индексу в prefs,
/// поэтому подряд идущие отметки не повторяются. Круглые вехи по счётчику
/// за всё время дают особую строку вместо рядовой.
Future<String> _taskDoneLineImpl(String languageCode) async {
  if (languageCode == 'system') {
    languageCode = await SettingsService.resolveLanguageCode();
  }
  final ru = languageCode.startsWith('ru');
  final fr = languageCode.startsWith('fr');
  final total = globalPrefs.getInt('ai_tasks_done_total') ?? 0;
  final milestone = _taskMilestoneLine(total, ru, fr);
  if (milestone != null) return milestone;
  final pool = ru ? _praiseRu : (fr ? _praiseFr : _praiseEn);
  final idx = (globalPrefs.getInt(_taskPraiseKey) ?? 0) % pool.length;
  try {
    await globalPrefs.setInt(_taskPraiseKey, idx + 1);
  } catch (_) {
    // Хранилище недоступно — похвала всё равно покажется, просто начнёт
    // круг заново. Ронять из-за этого показ нельзя.
  }
  return pool[idx];
}

String? _taskMilestoneLine(int total, bool ru, bool fr) {
  const marks = {5, 10, 25, 50, 100, 200, 365};
  if (!marks.contains(total)) return null;
  if (ru) {
    return switch (total) {
      5 => '🏅 Пять задач за всё время — разгон!',
      10 => '🏅 Десять! Это уже привычка.',
      25 => '🏆 Двадцать пять задач — сила.',
      50 => '🏆 Пятьдесят! Ты машина.',
      100 => '🏆 Сто задач! Легенда.',
      _ => '🏆 $total задач за всё время — невероятно!',
    };
  }
  if (fr) {
    return switch (total) {
      5 => '🏅 Cinq tâches en tout — ça décolle !',
      10 => '🏅 Dix ! C\'est déjà une habitude.',
      25 => '🏆 Vingt-cinq tâches — quelle force.',
      50 => '🏆 Cinquante ! Tu es une machine.',
      100 => '🏆 Cent tâches ! Légende.',
      _ => '🏆 $total tâches en tout — incroyable !',
    };
  }
  return switch (total) {
    5 => '🏅 Five tasks total — picking up speed!',
    10 => '🏅 Ten! That\'s a habit now.',
    25 => '🏆 Twenty-five tasks — strength.',
    50 => '🏆 Fifty! You\'re a machine.',
    100 => '🏆 A hundred tasks! Legend.',
    _ => '🏆 $total tasks total — incredible!',
  };
}

const _praiseRu = [
  '🎯 Есть! Задача закрыта.',
  '✨ Сделано — и сделано хорошо.',
  '💪 Минус одна. Ты растёшь.',
  '🔥 Красиво! Дальше.',
  '✅ Готово! Так держать.',
  '🌟 Плюс один к характеру.',
  '🚀 Ещё одна в копилку!',
  '🎉 Отлично! Идём дальше.',
];

const _praiseFr = [
  '🎯 Fait ! Tâche close.',
  '✨ Fait — et bien fait.',
  '💪 Une de moins. Tu grandis.',
  '🔥 Beau ! Suivant.',
  '✅ Fait ! Continue.',
  '🌟 Un point de caractère en plus.',
  '🚀 Encore une au compteur !',
  '🎉 Bravo ! On avance.',
];

const _praiseEn = [
  '🎯 Done! Task closed.',
  '✨ Done — and done well.',
  '💪 One less. You grow.',
  '🔥 Smooth! Next.',
  '✅ Done! Keep going.',
  '🌟 One more point of character.',
  '🚀 Another one in the bank!',
  '🎉 Nice! Onward.',
];

// ---- Инструменты Ады: создание привычек/задач/будильников/РП ----
