import 'dart:convert';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../models/task.dart';
import 'json_file.dart';
import 'new_year_event_service.dart';
import 'prefs.dart';
import 'score_service.dart';

/// Потолок категорий записей.
const int kMaxCategories = 15;

/// То же после подарка 12-го дня («Полярный набор»).
const int kMaxPrizeCategories = 30;

class TaskService extends ChangeNotifier {
  static final TaskService _instance = TaskService._();
  factory TaskService() => _instance;
  TaskService._();

  List<Task> _tasks = [];
  List<String> _categories = [];
  String? _tasksSnapshot;
  String? _categoriesSnapshot;
  bool _loaded = false;
  static const _key = 'tasks';
  static const _catKey = 'task_categories';

  List<Task> get tasks => List.unmodifiable(_tasks);
  List<String> get categories => List.unmodifiable(_categories);

  /// Данные уже загружены с диска (в main() до первого кадра).
  bool get isLoaded => _loaded;

  /// Потолок категорий: 15, а с подарком 12-го дня — 30.
  int get maxCategories =>
      NewYearEventService().prizeGranted ? kMaxPrizeCategories : kMaxCategories;


  /// «Сбросить всё» из настроек: удаляем и файл, и память. Одного удаления
  /// файла мало — [load] на пустом файле оставляет прежний список в памяти,
  /// и синглтон после refreshApp показал бы старые записи.
  Future<void> resetAll() async {
    _tasks = [];
    _categories = [];
    _tasksSnapshot = null;
    _categoriesSnapshot = null;
    _loaded = false;
    notifyListeners();
    await JsonFile.remove(_key);
    await JsonFile.remove(_catKey);
  }

  Future<void> load() async {
    // Если файл с момента последнего известного состояния не менялся, то
    // прочитанное НЕ новее того, что уже в памяти: перетирать список нельзя.
    // Без этой проверки фоновый load() (он идёт при открытии экрана и из
    // «потянуть вниз») приезжал после быстрой отметки задачи и возвращал
    // галку назад — задача «сама» снималась.
    final knownTasks = _tasksSnapshot;
    final raw = await JsonFile.read(_key);
    final tasksChangedOnDisk = raw != knownTasks;
    _tasksSnapshot = raw;
    if (tasksChangedOnDisk && raw != null && raw.isNotEmpty) {
      _tasks = tasksFromJson(raw);
    }
    final knownCategories = _categoriesSnapshot;
    final catRaw = await JsonFile.read(_catKey);
    final categoriesChangedOnDisk = catRaw != knownCategories;
    _categoriesSnapshot = catRaw;
    if (categoriesChangedOnDisk && catRaw != null && catRaw.isNotEmpty) {
      final list = jsonDecode(catRaw) as List;
      _categories = list.map((e) => e as String).toList();
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    if (!_loaded) return;
    final value = tasksToJson(_tasks);
    // Автосохранение тикает каждые 10 секунд: если ничего не изменилось,
    // не переписываем файл (шифрование + полная запись) зря.
    if (_tasksSnapshot != null && value == _tasksSnapshot) return;
    final resolved = await JsonFile.writeWithSnapshotRetrying(
      _key,
      value,
      _tasksSnapshot,
    );
    // Снимок принимаем ВСЕГДА: при слиянии с чужим изменением он иначе
    // остаётся устаревшим, каждая следующая запись конфликтует так же,
    // и автосохранение молча перестаёт сохранять задачи.
    _tasksSnapshot = resolved;
    if (resolved != value) _tasks = tasksFromJson(resolved);
  }

  Future<void> _saveCategories() async {
    if (!_loaded) return;
    final value = jsonEncode(_categories);
    final resolved = await JsonFile.writeWithSnapshotRetrying(
      _catKey,
      value,
      _categoriesSnapshot,
    );
    _categoriesSnapshot = resolved;
    if (resolved != value) {
      _categories = (jsonDecode(resolved) as List).cast<String>();
    }
  }

  Future<bool> addCategory(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty ||
        trimmed.characters.length > 15 ||
        _categories.contains(trimmed)) {
      return false;
    }
    if (_categories.length >= maxCategories) return false;
    _categories.add(trimmed);
    notifyListeners();
    await _saveCategories();
    return true;
  }

  Future<bool> renameCategory(String oldName, String newName) async {
    final trimmed = newName.trim();
    final idx = _categories.indexOf(oldName);
    if (idx < 0 || trimmed.isEmpty) return false;
    if (oldName == trimmed) return true;
    if (trimmed.characters.length > 15 || _categories.contains(trimmed)) {
      return false;
    }
    _categories[idx] = trimmed;
    for (final t in _tasks) {
      if (t.category == oldName) t.category = trimmed;
    }
    notifyListeners();
    await _saveCategories();
    await _save();
    return true;
  }

  Future<void> removeCategory(String name) async {
    // Сначала снимаем категорию с задач — и сразу уведомляем слушателей,
    // чтобы карточки переехали в группу «Без категории» плавно, без
    // промежуточного состояния, когда фильтр показывает пустоту.
    _categories.remove(name);
    for (final t in _tasks) {
      if (t.category == name) t.category = '';
    }
    notifyListeners();
    await _saveCategories();
    await _save();
  }

  Future<void> add(Task task, {int? index}) async {
    final targetIndex = index == null
        ? _tasks.length
        : math.max(0, math.min(index, _tasks.length));
    _tasks.insert(targetIndex, task);
    notifyListeners();
    await _save();
  }

  Future<void> remove(String id) async {
    _tasks.removeWhere((t) => t.id == id);
    notifyListeners();
    await _save();
  }

  Future<bool> toggle(String id) async {
    final idx = _tasks.indexWhere((t) => t.id == id);
    if (idx == -1) return false;
    final wasDone = _tasks[idx].done;
    _tasks[idx].done = !wasDone;
    // Счётчик ВСЕХ выполненных задач (растёт всю жизнь) — Ада награждает за
    // вехи 5/10/25/50/100… Считаем только переходы в done=true; отмена
    // честно уменьшает счётчик, чтобы снятые галочки не «фармили» награды.
    final sign = _tasks[idx].done ? 1 : -1;
    // Слушателей будим ДО первого await: иначе список задач на экране
    // перестраивался только после записи prefs, и анимация переезда карточки
    // в архив стартовала раньше, чем карточка появлялась в новой полке —
    // переезд читался как «прыжок туда-сюда через фоны».
    notifyListeners();
    final total = (globalPrefs.getInt('ai_tasks_done_total') ?? 0) + sign;
    final clamped = total < 0 ? 0 : total;
    await globalPrefs.setInt('ai_tasks_done_total', clamped);
    await _save();
    // Очки за выполненную задачу: только при переходе в «сделано». Отмена
    // галочки копилку не уменьшает — достижения не отбираем.
    if (_tasks[idx].done) {
      await ScoreService().award(ScoreKind.task);
      await ScoreService().markActiveDay();
    }
    return _tasks[idx].done;
  }

  Future<void> update(Task task) async {
    final idx = _tasks.indexWhere((t) => t.id == task.id);
    if (idx != -1) {
      _tasks[idx] = task;
      notifyListeners();
      await _save();
    }
  }

  Future<void> reorder(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _tasks.length) return;
    // The UI can report `length` when an item is dropped after the last row.
    // List.insert accepts that position; rejecting it made the final slot
    // feel stuck and silently discarded the drag.
    if (newIndex < 0 || newIndex > _tasks.length) return;
    final destination = newIndex == _tasks.length ? newIndex - 1 : newIndex;
    if (destination == oldIndex) return;
    final item = _tasks.removeAt(oldIndex);
    _tasks.insert(destination, item);
    notifyListeners();
    await _save();
  }

  /// Перестановка категорий местами (драг-н-дроп в окне добавления).
  /// Индексы относятся к `_categories` без учета псевдо-категории «Без категории»
  /// (пустая строка), которая в UI добавляется спереди и не перемещается.
  Future<void> reorderCategories(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _categories.length) return;
    if (newIndex < 0 || newIndex > _categories.length) return;
    final destination = newIndex == _categories.length ? newIndex - 1 : newIndex;
    if (destination == oldIndex) return;
    final item = _categories.removeAt(oldIndex);
    _categories.insert(destination, item);
    notifyListeners();
    await _saveCategories();
  }

  Future<void> forceSave() async {
    await _save();
  }
}
