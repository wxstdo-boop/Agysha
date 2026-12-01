import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('BootReceiver не открывает приложение после перезагрузки', () {
    final src = File(
      'android/app/src/main/kotlin/com/wetcorp/agysha/BootReceiver.kt',
    ).readAsStringSync();
    expect(src, isNot(contains('launchApp(')));
    expect(src, isNot(contains('startActivity(')));
    // Будильники по-прежнему восстанавливаются нативно.
    expect(src, contains('rescheduleFromManifest'));
  });
}
