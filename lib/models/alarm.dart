import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'wake_task.dart';
import '../utils/time_format.dart';

class Alarm {
  final String id;
  TimeOfDay time;
  List<int> repeatDays;
  String label;
  bool enabled;
  bool pinned;
  WakeUpTask taskType;
  bool vibrate;
  String soundName;
  String? customSoundPath;
  String notes;

  static const sounds = [
    'Custom',
    'Default',
    'Gentle',
    'Classic',
    'Digital',
    'Nature',
  ];

  Alarm({
    required this.id,
    required this.time,
    this.repeatDays = const [],
    this.label = '',
    this.enabled = true,
    this.pinned = false,
    this.taskType = WakeUpTask.none,
    this.vibrate = true,
    this.soundName = 'Default',
    this.customSoundPath,
    this.notes = '',
  });

  Alarm copyWith({
    TimeOfDay? time,
    List<int>? repeatDays,
    String? label,
    bool? enabled,
    bool? pinned,
    WakeUpTask? taskType,
    bool? vibrate,
    String? soundName,
    String? customSoundPath,
    String? notes,
  }) {
    return Alarm(
      id: id,
      time: time ?? this.time,
      repeatDays: repeatDays ?? this.repeatDays,
      label: label ?? this.label,
      enabled: enabled ?? this.enabled,
      pinned: pinned ?? this.pinned,
      taskType: taskType ?? this.taskType,
      vibrate: vibrate ?? this.vibrate,
      soundName: soundName ?? this.soundName,
      customSoundPath: customSoundPath ?? this.customSoundPath,
      notes: notes ?? this.notes,
    );
  }

  String get fallbackExpiryKey => 'alarm_once_expiry_$id';

  List<int> get weekdays =>
      repeatDays.where((d) => d >= 1 && d <= 7).toSet().toList()..sort();

  /// Use local calendar days so a change of UTC offset never shifts the hour.
  DateTime nextRing(DateTime now, {int? weekday}) {
    final days = weekday == null ? weekdays : [weekday];
    if (days.isEmpty && time.hour == now.hour && time.minute == now.minute) {
      return now.add(const Duration(seconds: 5));
    }
    for (var delta = 0; delta <= 7; delta++) {
      final at = DateTime(
        now.year,
        now.month,
        now.day + delta,
        time.hour,
        time.minute,
      );
      if (at.isAfter(now) && (days.isEmpty || days.contains(at.weekday))) {
        return at;
      }
    }
    throw StateError('Invalid weekday');
  }

  /// A weekly notification repeats on just one weekday. Reserve a stable
  /// negative ID per day, separate from the positive native alarm ID.
  Map<int, DateTime> fallbackTimes(DateTime now) {
    final days = weekdays;
    if (days.isEmpty || days.length == 7) return {id.hashCode: nextRing(now)};
    return {
      for (final day in days)
        -1 - 'alarm:$id:$day'.hashCode: nextRing(now, weekday: day),
    };
  }

  String get timeLabel => formatHmValues(time.hour, time.minute);

  Map<String, dynamic> toJson() => {
    'id': id,
    'hour': time.hour,
    'minute': time.minute,
    'repeatDays': repeatDays,
    'label': label,
    'enabled': enabled,
    'pinned': pinned,
    'taskType': taskType.name,
    'vibrate': vibrate,
    'soundName': soundName,
    'customSoundPath': customSoundPath,
    'notes': notes,
  };

  factory Alarm.fromJson(Map<String, dynamic> json) => Alarm(
    id: json['id'] as String,
    time: TimeOfDay(hour: json['hour'] as int, minute: json['minute'] as int),
    repeatDays:
        ((json['repeatDays'] as List?) ?? const [])
            .whereType<int>()
            .where((d) => d >= 1 && d <= 7)
            .toSet()
            .toList()
          ..sort(),
    label: json['label'] as String? ?? '',
    enabled: json['enabled'] is bool
        ? (json['enabled'] as bool)
        : json['enabled'] is num
        ? (json['enabled'] as num) != 0
        : true,
    pinned: json['pinned'] is bool
        ? (json['pinned'] as bool)
        : json['pinned'] is num
        ? (json['pinned'] as num) != 0
        : false,
    taskType: WakeUpTask.values.firstWhere(
      (e) => e.name == json['taskType'],
      orElse: () => WakeUpTask.none,
    ),
    vibrate: json['vibrate'] is bool
        ? (json['vibrate'] as bool)
        : json['vibrate'] is num
        ? (json['vibrate'] as num) != 0
        : true,
    soundName: json['soundName'] as String? ?? 'Default',
    customSoundPath: json['customSoundPath'] as String?,
    notes: json['notes'] as String? ?? '',
  );
}

String alarmsToJson(List<Alarm> alarms) {
  return jsonEncode(alarms.map((a) => a.toJson()).toList());
}

List<Alarm> alarmsFromJson(String json) {
  final list = jsonDecode(json) as List;
  return list.map((e) => Alarm.fromJson(e as Map<String, dynamic>)).toList();
}
