import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'ai_guide_service.dart';
import 'json_file.dart';
import 'prefs.dart';

/// Local, encrypted voice transcripts. This key is deliberately not part of
/// typed chat history, pins, chat sync, or the backup allowlist.
abstract final class AdaCallHistory {
  static const _ratingPrefix = 'ada_call_feedback_';
  static const _toneKey = 'ada_call_tone';
  static int? ratingFor(int? timestamp) =>
      globalPrefs.getInt('$_ratingPrefix$timestamp');
  static double get preferredRate => switch (globalPrefs.getInt(_toneKey)) {
    -1 => 0.91,
    1 => 1.01,
    _ => 0.98,
  };

  static Future<void> rate(int? timestamp, int rating) async {
    await globalPrefs.setInt(_toneKey, rating);
    if (timestamp != null) {
      await globalPrefs.setInt('$_ratingPrefix$timestamp', rating);
    }
  }

  static const _key = 'ada_call_ephemeral_history';
  static const _lifetime = Duration(hours: 24);
  static Timer? _midnight;

  /// Hide a reply after 24 elapsed hours, including across daylight savings.
  static bool visible(AiMessage message, DateTime now) {
    final ts = message.ts;
    return ts != null &&
        now.millisecondsSinceEpoch < ts + _lifetime.inMilliseconds;
  }

  /// Materially remove it at the first midnight at or after expiry.
  static bool retainOnDisk(AiMessage message, DateTime now) {
    final ts = message.ts;
    if (ts == null) return false;
    final expiry = DateTime.fromMillisecondsSinceEpoch(ts).add(_lifetime);
    final midnight = DateTime(expiry.year, expiry.month, expiry.day);
    final purgeAt = expiry == midnight
        ? midnight
        : DateTime(expiry.year, expiry.month, expiry.day + 1);
    return now.isBefore(purgeAt);
  }

  /// Run after startup/resume, and again each local midnight while running.
  static void maintain() {
    _midnight?.cancel();
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(next.difference(now), maintain);
    unawaited(_update());
  }

  static Future<void> append(AiMessage message) => _update(append: message);

  /// Read for Ada's interactive context only, not for chat history or sync.
  /// Rows retained until midnight are no longer visible after 24 hours.
  static Future<List<AiMessage>> recentForConversation() async {
    final raw = await JsonFile.read(_key);
    if (raw == null) return const [];
    final now = DateTime.now();
    return [
      for (final item in jsonDecode(raw) as List<dynamic>)
        if (item is Map<String, dynamic>)
          if (AiMessage.fromJson(item) case final row when visible(row, now))
            row,
    ];
  }

  static Future<void> clear() async {
    await JsonFile.writeReplacing(_key, '[]');
    for (final key in globalPrefs.getKeys()) {
      if (key == _toneKey || key.startsWith(_ratingPrefix)) {
        await globalPrefs.remove(key);
      }
    }
  }

  static Future<void> _update({AiMessage? append}) async {
    try {
      await JsonFile.mutate(_key, (raw) {
        if (raw == null && append == null) return null;
        final now = DateTime.now();
        final rows = <AiMessage>[
          if (raw != null)
            for (final item in jsonDecode(raw) as List<dynamic>)
              AiMessage.fromJson(item as Map<String, dynamic>),
          ?append,
        ];
        return jsonEncode([
          for (final row in rows)
            if (retainOnDisk(row, now)) row.toJson(),
        ]);
      });
    } catch (_) {
      debugPrint('Could not update local Ada voice history');
    }
  }
}
