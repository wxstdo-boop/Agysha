/// Stable English profile names, independent of the source file title.
const _intros = [
  'No Saints in',
  'Dead Air over',
  'Pressure under',
  'Nothing Past',
  'Smoke above',
  'Teeth of',
  'Static from',
  'Rust on',
  'Midnight at',
  'Stay Dark in',
  'Break through',
  'Last Call at',
  'Lights Out in',
  'No Sleep after',
  'Rules Break in',
  'Wired into',
  'Never Trust',
  'Shadows Own',
  'Concrete Eats',
  'Silence Hits',
  'Run Past',
  'Blackout over',
  'Cold Start at',
  'Heat behind',
];
const _outros = [
  'the Redline',
  'the Underpass',
  'the Overdrive',
  'Dead City',
  'the Low End',
  'the Fault Line',
  'the Blacktop',
  'Sector Zero',
  'the Railyard',
  'the Floodlights',
  'the Backroom',
  'the Wreckage',
  'the Cutoff',
  'the Iron District',
  'the Dead Channel',
  'the Impact Zone',
  'the Pit',
  'the Outer Ring',
  'the Rust Belt',
  'the Night Shift',
  'the Exit Ramp',
  'the Kill Switch',
  'the Last Circuit',
  'the Blindspot',
];

String freshProfileTrackTitle(Iterable<String> taken, {required String seed}) {
  final used = taken.map((s) => s.trim().toLowerCase()).toSet();
  var hash = 17;
  for (final char in seed.codeUnits) {
    hash = (hash * 31 + char) & 0x7fffffff;
  }
  final size = _intros.length * _outros.length;
  for (var i = 0; i < size; i++) {
    // 37 and 576 are coprime: every pair is tried before repeating.
    final index = (hash + i * 37) % size;
    final title =
        '${_intros[index ~/ _outros.length]} ${_outros[index % _outros.length]}';
    if (!used.contains(title.toLowerCase())) return title;
  }
  // The profile holds at most 499 tracks, below the 576 unique pairs.
  for (var n = 2; ; n++) {
    final title = 'No Saints in Dead City — $n';
    if (!used.contains(title.toLowerCase())) return title;
  }
}

/// Recognize generic exports without rewriting human-authored titles.
String? profileSourceTrackTitle(String? value) {
  if (value == null) return null;
  final title = value
      .trim()
      .replaceFirst(
        RegExp(
          r'\.(?:mp3|wav|ogg|opus|m4a|aac|flac|aiff|wma)$',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
  if (title.isEmpty ||
      RegExp(
        r'^(?:(?:track|audio|untitled|unknown|record(?:ing)?|voice|download|profile|sound|aud|трек|аудио|запись)(?:[\s_-]*(?:audio|file|recording|export|\d+))*|[\d_\s-]+|[a-f\d]{16,})$',
        caseSensitive: false,
      ).hasMatch(title)) {
    return null;
  }
  return title;
}
