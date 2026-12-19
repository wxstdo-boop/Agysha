part of 'ai_guide_service.dart';

/// Keep short questions about the app grounded in actions we actually support.
/// Longer and multi-part questions still go to the conversational model.
class _AdaSelfDescription {
  static final _question = RegExp(
    r'^(?:(?:привет|ада|ну|а|и|расскажи|скажи) )*'
    r'(?:что (?:ты )?(?:вообще |ещё |еще )?(?:умеешь|можешь)|'
    r'что умеешь ты|какие у тебя (?:функции|возможности)|чем ты можешь помочь)'
    r'(?: в приложении| в agysha| делать)?$',
  );

  static final _feedback = RegExp(
    r'^(?:(?:ада|т[ыф]|опять|пишешь|блин|блять) )*'
    r'(?:не ?гр[а-я]?мотн(?:ая|о)|безграмотн(?:ая|о)|'
    r'исправь (?:свою )?ошибку|(?:ты )?ошиблась|у тебя опечатка|почему (?:ты )?(?:пишешь |говоришь )?в третьем лице)'
    r'(?: (?:т[ыф]|пишешь|написала|ада|блин|блять))?$',
  );

  static String _words(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'[^а-яёa-z0-9]+'), ' ').trim();

  static bool isCorrection(String text) => _feedback.hasMatch(_words(text));

  static const _examples = [
    'Я могу поставить будильник, записать задачу или добавить привычку. '
        'Попробуй сказать «Создай привычку читать перед сном». А если хочется просто поговорить, я рядом.',
    'Я помогаю спланировать день. Могу записать дела, поставить будильник и вести дневник питания. '
        'Ещё я могу помочь разобраться в том, что тебя беспокоит.',
    'Я умею работать с задачами и привычками, записывать приёмы пищи и ставить будильники. '
        'Можем вместе разбить большую цель на маленькие шаги.',
  ];

  static const _verbs = {
    'приводит': 'привожу',
    'доводит': 'довожу',
    'помогает': 'помогаю',
    'создаёт': 'создаю',
    'создает': 'создаю',
    'умеет': 'умею',
    'может': 'могу',
    'ставит': 'ставлю',
    'записывает': 'записываю',
  };

  static String? reply(String userText, List<AiMessage> history) {
    final words = _words(userText);
    if (_question.hasMatch(words)) {
      final recent = history.reversed.where((m) => !m.isUser).take(2);
      return _examples.firstWhere(
        (example) =>
            !recent.any((m) => m.text.startsWith(example.split('.').first)),
      );
    }
    // Only repair our own description, never a quote or a third party.
    if (!_feedback.hasMatch(words) || history.length < 2) return null;
    final last = history.last;
    final question = history[history.length - 2];
    if (last.isUser ||
        !question.isUser ||
        !_question.hasMatch(_words(question.text))) {
      return null;
    }
    final start = RegExp(
      r'^(?:Ада |Я )?([а-яё]+) ',
      caseSensitive: false,
    ).firstMatch(last.text.trim());
    if (start == null) return null;
    final verb = start.group(1)!.toLowerCase();
    final firstPerson = _verbs[verb];
    if (firstPerson == null) return null;
    final clause = last.text.trim().split(RegExp(r'[:.!?;\n]')).first;
    final rest = clause.substring(start.end).trim();
    if (rest.isEmpty || rest.length > 100) return null;
    final phrase = firstPerson == 'привожу' && rest == 'в порядок хаос'
        ? 'привожу дела в порядок'
        : '$firstPerson $rest';
    return 'Я ошиблась. Правильно — «Я $phrase».';
  }
}
