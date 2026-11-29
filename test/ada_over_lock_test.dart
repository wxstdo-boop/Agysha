import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Ада по ярлыку и плитке обязана открываться ПОВЕРХ PIN-экрана телефона:
/// и окно Android не должно ждать разблокировки, и экран PIN приложения не
/// должен сносить открытый лист чата.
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
    // Ушли в фон — окно возвращается за ключгейрд, иначе приложение так и
    // висело бы над PIN до следующего запуска.
    expect(activity.contains('override fun onStop()'), isTrue);
    expect(activity.contains('adaOverLock = false'), isTrue);
  });

  test('экран PIN не теряет открытый чат Ады', () {
    final lockStart = main.indexOf('void _goLock()');
    expect(lockStart, isNot(-1));
    final lock = main.substring(lockStart, main.indexOf('Future<void> refreshApp'));
    expect(
      lock.contains('final reopenAda = aiGuideChatOpen || _pendingAdaOpen;'),
      isTrue,
    );
    expect(lock.contains('_openAdaFromBubble(force: true)'), isTrue);
    // Разблокировка не должна съедать уже открытый чат: Home заменяет стек.
    expect(main.contains('if (aiGuideChatOpen) _pendingAdaOpen = true;'), isTrue);
    // Холодный старт сразу на PIN: просьбу ярлыка исполняем поверх PIN.
    expect(main.contains('if (_locked) {'), isTrue);
    // На PIN не ждём «Home на экране» — иначе чат откроется только после
    // разблокировки, а это и есть жалоба «не открывает поверх PIN».
    expect(
      main.contains('if (!force && !overLock && !_homeReady) {'),
      isTrue,
    );
    expect(main.contains('void _openAdaFromBubble({bool force = false})'), isTrue);
    expect(
      read('lib/widgets/ai_guide.dart').contains('bool get aiGuideChatOpen'),
      isTrue,
    );
  });
}
