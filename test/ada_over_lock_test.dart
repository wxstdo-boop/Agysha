import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Ада по ярлыку, плитке и пузырю поднимает ОКНО приложения над ключгейрдом
/// телефона и открывает чат ПОВЕРХ PIN-экрана самого Agysha.
///
/// Это именно явная просьба: обычный запуск метку не ставит
/// (`shouldOpenAdaChatOnLaunch` гасит остаточную), поэтому «Ада сама вылезла
/// на пинкод» не возвращается.
void main() {
  String read(String path) => File(path).readAsStringSync();

  final activity = read(
    'android/app/src/main/kotlin/com/wetcorp/agysha/MainActivity.kt',
  );
  final main = read('lib/main.dart');

  test('окно приложения разрешено над ключгейрдом для запуска Ады', () {
    expect(activity.contains('private fun applyAdaWindowFlags()'), isTrue);
    expect(activity.contains('setShowWhenLocked(true)'), isTrue);
    expect(activity.contains('setTurnScreenOn(true)'), isTrue);
    // Флаг ставится в обоих путях: холодный старт и живая активность.
    expect(activity.contains('        applyAdaWindowFlags()\n'), isTrue);
    expect(
      RegExp(r'applyAdaWindowFlags\(\)').allMatches(activity).length,
      greaterThanOrEqualTo(3), // объявление + onCreate + onNewIntent
    );
    // Extra живёт до первого разбора: флаги читают её раньше, чем её
    // удаляет captureOpenAdaChat.
    final createStart = activity.indexOf('override fun onCreate');
    final create = activity.substring(
      createStart,
      activity.indexOf('private fun handleCancelAlarm', createStart),
    );
    expect(
      create.indexOf('applyAdaWindowFlags()'),
      lessThan(create.indexOf('captureOpenAdaChat(intent)')),
    );
  });

  test('флаг поверх блокировки не остаётся навсегда', () {
    expect(activity.contains('override fun onStop()'), isTrue);
    expect(activity.contains('adaOverLock = false'), isTrue);
  });

  test('PIN — явная просьба открывает чат Ады поверх себя', () {
    final lockStart = main.indexOf('void _goLock()');
    expect(lockStart, isNot(-1));
    final lock = main.substring(
      lockStart,
      main.indexOf('Future<void> refreshApp'),
    );
    // Просьбу запоминаем и возвращаем лист уже над замком.
    expect(
      lock.contains('final reopenAda = aiGuideChatOpen || _pendingAdaOpen;'),
      isTrue,
    );
    expect(
      lock.contains('_openAdaFromBubble('),
      isTrue,
      reason: 'чат обязан вернуться поверх PIN',
    );
    // Точка входа тоже открывает поверх PIN.
    expect(main.contains('final overLock = aiLockScreenVisible.value;'), isTrue);
    expect(
      main.contains('if (!force && !overLock && !_homeReady) {'),
      isTrue,
      reason: 'явная просьба обходит блокировку',
    );
    // Холодный старт тоже открывает чат поверх PIN.
    expect(
      RegExp(
        r'if \(_locked\) \{\s*WidgetsBinding\.instance\.addPostFrameCallback',
      ).hasMatch(main),
      isTrue,
    );
  });

  test('после разблокировки чат не теряется', () {
    expect(
      main.contains('if (aiGuideChatOpen) _pendingAdaOpen = true;'),
      isTrue,
    );
    expect(main.contains('void _flushPendingAda()'), isTrue);
    expect(main.contains('if (aiLockScreenVisible.value) return;'), isTrue);
    expect(main.contains('_openAdaFromBubble(force: true);'), isTrue);
    expect(
      read('lib/widgets/ai_guide.dart').contains('bool get aiGuideChatOpen'),
      isTrue,
    );
  });
}
