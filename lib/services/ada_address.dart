/// Explicit local address preference and narrow Russian agreement repair.
/// Never infer the speaker's gender from a name, voice, or quoted text.
abstract final class AdaAddress {
  static final _request = RegExp(
    r'^(?:(?:привет|ада|слушай|пожалуйста|давай|теперь)[ ,.!:]+)*'
    r'(?:можешь[ ,]+)?(?:запомни[ ,:]+(?:что[ ,]+)?)?'
    r'(?:я (?:девушка|женщина|парень|мужчина)[ ,.!:]+)?'
    r'(?:(?:называй|называть|назови|зови) меня|'
    r'(?:обращайся|обращаться|говори) (?:ко )?мне|'
    r'(?:говори|пиши) (?:про меня|обо мне)|'
    r'(?:используй|выбирай) для меня)'
    r'(?:\s*,?\s*пожалуйста,?)?\s+(?:в\s+)?'
    r'(?:(женском|мужском|нейтральном)\s+роде|'
    r'(женский|мужской|нейтральный)\s+род|нейтрально)'
    r'(?:[ ,]+пожалуйста)?[.!?… ]*$',
    caseSensitive: false,
  );
  static final _reset = RegExp(
    r'^(?:ада[ ,]+)?(?:сбрось|забудь) '
    r'(?:мо[йё] )?(?:род обращения|настройку рода обращения)'
    r'(?:[ ,]+пожалуйста)?[.!?… ]*$',
    caseSensitive: false,
  );

  static final _selfDescription = RegExp(
    r'^(?:(?:ада|слушай|просто|вообще)[ ,:]+)*'
    r'(?:(?:запомни)[ ,:]+(?:что[ ,]+)?)?я (девушка|женщина|парень|мужчина)'
    r'[.!… ]*$',
    caseSensitive: false,
  );
  static final _horizontalSpace = RegExp(r'[ \t\u00a0\u202f]+');
  static final _protected = RegExp(
    r'```[\s\S]*?(?:```|$)|`[^`\n]*(?:`|$)|'
    r'«[^»]*(?:»|$)|“[^”]*(?:”|$)|„[^“]*(?:“|$)|"[^"\n]*(?:"|$)',
  );

  static String _normalize(String text) =>
      text.trim().toLowerCase().replaceAll(_horizontalSpace, ' ');

  static bool isReset(String text) => _reset.hasMatch(_normalize(text));

  static String? explicitPreference(String text) {
    final match = _request.firstMatch(_normalize(text));
    if (match == null) return null;
    return switch (match[1] ?? match[2]) {
      'женском' || 'женский' => 'feminine',
      'мужском' || 'мужской' => 'masculine',
      _ => 'neutral',
    };
  }

  /// A whole, affirmative first-person statement, nothing more.
  static String? statedPreference(String text) =>
      switch (_selfDescription.firstMatch(_normalize(text))?[1]) {
        'девушка' || 'женщина' => 'feminine',
        'парень' || 'мужчина' => 'masculine',
        _ => null,
      };

  static const _vocativePairs = {
    'милый': 'милая',
    'дорогой': 'дорогая',
    'родной': 'родная',
    'любимый': 'любимая',
    'хороший': 'хорошая',
  };
  static const _predicatePairs = {
    'сказал': 'сказала',
    'попросил': 'попросила',
    'написал': 'написала',
    'прав': 'права',
    'готов': 'готова',
    'понял': 'поняла',
    'справился': 'справилась',
    'рад': 'рада',
    'расстроен': 'расстроена',
    'сделал': 'сделала',
  };

  static Iterable<String> _forms(Map<String, String> pairs) =>
      pairs.entries.expand((pair) => [pair.key, pair.value]);

  static final _vocative = RegExp(
    r'(^|[.!?…]\s+|\n\s*|[,—]\s+|(?:привет|приветик|доброе утро|'
            r'добрый вечер|спасибо|да|нет|ну|пока)\s+)'
            r'(\*\*|_)?(' +
        _forms(_vocativePairs).join('|') +
        r')(\*\*|_)?(?=\s*[,!.?…]|\s*$)',
    caseSensitive: false,
  );
  static final _was = RegExp(r'(?<=\s)бы(?:л|ла)(?=\s)', caseSensitive: false);
  static final _predicate = RegExp(
    r'(^|[^а-яёa-z0-9_])((?:это )?ты\s+(?:(?:уже|всё-таки|действительно|'
            r'тоже|была|был|снова|всё ещё)\s+)?)(' +
        _forms(_predicatePairs).join('|') +
        r')(?![а-яёa-z0-9_])',
    caseSensitive: false,
  );

  static String _correct(
    String word,
    Map<String, String> pairs,
    bool feminine,
  ) {
    final lower = word.toLowerCase();
    final pair = pairs.entries.firstWhere(
      (e) => e.key == lower || e.value == lower,
    );
    final newWord = feminine ? pair.value : pair.key;
    if (lower == newWord) return word;
    if (word == word.toUpperCase()) return newWord.toUpperCase();
    return word[0] == word[0].toUpperCase()
        ? newWord[0].toUpperCase() + newWord.substring(1)
        : newWord;
  }

  static String repairReply(String text, String? preference) {
    if (preference != 'feminine' && preference != 'masculine') return text;
    final feminine = preference == 'feminine';
    String prose(String value, {required bool atStart, required bool atEnd}) {
      return value
          .replaceAllMapped(_vocative, (m) {
            if ((m.start == 0 && !atStart && m[1]!.isEmpty) ||
                (m.end == value.trimRight().length && !atEnd) ||
                m[2] != m[4]) {
              return m[0]!;
            }
            return '${m[1]}${m[2] ?? ''}'
                '${_correct(m[3]!, _vocativePairs, feminine)}${m[4] ?? ''}';
          })
          .replaceAllMapped(_predicate, (m) {
            final address = m[2]!.replaceAllMapped(
              _was,
              (marker) => _correct(marker[0]!, const {'был': 'была'}, feminine),
            );
            return '${m[1]}$address'
                '${_correct(m[3]!, _predicatePairs, feminine)}';
          });
    }

    final out = StringBuffer();
    var start = 0;
    for (final m in _protected.allMatches(text)) {
      out
        ..write(
          prose(
            text.substring(start, m.start),
            atStart: start == 0,
            atEnd: false,
          ),
        )
        ..write(m[0]);
      start = m.end;
    }
    out.write(prose(text.substring(start), atStart: start == 0, atEnd: true));
    return out.toString();
  }
}
