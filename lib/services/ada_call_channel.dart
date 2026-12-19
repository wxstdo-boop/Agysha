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
  // These are claims about Ada's own microphone/connection, not diagnostics
  // about someone else's connection. The app supplies no such measurements.
  static const _hearingClaim =
      r'(?:я\s+)?(?:слышу|слышно)\s+(?:тебя|вас)\s+'
      r'(?:очень\s+)?(?:чисто|ч[её]тко|отлично|прекрасно|хорошо|без помех)';
  static const _connectionClaim =
      r'(?:у нас\s+)?связь\s+(?:у нас\s+)?(?:стабильн(?:а|ая)|'
      r'отличн(?:ая|о)|хорошая|чистая|без помех)';
  static final _statusFiller = RegExp(
    r'(?:^|(?<=[.!?…])|(?<=\n)|(?<=[,;]))[ \t]*'
    r'(?:да,?\s+)?'
    '(?:$_hearingClaim(?:'
    r'\s*(?:[,;–—]|и)?\s+'
    '$_connectionClaim)?|$_connectionClaim)'
    r'(?=[ \t]*(?:[,;.!?…]|$))[ \t]*(?:[,;.!?…]+[ \t]*)?',
    caseSensitive: false,
  );

  // Only strip a standalone acknowledgement at the start of the reply.
  // Leave quotes and sentences like «Слышу шум в записи» intact.
  static final _acknowledgement = RegExp(
    r'^\s*(?:(?:да,?\s+)?(?:я\s+)?слышу(?:\s+(?:тебя|вас))?'
    r'(?:[ \t]*[.,!…:;—–-]+\s*|\s+(?=слышу)|\s*$))+',
    caseSensitive: false,
  );

  static String withoutStatusFiller(String text) =>
      _outsideQuotes(text, (plain) {
        // Removing one clause may expose another at the start of the same line.
        while (true) {
          final next = plain.replaceAllMapped(_statusFiller, (match) {
            if (match.start > 0 && !',;\n'.contains(plain[match.start - 1])) {
              return ' ';
            }
            return '';
          });
          if (next == plain) return next;
          plain = next;
        }
      }).trim().replaceFirst(_acknowledgement, '').trimLeft();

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

    return _outsideQuotes(text, correctProse);
  }

  static String _outsideQuotes(
    String text,
    String Function(String) correctProse,
  ) {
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
