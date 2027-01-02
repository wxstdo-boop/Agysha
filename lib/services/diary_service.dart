import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show compute;

import 'package:material_ui/material_ui.dart';

import '../models/diary_entry.dart';
import 'json_file.dart';
import 'prefs.dart';

/// Сервис личного дневника «Атараксия» с шифрованным локальным хранением.
class DiaryService extends ChangeNotifier {
  static final DiaryService _instance = DiaryService._();
  factory DiaryService() => _instance;
  DiaryService._() : _memoryOnly = false, capacity = maxEntries;

  /// Изолированный экземпляр для виджет- и юнит-тестов.
  @visibleForTesting
  DiaryService.inMemory({this.capacity = maxEntries}) : _memoryOnly = true {
    _loaded = true;
  }

  final bool _memoryOnly;
  static const _sectionKey = 'diary_selected_kind';
  DiaryKind _testKind = DiaryKind.life;

  DiaryKind get selectedKind => _memoryOnly
      ? _testKind
      : globalPrefs.getString(_sectionKey) == DiaryKind.dream.name
      ? DiaryKind.dream
      : DiaryKind.life;

  void selectKind(DiaryKind kind) {
    if (_memoryOnly) {
      _testKind = kind;
    } else {
      globalPrefs.setString(_sectionKey, kind.name);
    }
  }

  static const maxEntries = 1000000;
  final int capacity;
  List<DiaryEntry>? _sorted;

  @override
  void notifyListeners() {
    _sorted = null;
    super.notifyListeners();
  }

  void _checkSpace() {
    if (_entries.length >= capacity) throw StateError('Дневник заполнен');
  }

  // Older entries may already have longer tags. Allow keeping or removing
  // those tags without silently truncating the user's journal.
  void _validateTags(List<String> tags, [List<String> old = const []]) {
    if (tags.length > DiaryEntry.maxTags &&
        (tags.length > old.length || tags.any((tag) => !old.contains(tag)))) {
      throw ArgumentError('На запись можно добавить до 15 тегов');
    }
    for (final tag in tags) {
      if (tag.characters.length > DiaryEntry.maxTagLength &&
          !old.contains(tag)) {
        throw ArgumentError('Название тега длиннее 30 символов');
      }
    }
  }

  void _validate(String title, String body) {
    if ((title.length > DiaryEntry.maxTitle &&
            title.characters.length > DiaryEntry.maxTitle) ||
        (body.length > DiaryEntry.maxBody &&
            body.characters.length > DiaryEntry.maxBody)) {
      throw ArgumentError('Запись слишком длинная');
    }
  }

  static const _key = 'diary_data';
  List<DiaryEntry> _entries = [];
  String? _snapshot;
  bool _loaded = false;
  Future<void> _saveTail = Future<void>.value();
  int _saveRevision = 0;

  bool get isLoaded => _loaded;

  /// Записи в порядке отображения: закреплённые сверху, далее по новизне.
  List<DiaryEntry> get entries {
    if (_sorted != null) return _sorted!;
    final copy = List<DiaryEntry>.from(_entries)
      ..sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        if (a.pinned && a.pinOrder != b.pinOrder) {
          return a.pinOrder.compareTo(b.pinOrder);
        }
        final date = b.createdAt.compareTo(a.createdAt);
        return date == 0 ? b.id.compareTo(a.id) : date;
      });
    return _sorted = List<DiaryEntry>.unmodifiable(copy);
  }

  int get totalCount => _entries.length;

  /// Сколько записей сделано за последние 7 дней (включая сегодня).
  int get entriesThisWeek {
    final now = DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);
    final cutoff = startOfToday.subtract(const Duration(days: 6));
    return _entries.where((e) => !e.createdAt.isBefore(cutoff)).length;
  }

  /// Текущая серия дней с записями подряд (считая от сегодня или вчера).
  int get currentStreakDays {
    if (_entries.isEmpty) return 0;
    final days = <DateTime>{
      for (final e in _entries)
        DateTime(e.createdAt.year, e.createdAt.month, e.createdAt.day),
    };
    final now = DateTime.now();
    var cursor = DateTime(now.year, now.month, now.day);
    if (!days.contains(cursor)) {
      cursor = cursor.subtract(const Duration(days: 1));
      if (!days.contains(cursor)) return 0;
    }
    var streak = 0;
    while (days.contains(cursor)) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  Map<String, dynamic> _toMap() => <String, dynamic>{
    'entries': [for (final e in _entries) e.toJson()],
  };

  void _fromMap(Map<String, dynamic> m) {
    final raw = m['entries'];
    if (raw is List) {
      _entries = raw
          .whereType<Map<String, dynamic>>()
          .map(DiaryEntry.fromJson)
          .toList();
    } else {
      _entries = [];
    }
  }

  Future<void>? _loading;
  Future<void> load() {
    if (_loaded) return Future<void>.value();
    return _loading ??= _readDiary().whenComplete(() => _loading = null);
  }

  static List<DiaryEntry> _decodeStored(String raw) {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return (map['entries'] as List)
        .map((e) => DiaryEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> _readDiary() async {
    if (_memoryOnly) {
      _loaded = true;
      notifyListeners();
      return;
    }
    if (_loaded) return;
    final raw = await JsonFile.read(_key);
    if (raw != null && raw.isNotEmpty) {
      _entries = raw.length > 128 * 1024
          ? await compute(_decodeStored, raw)
          : _decodeStored(raw);
    }
    _snapshot = raw;
    _loaded = true;
    notifyListeners();
  }

  Future<void> resetAll() async {
    selectKind(DiaryKind.life);
    _entries = [];
    _snapshot = null;
    _loaded = false;
    _saveRevision++;
    notifyListeners();
    await _saveTail;
    if (!_memoryOnly) await JsonFile.remove(_key);
  }

  Future<void> _save() {
    if (_memoryOnly) return Future<void>.value();
    _saveRevision++;
    final result = _saveTail.then((_) => _writeLatest());
    _saveTail = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace _) {
        debugPrint('Diary could not be saved: ${error.runtimeType}');
      },
    );
    return result;
  }

  Future<void> _writeLatest() async {
    if (!_loaded) return;
    final value = jsonEncode(_toMap());
    if (value == _snapshot) return;
    final revision = _saveRevision;
    final resolved = await JsonFile.writeWithSnapshotRetrying(
      _key,
      value,
      _snapshot,
    );
    if (!_loaded) return;
    _snapshot = resolved;
    if (resolved != value && revision == _saveRevision) {
      _fromMap(jsonDecode(resolved) as Map<String, dynamic>);
      notifyListeners();
    }
  }

  Future<void> forceSave() => _save();

  Future<String?> backupData() async {
    await _saveTail;
    if (_memoryOnly) return jsonEncode(_toMap());
    return JsonFile.read(_key);
  }

  static List<DiaryEntry> decodeBackup(Object? data) {
    if (data is! String) throw const FormatException('Некорректный дневник');
    final decoded = jsonDecode(data);
    if (decoded is! Map || decoded['entries'] is! List) {
      throw const FormatException('В копии нет списка записей');
    }
    final rows = decoded['entries'] as List;
    if (rows.length > maxEntries) throw StateError('Дневник заполнен');
    return rows.map((row) {
      if (row is! Map<String, dynamic> ||
          row['id'] is! String ||
          (row['id'] as String).trim().isEmpty ||
          row['body'] is! String ||
          row['title'] is! String ||
          DateTime.tryParse(row['createdAt'].toString()) == null ||
          DateTime.tryParse(row['updatedAt'].toString()) == null) {
        throw const FormatException('Повреждённая запись дневника');
      }
      return DiaryEntry.fromJson(row);
    }).toList();
  }

  Future<void> mergeBackup(String raw) async {
    final incoming = decodeBackup(raw);
    if (!_loaded) await load();
    await _saveTail;
    final merged = {for (final entry in _entries) entry.id: entry};
    for (final entry in incoming) {
      final current = merged[entry.id];
      if (current == null || entry.updatedAt.isAfter(current.updatedAt)) {
        merged[entry.id] = entry;
      }
    }
    if (merged.length > capacity) throw StateError('Дневник заполнен');
    final previous = _entries;
    _entries = merged.values.toList();
    notifyListeners();
    try {
      await _save();
    } catch (_) {
      _entries = previous;
      notifyListeners();
      rethrow;
    }
  }

  int _nextPinOrder() =>
      _entries.fold<int>(0, (n, e) => e.pinned ? max(n, e.pinOrder) : n) + 1;

  String _nextId() {
    final now = DateTime.now().microsecondsSinceEpoch;
    final salt = Random().nextInt(0xFFFF).toRadixString(16);
    return '${now}_$salt';
  }

  Future<DiaryEntry> addEntry({
    DiaryKind kind = DiaryKind.life,
    required String title,
    required String body,
    required DiaryMood mood,
    List<String> tags = const [],
    bool pinned = false,
    List<TextRange> bodyInk = const [],
    List<TextRange> titleInk = const [],
  }) async {
    if (!_loaded) await load();
    final now = DateTime.now();
    _checkSpace();
    _validate(title, body);
    final entry = DiaryEntry(
      kind: kind,
      id: _nextId(),
      title: title.trim(),
      body: body.trimRight(),
      bodyInk: bodyInk,
      titleInk: titleInk,
      mood: mood,
      tags: List<String>.unmodifiable(
        tags.map((t) => t.trim()).where((t) => t.isNotEmpty).toSet(),
      ),
      pinned: pinned,
      pinOrder: pinned ? _nextPinOrder() : 0,
      createdAt: now,
      updatedAt: now,
    );
    _validateTags(entry.tags);
    _entries.add(entry);
    notifyListeners();
    await _save();
    return entry;
  }

  Future<void> updateEntry(DiaryEntry updated) async {
    if (!_loaded) await load();
    final idx = _entries.indexWhere((e) => e.id == updated.id);
    if (idx == -1) return;
    _validate(updated.title, updated.body);
    _validateTags(updated.tags, _entries[idx].tags);
    final current = _entries[idx];
    _entries[idx] = updated.copyWith(
      updatedAt: DateTime.now(),
      pinOrder: !updated.pinned
          ? 0
          : current.pinned
          ? current.pinOrder
          : _nextPinOrder(),
    );
    notifyListeners();
    await _save();
  }

  Future<void> togglePin(String id) async {
    if (!_loaded) await load();
    final idx = _entries.indexWhere((e) => e.id == id);
    if (idx == -1) return;
    final current = _entries[idx];
    _entries[idx] = current.copyWith(
      pinned: !current.pinned,
      updatedAt: DateTime.now(),
      pinOrder: current.pinned ? 0 : _nextPinOrder(),
    );
    notifyListeners();
    await _save();
  }

  Future<DiaryEntry?> deleteEntry(String id) async {
    if (!_loaded) await load();
    final idx = _entries.indexWhere((e) => e.id == id);
    if (idx == -1) return null;
    final removed = _entries.removeAt(idx);
    notifyListeners();
    await _save();
    return removed;
  }

  Future<void> restoreEntry(DiaryEntry entry) async {
    if (!_loaded) await load();
    if (_entries.any((e) => e.id == entry.id)) return;
    _checkSpace();
    _entries.add(entry);
    notifyListeners();
    await _save();
  }
}
