import 'package:material_ui/material_ui.dart';

enum DiaryKind {
  life('Жизнь', Icons.eco_rounded),
  dream('Сновидения', Icons.nights_stay_rounded);

  const DiaryKind(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Настроение записи в дневнике «Атараксия».
enum DiaryMood {
  calm('Спокойно', Icons.spa_rounded, Color(0xFF9F83FF)),
  inspired('Вдохновение', Icons.auto_awesome_rounded, Color(0xFFC084FC)),
  focused('В потоке', Icons.bolt_rounded, Color(0xFF7C4DFF)),
  grateful('Благодарность', Icons.favorite_rounded, Color(0xFFE07BFF)),
  tired('Усталость', Icons.nightlight_round, Color(0xFF7972A8)),
  anxious('Тревога', Icons.waves_rounded, Color(0xFF9E5CE6));

  const DiaryMood(this.label, this.icon, this.accent);

  final String label;
  final IconData icon;
  final Color accent;

  static DiaryMood fromName(String? name) {
    if (name == null) return DiaryMood.calm;
    for (final m in DiaryMood.values) {
      if (m.name == name) return m;
    }
    return DiaryMood.calm;
  }
}

/// Запись личного дневника, хранимая локально в зашифрованном виде.
class DiaryEntry {
  const DiaryEntry({
    this.kind = DiaryKind.life,
    required this.id,
    required this.title,
    required this.body,
    required this.mood,
    required this.tags,
    required this.pinned,
    this.pinOrder = 0,
    this.bodyInk = const [],
    this.titleInk = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  static const maxTags = 15;
  static const maxTagLength = 30;
  static const maxTitle = 100;
  static const maxBody = 800000;
  final DiaryKind kind;
  final String id;
  final String title;
  final String body;
  final DiaryMood mood;
  final List<String> tags;
  final bool pinned;
  final int pinOrder;
  final List<TextRange> bodyInk;
  final List<TextRange> titleInk;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Заголовок для карточки: явный заголовок или первая непустая строка текста.
  String get displayTitle {
    final trimmed = title.trim();
    if (trimmed.isNotEmpty) return trimmed;
    for (final line
        in body.trimLeft().characters.take(120).toString().split('\n')) {
      final t = line.trim();
      if (t.isNotEmpty) return t;
    }
    return 'Запись без названия';
  }

  DiaryEntry copyWith({
    DiaryKind? kind,
    String? id,
    String? title,
    String? body,
    DiaryMood? mood,
    List<String>? tags,
    bool? pinned,
    int? pinOrder,
    List<TextRange>? bodyInk,
    List<TextRange>? titleInk,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return DiaryEntry(
      kind: kind ?? this.kind,
      id: id ?? this.id,
      title: title ?? this.title,
      body: body ?? this.body,
      mood: mood ?? this.mood,
      tags: tags ?? this.tags,
      pinned: pinned ?? this.pinned,
      pinOrder: pinOrder ?? this.pinOrder,
      bodyInk: bodyInk ?? this.bodyInk,
      titleInk: titleInk ?? this.titleInk,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'kind': kind.name,
    'id': id,
    'title': title,
    'body': body,
    'mood': mood.name,
    'tags': tags,
    'pinned': pinned,
    'pinOrder': pinOrder,
    if (bodyInk.isNotEmpty)
      'bodyInk': [
        for (final r in bodyInk) [r.start, r.end],
      ],
    if (titleInk.isNotEmpty)
      'titleInk': [
        for (final r in titleInk) [r.start, r.end],
      ],
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory DiaryEntry.fromJson(Map<String, dynamic> json) {
    final body = json['body'] as String? ?? '';
    final title = json['title'] as String? ?? '';
    List<TextRange> decode(Object? raw, String source) {
      final result = <TextRange>[];
      if (raw is List) {
        for (final item in raw) {
          if (item case [int start, int end]) {
            if (start < (result.lastOrNull?.end ?? 0) ||
                end <= start ||
                end > source.length) {
              continue;
            }
            bool boundary(int i) =>
                i == source.length || (source.codeUnitAt(i) & 0xfc00) != 0xdc00;
            if (boundary(start) && boundary(end)) {
              result.add(TextRange(start: start, end: end));
            }
          }
        }
      }
      return List.unmodifiable(result);
    }

    final rawTags = json['tags'];
    final tags = rawTags is List
        ? rawTags
              .whereType<String>()
              .map((t) => t.trim())
              .where((t) => t.isNotEmpty)
              .toList()
        : const <String>[];
    final created =
        DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now();
    final updated =
        DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? created;
    return DiaryEntry(
      kind: json['kind'] == 'dream' ? DiaryKind.dream : DiaryKind.life,
      id: json['id'] as String? ?? created.microsecondsSinceEpoch.toString(),
      title: title,
      body: body,
      mood: DiaryMood.fromName(json['mood'] as String?),
      tags: List<String>.unmodifiable(tags),
      pinned: json['pinned'] == true,
      bodyInk: json['italic'] == true && body.isNotEmpty
          ? [TextRange(start: 0, end: body.length)]
          : decode(json['bodyInk'], body),
      titleInk: decode(json['titleInk'], title),
      pinOrder: (json['pinOrder'] as num?)?.toInt() ?? 0,
      createdAt: created,
      updatedAt: updated,
    );
  }
}
