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
    this.italic = false,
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
  final bool italic;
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
    bool? italic,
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
      italic: italic ?? this.italic,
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
    if (italic) 'italic': true,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory DiaryEntry.fromJson(Map<String, dynamic> json) {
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
      title: json['title'] as String? ?? '',
      body: json['body'] as String? ?? '',
      mood: DiaryMood.fromName(json['mood'] as String?),
      tags: List<String>.unmodifiable(tags),
      pinned: json['pinned'] == true,
      italic: json['italic'] == true,
      pinOrder: (json['pinOrder'] as num?)?.toInt() ?? 0,
      createdAt: created,
      updatedAt: updated,
    );
  }
}
