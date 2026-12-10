import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/services/prefs.dart';
import 'package:agysha/widgets/ada_avatars.dart';
import 'package:agysha/widgets/ai_guide.dart';

void main() {
  test(
    'после инициализации prefs аватарка не откатывается на первый вариант',
    () async {
      SharedPreferences.setMockInitialValues({'ada_avatar_variant': 17});
      await initPrefs();
      adaAvatarVariant.value = 0;
      reloadAdaAvatarVariant();
      expect(adaAvatarVariant.value, 17);
    },
  );

  test('аватарки зеркалятся и не повторяются до конца полного круга', () {
    for (final start in [0, 17, adaAvatarVariantCount - 1]) {
      var current = start;
      final seen = <int>{current};
      for (var step = 1; step <= adaAvatarVariantCount; step++) {
        // A newly created cycler after a restart sees only the saved index.
        final next = const AdaAvatarCycler().next(current);
        expect(
          adaPortraitIsMirrored(next),
          isNot(adaPortraitIsMirrored(current)),
          reason: 'смена отражения на шаге $step',
        );
        if (step < adaAvatarVariantCount) {
          expect(seen.add(next), isTrue, reason: 'шаг $step: повтор $next');
        } else {
          expect(next, start);
        }
        current = next;
      }
      expect(seen, hasLength(adaAvatarVariantCount));
    }
  });
}
