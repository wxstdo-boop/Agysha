import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Окно ивента закрывается одинаково: крестиком, системной кнопкой «назад»
/// и свайп-жестом. Раньше «назад» снимал роут сразу — без fade/scale.
void main() {
  final src = File('lib/widgets/new_year_event_banner.dart').readAsStringSync();

  test('системный «назад» идёт через мягкий выход, а не pop кадром', () {
    expect(src.contains('PopScope('), isTrue);
    expect(src.contains('canPop: false'), isTrue);
    expect(src.contains('onPopInvokedWithResult'), isTrue);
    expect(src.contains('if (!didPop) _close();'), isTrue);
  });

  test('выход не спорит с волной шапок и кэширует карточку', () {
    expect(src.contains('_hatsCtrl.stop();'), isTrue);
    expect(src.contains('_open.stop();'), isTrue);
    expect(src.contains('RepaintBoundary('), isTrue);
  });
}
