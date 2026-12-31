import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../models/alarm.dart';
import 'alarm_scheduler.dart';
import 'json_file.dart';
import 'prefs.dart';
import '../utils/swallow.dart';

class AlarmService extends ChangeNotifier {
  static final AlarmService _instance = AlarmService._();
  factory AlarmService() => _instance;
  AlarmService._();

  List<Alarm> _alarms = [];
  String? _snapshot;
  bool _loaded = false;
  static const _key = 'alarms';

  List<Alarm> get alarms => List.unmodifiable(_alarms);

  /// Данные уже загружены с диска (в main() до первого кадра).
  bool get isLoaded => _loaded;


  /// «Сбросить всё» из настроек: удаляем и файл, и память. Одного удаления
  /// файла мало — [load] на пустом файле оставляет прежний список в памяти,
  /// и синглтон после refreshApp показал бы старые записи.
  Future<void> resetAll() async {
    _alarms = [];
    _snapshot = null;
    _loaded = false;
    notifyListeners();
    await JsonFile.remove(_key);
  }

  Future<void> load() async {
    final raw = await JsonFile.read(_key);
    _snapshot = raw;
    if (raw != null && raw.isNotEmpty) {
      _alarms = alarmsFromJson(raw);
    }
    _loaded = true;
    notifyListeners();
    // Pin-флаг теперь хранится непосредственно в JSON будильника.
    // Убираем восстановление из globalPrefs, которое могло перезаписывать
    // корректно импортированное значение.
  }

  Future<void> _save() async {
    if (!_loaded) return;
    final value = alarmsToJson(_alarms);
    if (_snapshot != null && value == _snapshot) return;
    final resolved = await JsonFile.writeWithSnapshotRetrying(
      _key,
      value,
      _snapshot,
    );
    _snapshot = resolved;
    if (resolved != value) _alarms = alarmsFromJson(resolved);
  }

  Future<void> add(Alarm alarm, {int? index}) async {
    final targetIndex = index == null
        ? _alarms.length
        : math.max(0, math.min(index, _alarms.length));
    _alarms.insert(targetIndex, alarm);
    notifyListeners();
    await _save();
  }

  Future<void> remove(String id) async {
    try {
      await AlarmScheduler.cancelAlarmClock(id.hashCode);
      await AlarmScheduler.stopRingingAlarm(id.hashCode);
    } catch (error, stack) {
      // Не смогли снять системный будильник: он может продолжать звонить,
      // поэтому причина обязана остаться в логе.
      swallow('alarm: cancel "$id"', error, stack);
    }
    _alarms.removeWhere((a) => a.id == id);
    notifyListeners();
    await _save();
  }

  Future<void> toggle(String id) async {
    final idx = _alarms.indexWhere((a) => a.id == id);
    if (idx != -1) {
      final alarm = _alarms[idx];
      alarm.enabled = !alarm.enabled;
      // Start the countdown transition before Android responds to cancellation.
      notifyListeners();
      if (!alarm.enabled) {
        try {
          await AlarmScheduler.cancelAlarmClock(id.hashCode);
          await AlarmScheduler.stopRingingAlarm(id.hashCode);
        } catch (_) {}
      }
      await _save();
    }
  }

  Future<void> update(Alarm alarm) async {
    final idx = _alarms.indexWhere((a) => a.id == alarm.id);
    if (idx != -1) {
      if (!alarm.enabled) {
        try {
          await AlarmScheduler.cancelAlarmClock(alarm.id.hashCode);
          await AlarmScheduler.stopRingingAlarm(alarm.id.hashCode);
        } catch (_) {}
      }
      _alarms[idx] = alarm;
      notifyListeners();
      await _save();
    }
  }

  /// Закрепляет/открепляет будильник.
  ///
  /// Дополнительно пишем признак в [globalPrefs] как страховку на случай,
  /// если файл-миграция отвалится в следующих билдах. На следующем запуске
  /// [load] сначала читает JSON, а потом пробегает по этим «бэкап-ключам»
  /// и восстанавливает pin-флаг, если он ещё не был записан в JSON.
  Future<void> pin(String id) async {
    if (!_loaded) await load();
    final idx = _alarms.indexWhere((a) => a.id == id);
    if (idx != -1) {
      _alarms[idx].pinned = !_alarms[idx].pinned;
      _alarms.sort((a, b) {
        if (a.pinned && !b.pinned) return -1;
        if (!a.pinned && b.pinned) return 1;
        return a.time.hour * 60 +
            a.time.minute -
            (b.time.hour * 60 + b.time.minute);
      });
      // Безопасный порядок: сначала файл (источник истины), потом notify,
      // потом уведомления слушателей и страховочная запись в prefs.
      // Если _save() упадёт — listeners не получат ложное состояние,
      // и prefs-бэкап не будет врать о якобы сохранённом пине.
      await _save();
      notifyListeners();
      try {
        await globalPrefs.setBool('alarm_pin_$id', _alarms[idx].pinned);
      } catch (_) {}
    }
  }

  Future<void> reorder(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _alarms.length) return;
    if (newIndex < 0 || newIndex > _alarms.length) return;
    // UI отдаёт индекс из `onReorderItem`, то есть уже БЕЗ сдвига на
    // удаление. Раньше сервис дополнительно вычитал единицу при
    // `oldIndex < newIndex` — двойная поправка возвращала элемент почти
    // на место, и перетаскивание двух соседних будильников не работало.
    final target = newIndex.clamp(0, _alarms.length - 1);
    if (oldIndex == target) return;
    final item = _alarms.removeAt(oldIndex);
    _alarms.insert(target.clamp(0, _alarms.length), item);
    notifyListeners();
    await _save();
  }

  Alarm? getById(String id) {
    try {
      return _alarms.firstWhere((a) => a.id == id);
    } catch (_) {
      return null;
    }
  }

  Future<void> forceSave() async {
    await _save();
  }

  /// Гасит ОДНОРАЗОВЫЕ будильники, которые уже прозвенели.
  ///
  /// Нативная сторона помечает сработавший одноразовый будильник
  /// (`AlarmScheduler.consumeFiredOneShots` — список читается и очищается
  /// ровно один раз). Такой будильник нужно выключить, иначе перепланировка
  /// на старте/возврате из фона снова взведёт его на ближайшее будущее
  /// время — «поставить один раз» тихо превращалось в «звонит каждый день».
  ///
  /// Возвращает число погашенных будильников. Безопасно вызывать когда
  /// угодно: на не-Android и при пустом списке это no-op.
  Future<int> disarmFiredOneShots() async {
    final fired = await AlarmScheduler.consumeFiredOneShots();
    final now = DateTime.now().millisecondsSinceEpoch;
    final keys = fired.toSet();
    var changed = 0;
    for (final a in _alarms) {
      final expiry = globalPrefs.getInt(a.fallbackExpiryKey);
      if (a.enabled && a.repeatDays.isEmpty &&
          (keys.contains(a.id.hashCode) || (expiry != null && expiry <= now))) {
        if (expiry != null) await globalPrefs.remove(a.fallbackExpiryKey);
        a.enabled = false;
        changed++;
      }
    }
    if (changed > 0) {
      notifyListeners();
      await _save();
    }
    return changed;
  }
}
