/// Разнообразие эмодзи в ответах Ады.
///
/// Просьбу «не повторяй один и тот же смайлик» модель регулярно игнорирует:
/// бесплатные каналы держатся за шаблон и ставят 💛 в каждом ответе. Поэтому
/// повтор гасится не промптом, а кодом: эмодзи, уже встречавшийся в последних
/// ответах, заменяется на «родственника» из той же смысловой группы, чтобы
/// смысл не поехал, а картинка менялась.
library;

/// Эмодзи в тексте: база плюс её модификаторы (`❤️`, `👨‍💻` разбираются
/// целиком, а не по кускам — иначе `\uFE0F` считался бы отдельным смайликом).
final RegExp kAdaEmojiRe = RegExp(
  r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}]'
  r'(?:\u{FE0F}|\u{200D}[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]\u{FE0F}?)*',
  unicode: true,
);

/// Группы взаимозаменяемых смайликов: подменяем только внутри группы, чтобы
/// «тепло» не превращалось в «злость».
const Map<String, List<String>> kAdaEmojiGroups = {
  'тепло': ['💛', '💚', '🤍', '🫶', '🥰', '💞', '💫'],
  'радость': ['😊', '🙂', '😄', '😌', '☺️'],
  'смех': ['😄', '😆', '😅', '🤭'],
  'поддержка': ['🤝', '🙌', '🫂', '🤗', '👏'],
  'сила': ['💪', '🔥', '⚡', '🚀', '🏆'],
  'спокойствие': ['🌿', '🍃', '🌱', '🌊', '🕊️'],
  'мысли': ['🤔', '🧐', '💭', '📝', '✍️'],
  'время': ['⏰', '🕒', '⌛', '📅', '🌙'],
  'еда': ['☕', '🍵', '🍎', '🥗', '🍳'],
  'сон': ['😴', '🛏️', '🌙', '💤'],
  'праздник': ['🎉', '🎈', '🎁', '✨', '🌟'],
  'внимание': ['⚠️', '❗', '🔔', '📌'],
  'ок': ['👍', '👌', '✅', '🙆'],
  'грусть': ['😔', '😢', '🥺', '💔'],
  'досада': ['😤', '😠', '🙄', '😑'],
};

/// Обратный указатель «смайлик → его группа».
final Map<String, List<String>> _adaKin = () {
  final map = <String, List<String>>{};
  for (final members in kAdaEmojiGroups.values) {
    for (final e in members) {
      map[e] = members;
    }
  }
  return map;
}();

/// Все эмодзи строки по порядку появления.
List<String> adaEmojisIn(String text) =>
    kAdaEmojiRe.allMatches(text).map((m) => m[0]!).toList();

/// Заменяет повторяющиеся эмодзи на родственников и возвращает новый текст.
/// [recent] — смайлики последних ответов; порядок не важен.
String varyAdaEmoji(String text, Iterable<String> recent) {
  if (text.isEmpty) return text;
  final matches = kAdaEmojiRe.allMatches(text).toList();
  if (matches.isEmpty) return text;
  final used = recent.toSet();
  final buf = StringBuffer();
  var last = 0;
  for (final m in matches) {
    final e = m[0]!;
    if (!used.contains(e)) {
      used.add(e);
      continue;
    }
    final kin = _adaKin[e];
    if (kin == null) continue;
    final fresh = kin.where((k) => !used.contains(k)).toList();
    final pick = fresh.isNotEmpty ? fresh.first : kin[used.length % kin.length];
    if (pick == e) continue;
    buf.write(text.substring(last, m.start));
    buf.write(pick);
    last = m.end;
    used.add(pick);
  }
  if (last == 0) return text;
  buf.write(text.substring(last));
  return buf.toString();
}
