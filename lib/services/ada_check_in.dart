/// Only applies to standalone social questions. Factual follow-ups,
/// commands and questions about other people stay with the regular model.
class AdaCheckIn {
  static String _words(String text) => text
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll(RegExp(r'[^а-яa-z0-9]+'), ' ')
      .trim();

  static final _question = RegExp(
    r'^(?:(?:привет|приветик|ада|адочка|ну|а|и) )*'
    r'(?:как (?:у тебя )?(?:дела|делишки|настроение|жизнь|самочувствие)|как ты(?: там)?|как твои дела|ты как)'
    r'(?: у тебя)?(?: сегодня)?(?: ада)?$',
  );

  static bool matches(String text) => _question.hasMatch(_words(text));

  static const _tones = [
    'Передай настроение через одну неожиданную деталь.',
    'Ответь тепло и просто, как в короткой переписке.',
    'Если уместно, добавь лёгкую самоиронию.',
    'Подхвати живую деталь из недавней беседы, если она есть.',
    'Поделись тем, о чём тебе сейчас интересно поболтать.',
    'Вырази настроение через короткое сравнение.',
  ];

  static const _alternatives = [
    'Аж улыбнулась от вопроса. Приятно, что ты спрашиваешь ☺️',
    'Настроение озорное. Так и тянет чуть-чуть похулиганить 😏',
    'Спокойно так. Хочется поболтать без спешки. Как твой день?',
    'Знаешь, когда любимая песня в наушниках и шаг попадает в такт? Вот так!',
    'Всё хорошо. А тебе сейчас больше хочется посмеяться или выговориться?',
    'Что-то я сегодня любопытная. Что тебя в последнее время удивило?',
    'Нормально, без фейерверков. И мне даже нравится такая тишина.',
    'Бодро! Давай по одной хорошей новости за день?',
    'Настроение как у кота, которому оставили коробку. Мне много не надо 😸',
    'Немного задумчивая. Какое у тебя сегодня настроение в трёх словах?',
    'Я в порядке. Рада, что можем просто поболтать.',
    'Хочется включить музыку погромче. Какой трек поставим первым?',
  ];

  AdaCheckIn(Iterable<String> replies)
    : _recent = replies.take(_alternatives.length - 1).map(_words).toList();
  final List<String> _recent;

  String prompt(String question) {
    final seed = _recent.isEmpty
        ? DateTime.now().microsecondsSinceEpoch
        : _recent.first.hashCode;
    return 'Ответь о своём настроении в одной-двух фразах, учитывая тон разговора. '
        '${_tones[seed % _tones.length]} Не повторяй прошлые ответы и не пиши '
        'про ожидание собеседника. Встречный вопрос необязателен.\n\n$question';
  }

  String finish(String answer) {
    final words = _words(answer);
    if (words.isEmpty) return answer;
    final waiting = RegExp(
      r'(?:^| )(?:жду (?:тут |здесь )?тебя|тебя жду)(?: |$)|сижу (?:тут |здесь )?и жду',
      unicode: true,
    );
    if (!waiting.hasMatch(words) && !_recent.contains(words)) return answer;
    // Keep an original response whenever possible. A repeated provider
    // answer should never cost another request or another quota unit.
    for (final option in (_alternatives.toList()..shuffle())) {
      if (!_recent.contains(_words(option))) return option;
    }
    return answer;
  }
}
