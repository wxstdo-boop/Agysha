/// Ground only unambiguous claims about the current call. A model sees a
/// transcript, but the person speaks and hears audio in the app.
abstract final class AdaCallChannel {
  /// Recorded call greeting. Spoken from the bundled take, not synthesized,
  /// so the stresses stay where they were placed.
  static const gloss =
      'Привет, это я, глосс для нашей родненькой Агуши. '
      'И расставила ударения правильно, я постаралась.';

  static const _openings = {
    'ru': [gloss],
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

  static String _glossKey(String text) => text
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  static bool isGloss(String text) => _glossKey(text) == _glossKey(gloss);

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
      r'отличн(?:ая|о)|хорошая|чистая|без помех|норм(?:альная|ально)?|'
      r'в порядке|прекрасная|есть)';
  static final _statusFiller = RegExp(
    r'(?:^|(?<=[.!?…])|(?<=\n)|(?<=[,;]))[ \t]*'
    r'(?:да,?\s+)?'
    '(?:$_hearingClaim(?:'
    r'\s*(?:[,;–—]|и)?\s+'
    '$_connectionClaim)?|$_connectionClaim|'
    r'(?:я\s+)?на связи|(?:со связью|со звуком)\s+вс[её]\s+'
    r'(?:хорошо|нормально|в порядке)|(?:тебя\s+)?(?:хорошо|отлично)\s+слышно)'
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

  // Keep the speaker separate from the addressee. A bare answer such as
  // "Понял." is first-person, but "Ты понял?" and quoted speech are not.
  static const _selfForms = <String, String>{
    'понял': 'поняла',
    'сделал': 'сделала',
    'рад': 'рада',
    'готов': 'готова',
    'хотел': 'хотела',
    'сказал': 'сказала',
    'думал': 'думала',
    'решил': 'решила',
    'был': 'была',
    'мог': 'могла',
    'должен': 'должна',
    'уверен': 'уверена',
    'согласен': 'согласна',
    'прав': 'права',
    'виноват': 'виновата',
    'проверил': 'проверила',
    'нашёл': 'нашла',
    'нашел': 'нашла',
    'услышал': 'услышала',
    'забыл': 'забыла',
    'запомнил': 'запомнила',
    'ответил': 'ответила',
    'подумал': 'подумала',
    'имел': 'имела',
    'ошибся': 'ошиблась',
    'разобрался': 'разобралась',
    'старался': 'старалась',
    'смотрел': 'смотрела',
    'увидел': 'увидела',
    'заметил': 'заметила',
    'написал': 'написала',
    'добавил': 'добавила',
    'поставил': 'поставила',
    'создал': 'создала',
    'записал': 'записала',
    'удалил': 'удалила',
    'пытался': 'пыталась',
    'помог': 'помогла',
    'смог': 'смогла',
    'слышал': 'слышала',
    'знал': 'знала',
    'занят': 'занята',
    'сам': 'сама',
  };
  static final _self = RegExp(
    r'(?<![а-яё])((?:я\s+)(?:(?:бы|не|уже|тоже|просто|очень|тебя|тебе|это|всё|так|только что)\s+)*)'
    '(${_selfForms.keys.join('|')})(?![а-яё])',
    caseSensitive: false,
  );
  static final _shortAnswer = RegExp(
    r'(^|[.!?…]\s+)((?:да,\s+|нет,\s+)?(?:не\s+)?)'
    r'(понял|готов|согласен|уверен|рад|разобрался|ошибся|запомнил|услышал)'
    r'(?=\s*(?:[.!…,]|$)|\s+(?:тебя|вас|помочь|что|как|с этим)(?![а-яё]))',
    caseSensitive: false,
  );
  static String _feminine(String word) {
    final form = _selfForms[word.toLowerCase()]!;
    return word[0] == word[0].toUpperCase()
        ? form[0].toUpperCase() + form.substring(1)
        : form;
  }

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
      return plain
          .replaceAllMapped(_self, (m) => '${m[1]}${_feminine(m[2]!)}')
          .replaceAllMapped(
            _shortAnswer,
            (m) => '${m[1]}${m[2]}${_feminine(m[3]!)}',
          );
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
