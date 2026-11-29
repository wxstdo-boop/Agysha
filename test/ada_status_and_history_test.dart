import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:agysha/models/app_timer.dart';
import 'package:agysha/services/ai_guide_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Статус Ады', () {
    test('в плашке провайдер и модель: «Agnes • agnes-…»', () async {
      AiGuideService.recordModelUsed('Agnes AI · agnes-3.0-flash');
      // Метка публикуется с задержкой-дебюнсом (900 мс).
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(
        await AiGuideService.currentModelLabel(),
        'Agnes • agnes-3.0-flash',
      );
    });

    test('модель выживает после повторной публикации цепочки', () async {
      // Живой путь: провайдер заявил «Agnes • agnes-…», затем успех и
      // цепочка публикуют метку ещё раз. Второй вызов раньше затирал модель
      // голым «Agnes».
      AiGuideService.debugPublishProviderModel('Agnes', 'agnes-3.0-flash');
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(
        await AiGuideService.currentModelLabel(),
        'Agnes • agnes-3.0-flash',
      );
      AiGuideService.debugPublishProviderModel('LUMA', 'llama-3.3-70b');
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(await AiGuideService.currentModelLabel(), 'LUMA • llama-3.3-70b');
    });

    test('голое имя того же провайдера не стирает модель', () async {
      // Живой баг: плашка показывала «Agnes • agnes-…», а через мгновение
      // повтор публикации клал голое «Agnes» — модель мелькала и пропадала.
      AiGuideService.debugPublishProviderModel('Agnes', 'agnes-3.0-flash');
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(
        await AiGuideService.currentModelLabel(),
        'Agnes • agnes-3.0-flash',
      );

      AiGuideService.recordModelUsed('Agnes');
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(
        await AiGuideService.currentModelLabel(),
        'Agnes • agnes-3.0-flash',
      );

      // Тот же повтор, но через заявку цепочки (провайдер не назвал модель).
      AiGuideService.debugPublishProviderModel('Agnes', null);
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(
        await AiGuideService.currentModelLabel(),
        'Agnes • agnes-3.0-flash',
      );
    });

    test('подпись модели в конце чата читается синхронно', () async {
      // Внизу чата подпись рисуется по modelLabelTick: ей нужен готовый
      // label без Future, иначе на каждом кадре подпись пустела бы.
      AiGuideService.debugPublishProviderModel('Kilo', 'openrouter/free');
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(AiGuideService.shownModelLabel, 'Kilo • free');
    });

    test('имя без модели остаётся как есть', () async {
      AiGuideService.recordModelUsed('BlockRun');
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(await AiGuideService.currentModelLabel(), 'BlockRun');
    });
  });

  group('История чата после перезахода', () {
    test('без очистки видны и старые сообщения без метки времени', () {
      const old = AiMessage(isUser: false, text: 'старый ответ');
      expect(AiGuideService.visibleInChat(old, 0), isTrue);
    });

    test('сообщения новее очистки видны, старее — нет', () {
      final after = AiMessage(isUser: false, text: 'новое', ts: 2000);
      final before = AiMessage(isUser: false, text: 'старое', ts: 1000);
      expect(AiGuideService.visibleInChat(after, 1500), isTrue);
      expect(AiGuideService.visibleInChat(before, 1500), isFalse);
    });
  });

  group('Звуки таймера', () {
    test('у каждого звука таймера есть файл ассета', () {
      for (final name in AppTimer.sounds) {
        final file = File('assets/sounds/${name.toLowerCase()}.wav');
        expect(file.existsSync(), isTrue, reason: 'нет файла для $name');
      }
    });
  });
}
