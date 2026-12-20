import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:agysha/services/prefs.dart';
import 'package:agysha/services/settings_service.dart';
import 'package:agysha/theme/cyber_theme.dart';
import 'package:agysha/theme/new_year_keys.dart';
import 'package:agysha/theme/resident_theme.dart';
import 'package:agysha/widgets/exclusive_theme_tiles.dart';
import 'package:agysha/widgets/press_scale.dart';
import 'package:agysha/widgets/new_year_overlay.dart';

/// Четвёртая эксклюзивная тема «Новый год»: срок до 31.01.2027 включительно,
/// ручное возвращение из «Уголка разработчика», плавные тумблеры эффектов.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await initPrefs();
  });

  group('срок действия', () {
    test('до 31 января 2027 включительно тема в сезоне', () {
      expect(NewYearThemeKeys.inSeason(DateTime(2026, 12, 1)), isTrue);
      expect(NewYearThemeKeys.inSeason(DateTime(2027, 1, 31, 23, 59)), isTrue);
      expect(NewYearThemeKeys.inSeason(DateTime(2027, 2, 1)), isFalse);
    });

    test('после срока сама не возвращается', () {
      expect(
        SettingsService.isNewYearThemeAvailable(
          now: DateTime(2027, 3, 1),
          unlocked: false,
        ),
        isFalse,
      );
    });

    test('после срока доступна только при ручном возврате', () {
      expect(
        SettingsService.isNewYearThemeAvailable(
          now: DateTime(2027, 3, 1),
          unlocked: true,
        ),
        isTrue,
      );
    });

    test('в сезоне доступна независимо от даты установки', () {
      expect(
        SettingsService.isNewYearThemeAvailable(
          now: DateTime(2026, 11, 25),
          unlocked: false,
        ),
        isTrue,
      );
    });
  });

  group('эксклюзивные карточки без Нового года', () {
    Widget wrap({String? activeKey}) => MaterialApp(
      home: Scaffold(
        body: ExclusiveThemesRow(activeKey: activeKey, onSelect: (_) {}),
      ),
    );

    testWidgets('Нового года и отдельного Cyber psychos больше нет', (
      tester,
    ) async {
      await tester.pumpWidget(wrap());
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.byKey(const ValueKey('exclusive_tile_itshnik')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('exclusive_tile_resident')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('exclusive_tile_cyber')), findsNothing);
      expect(
        find.byKey(const ValueKey('exclusive_tile_newyear')),
        findsNothing,
      );
      expect(find.textContaining('Новый год'), findsNothing);
    });

    testWidgets('объединённая карточка называется RECYBERPSYCHOS', (
      tester,
    ) async {
      String? picked;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExclusiveThemesRow(
              activeKey: null,
              onSelect: (key) => picked = key,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('RECYBERPSYCHOS'), findsOneWidget);
      // Карточки компактнее прежних 150 px.
      expect(
        tester
            .getSize(find.byKey(const ValueKey('exclusive_tile_resident')))
            .height,
        lessThanOrEqualTo(128),
      );
      // Карточки наклоняются по-настоящему объёмно, как артефакты в профиле.
      final cardScales = tester.widgetList<PressScale>(
        find.descendant(
          of: find.byType(ExclusiveThemesRow),
          matching: find.byType(PressScale),
        ),
      );
      expect(cardScales, isNotEmpty);
      for (final scale in cardScales) {
        expect(scale.artworkPerspective, isTrue);
        expect(scale.maxTiltAngle, greaterThanOrEqualTo(0.42));
      }
      // Название темы полупрозрачное, сквозь него виден фон карточки.
      final title = tester.widget<Text>(find.text('RECYBERPSYCHOS'));
      expect(title.style!.color!.a, lessThan(0.9));
      final card = find.byKey(const ValueKey('exclusive_tile_resident'));
      final label = find.text('RECYBERPSYCHOS');
      double inkWidth() =>
          (tester.getTopRight(label) - tester.getTopLeft(label)).distance;
      final restWidth = inkWidth();
      final press = await tester.startGesture(
        tester.getCenter(card) + const Offset(45, -20),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      final pose = tester
          .widget<Transform>(
            find.descendant(
              of: card,
              matching: find.byKey(const ValueKey('press_scale_transform')),
            ),
          )
          .transform;
      expect(pose.isIdentity(), isTrue);
      expect(inkWidth(), closeTo(restWidth, 1e-5));
      await press.up();
      await tester.pump();
      expect(picked, ResidentPalette.key);
    });

    testWidgets('стиль Night City подсвечивает объединённую карточку', (
      tester,
    ) async {
      await tester.pumpWidget(wrap(activeKey: CyberPalette.key));
      await tester.pump(const Duration(milliseconds: 300));
      final selected = tester.widgetList<Semantics>(
        find.descendant(
          of: find.byType(ExclusiveThemesRow),
          matching: find.byType(Semantics),
        ),
      );
      expect(selected.any((node) => node.properties.selected ?? false), isTrue);
    });
  });

  group('фон «Нового года»', () {
    testWidgets('рисует снег и гирлянды под содержимым', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: NewYearBackdrop(child: SizedBox.expand())),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(CustomPaint), findsWidgets);
    });
  });
}
