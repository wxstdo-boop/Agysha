/// The visible name comes from the source rather than its private copy path.
String? profileMusicFileStem(String? filename) {
  final basename = filename?.split(RegExp(r'[/\\]')).last.trim() ?? '';
  final stem = basename
      .replaceFirst(
        RegExp(
          r'\.(?:mp3|wav|wave|ogg|oga|opus|m4a|m4b|mp4|aac|flac|aif|aiff|aifc|wma|amr|ape|alac|caf|mid|midi|mka|weba|webm|3gp|ac3|dts|au|snd|wv|aax|dsf|mp2|m4p)$',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
  return stem.isEmpty ? null : stem;
}

const _trackEmoji = [
  '🎧',
  '🌙',
  '🎵',
  '💿',
  '🔊',
  '🌌',
  '⚡',
  '🌊',
  '🦋',
  '🐉',
  '🔥',
  '🌃',
  '🎹',
  '📻',
  '🪩',
  '🎸',
  '🪐',
  '🎺',
  '🛸',
  '🥁',
  '🏁',
  '🌠',
  '☄️',
  '🌆',
  '🪼',
  '🦇',
  '🦊',
  '🐺',
  '🐈‍⬛',
  '🦅',
  '🦂',
  '🐍',
  '🐋',
  '🐆',
  '🧊',
  '🌋',
  '🌪️',
  '❄️',
  '🌈',
  '🌅',
  '🌑',
  '🌞',
  '💫',
  '🌩️',
  '🌵',
  '🌴',
  '🍁',
  '🌸',
  '🥀',
  '🪷',
  '🍄',
  '🍒',
  '🍋',
  '🍉',
  '🎭',
  '🎲',
  '🎯',
  '♟️',
  '🃏',
  '🧿',
  '🔮',
  '💎',
  '👑',
  '🗝️',
  '🎻',
  '🪕',
  '🎷',
  '🎙️',
  '📼',
  '🎞️',
  '📸',
  '🎮',
  '🛹',
  '🏎️',
  '🦾',
  '🧬',
  '🚀',
  '🛰️',
  '⚔️',
  '🛡️',
  '🧨',
  '🏴‍☠️',
  '🕸️',
  '⛓️',
  '🫧',
  '🪽',
  '🧸',
  '🖤',
  '💘',
  '❤️‍🔥',
  '🪶',
  '🕯️',
  '🪄',
  '🫀',
];

/// Keep the decoration in the saved title so it never changes on reload.
String profileMusicTitleWithEmoji(
  String base,
  Iterable<String> existing, {
  required String seed,
}) {
  // Accept both the older two-space titles and new one-space titles. The
  // suffix itself has no spaces (including emoji pairs).
  final suffixes = existing
      .map((title) => title.trimRight().split(RegExp(r'\s+')).last)
      .toSet();
  final stem = base.trimRight();
  var hash = 17;
  for (final char in seed.codeUnits) {
    hash = (hash * 31 + char) & 0x7fffffff;
  }
  final count = _trackEmoji.length;
  for (var i = 0; i < count; i++) {
    final emoji = _trackEmoji[(hash + i) % count];
    if (!suffixes.contains(emoji)) return '$stem $emoji';
  }
  // Prefer one emoji; after that, distinct pairs cover the 499-track limit.
  for (var i = 0; i < count * count; i++) {
    final j = (hash + i) % (count * count);
    final pair = '${_trackEmoji[j ~/ count]}${_trackEmoji[j % count]}';
    if (!suffixes.contains(pair)) return '$stem $pair';
  }
  return '$stem ${_trackEmoji[hash % count]}';
}
