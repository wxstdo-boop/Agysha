/// Conservative formatting for final Russian speech results without guessing
/// what the speaker meant. Partial recognition stays verbatim.
String formatAdaCallTranscript(String raw, String languageCode) {
  final text = raw.trim();
  if (text.isEmpty || !languageCode.toLowerCase().startsWith('ru')) return text;
  if (!RegExp(r'^[а-яё]', caseSensitive: false).hasMatch(text)) return text;

  var formatted = text.replaceAllMapped(
    RegExp(
      r'(^|[.!?…]\s+)(привет|здравствуй|здравствуйте)\s+(ада)(?=\s|[.!?…]|$)',
      caseSensitive: false,
    ),
    (m) => '${m[1]}${m[2]}, Ада',
  );
  formatted = formatted.replaceAllMapped(
    RegExp(
      r'(^|[.!?…]\s+)(скажи|скажите|повтори|повторите)\s+(пожалуйста)(?=[\s.!?…]|$)',
      caseSensitive: false,
    ),
    (m) {
      final rest = formatted.substring(m.end);
      final continues =
          !rest.startsWith(',') &&
          RegExp(r'^\s+[а-яё]', caseSensitive: false).hasMatch(rest);
      return '${m[1]}${m[2]}, ${m[3]}${continues ? ',' : ''}';
    },
  );
  formatted = formatted[0].toUpperCase() + formatted.substring(1);
  if (!RegExp(r'[а-яё0-9]$', caseSensitive: false).hasMatch(formatted) ||
      RegExp(r'https?://|www\.|@', caseSensitive: false).hasMatch(formatted)) {
    return formatted;
  }
  final question = RegExp(
    r'^(ты (можешь|слышишь|видишь|знаешь|понимаешь)|вы (можете|слышите|видите|знаете|понимаете)|где |когда |почему |зачем |сколько )',
    caseSensitive: false,
  ).hasMatch(formatted);
  return '$formatted${question ? '?' : '.'}';
}
