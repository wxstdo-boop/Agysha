/// Ground only unambiguous claims about the current call. A model sees a
/// transcript, but the person speaks and hears audio in the app.
abstract final class AdaCallChannel {
  static const _openings = {
    'ru': [
      'Привет, я на связи. С чего начнём?',
      'Привет! Я здесь. Что у тебя нового?',
      'Я на связи. Ну что, поболтаем?',
      'Привет! Рассказывай, что у тебя на уме.',
    ],
    'en': [
      'Hey, I’m here. What’s on your mind?',
      'Hi! I’m listening. What’s new?',
      'Hey! Where should we start?',
    ],
    'fr': [
      'Salut, je suis là. Par quoi on commence ?',
      'Coucou ! Je t’écoute. Quoi de neuf ?',
      'Salut ! Tu veux me raconter quelque chose ?',
    ],
  };

  static String opening(String language, int index) {
    final variants = _openings[language] ?? _openings['ru']!;
    return variants[index % variants.length];
  }

  static final _quoted = RegExp(
    r'«[^»]*(?:»|$)|“[^”]*(?:”|$)|"[^"\n]*(?:"|$)|`+[^`]*`+',
  );
  // Keep hypothetical clauses such as «если ты пишешь в чате» intact.
  static const _start = r'(^|[.!?…]\s+|\n+)((?:да,\s+|нет,\s+)?)(';
  static final _corrections = <(RegExp, String)>[
    (
      RegExp(
        '$_start'
        r'(?:мы|мы с тобой)\s+(?:сейчас\s+|здесь\s+)?'
        r'(?:общаемся|разговариваем)\s+(?:только\s+|лишь\s+)?'
        r'(?:текстом|в (?:письменном|текстовом) чате)(?![а-яё]))',
        caseSensitive: false,
      ),
      'мы сейчас в голосовом звонке',
    ),
    (
      RegExp(
        '$_start'
        r'(?:ты|вы)\s+(?:(?:сейчас|здесь)\s+)?'
        r'(?:пишешь|печатаешь|пишете|печатаете)\s+(?:мне\s+)?'
        r'(?:сообщение\s+)?(?:текстом|в (?:(?:письменном|текстовом) )?чате)'
        r'(?![а-яё]))',
        caseSensitive: false,
      ),
      'ты говоришь со мной голосом',
    ),
    (
      RegExp(
        '$_start'
        r'я\s+(?:(?:здесь|сейчас)\s+)?'
        r'(?:получаю|вижу|читаю)\s+(?:только|лишь)\s+'
        r'(?:текстовые сообщения|текст (?:твоих|ваших) сообщений|текст)'
        r'(?![а-яё])'
        r'(?:,?\s+(?:а не|поэтому не слышу)\s+(?:(?:твой|ваш)\s+)?'
        r'(?:голос|аудио))?)(?=\s*(?:[,.;!?…]|$))',
        caseSensitive: false,
      ),
      'я получила расшифровку твоей речи',
    ),
    (
      RegExp(
        '$_start'
        r'я\s+(?:(?:сейчас|здесь)\s+)?(?:могу\s+)?'
        r'(?:отвечаю|отвечать|общаюсь|общаться)\s+(?:с тобой\s+)?'
        r'(?:(?:сейчас|здесь)\s+)?(?:только|лишь)\s+'
        r'(?:текстом|в (?:(?:письменном|текстовом) )?чате)'
        r'(?![а-яё]))',
        caseSensitive: false,
      ),
      'я отвечаю голосом в нашем звонке',
    ),
    (
      RegExp(
        '$_start'
        r'(?:мы\s+(?:сейчас\s+)?в (?:письменном|текстовом) чате|'
        r'я\s+не\s+(?:слышу|могу услышать)\s+'
        r'(?:(?:твой|ваш)\s+)?голос\s+в этом чате)'
        r')(?=\s*(?:[.!?…]|$))',
        caseSensitive: false,
      ),
      'мы в голосовом звонке, твоя фраза дошла',
    ),
  ];

  static String ground(String text) {
    String correctProse(String plain) {
      for (final (pattern, replacement) in _corrections) {
        plain = plain.replaceAllMapped(pattern, (match) {
          final first = match[3]![0];
          final corrected = first == first.toUpperCase()
              ? replacement[0].toUpperCase() + replacement.substring(1)
              : replacement;
          return '${match[1]}${match[2]}$corrected';
        });
      }
      return plain;
    }

    final out = StringBuffer();
    var start = 0;
    for (final quote in _quoted.allMatches(text)) {
      out
        ..write(correctProse(text.substring(start, quote.start)))
        ..write(quote[0]);
      start = quote.end;
    }
    out.write(correctProse(text.substring(start)));
    return out.toString();
  }
}
