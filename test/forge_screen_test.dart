import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:agysha/l10n/locale_provider.dart';
import 'package:agysha/screens/forge_screen.dart';
import 'package:agysha/services/forge_runner.dart';
import 'package:agysha/services/forge_agent.dart';
import 'package:agysha/services/forge_chat_store.dart';
import 'package:agysha/services/forge_service.dart';
import 'package:agysha/services/json_file.dart';
import 'package:agysha/utils/design_tokens.dart';
import 'package:agysha/widgets/chat_clear_button.dart';

/// Жалоба: «вставленный токен не сохраняется». Проверяем именно это —
/// токен, положенный в хранилище, при новом открытии экрана подставляется
/// в поле, а не теряется.
MockClient _okClient() => MockClient((request) async {
  final path = request.url.path;
  if (path == '/user') {
    return http.Response(
      jsonEncode({'login': 'wxstdo-boop'}),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
  if (path == '/repos/wxstdo-boop/agysha') {
    return http.Response(
      jsonEncode({
        'default_branch': 'main',
        'permissions': {'push': true},
      }),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
  // Ветки и PR: агент создаёт рабочую ветку, коммитит и открывает PR.
  if (path.contains('/git/ref/heads/')) {
    return http.Response(
      jsonEncode({
        'object': {'sha': 'base-sha'},
      }),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
  if (path == '/repos/wxstdo-boop/agysha/git/refs') {
    return http.Response(
      jsonEncode({'ref': 'refs/heads/forge/x'}),
      201,
      headers: {'content-type': 'application/json'},
    );
  }
  if (path.startsWith('/repos/wxstdo-boop/agysha/contents/')) {
    if (request.method == 'PUT') {
      return http.Response(
        jsonEncode({
          'content': {'path': 'a.txt'},
        }),
        201,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response(
      '{"message":"Not Found"}',
      404,
      headers: {'content-type': 'application/json'},
    );
  }
  if (path == '/repos/wxstdo-boop/agysha/pulls') {
    return http.Response(
      jsonEncode({'html_url': 'https://github.com/wxstdo-boop/agysha/pull/1'}),
      201,
      headers: {'content-type': 'application/json'},
    );
  }
  return http.Response(
    '{}',
    200,
    headers: {'content-type': 'application/json'},
  );
});

Widget _wrap(Widget child) => LocaleProvider(
  locale: const Locale('ru'),
  child: MaterialApp(home: child),
);

/// Хранилище, которое «сломано»: так ведёт себя Keystore после смены
/// подписи или переустановки — запись осталась, а ключ шифрования потерян,
/// и чтение падает с исключением.
class _BrokenStore implements ForgeTokenStore {
  _BrokenStore({this.failRead = true, this.failWrite = false});

  final bool failRead;
  final bool failWrite;
  String? _value;

  @override
  Future<String?> read() async {
    if (failRead) throw Exception('Keystore: ключ шифрования не найден');
    return _value;
  }

  @override
  Future<void> write(String value) async {
    if (failWrite) throw Exception('Keystore: запись отклонена');
    _value = value;
  }

  @override
  Future<void> delete() async => _value = null;
}

/// Модель-скрипт: отвечает по заранее заданному сценарию. Настоящий
/// провайдер — внешний сервис, в тесте ему не место.
class _ScriptedChat implements ForgeChat {
  _ScriptedChat(this.replies);

  @override
  String? get lastModel => null;

  /// Сценарий: список ответов по порядку. Каждый следующий вызов берёт
  /// следующий ответ, последний повторяется.
  final List<ForgeChatReply> replies;
  final List<List<Map<String, dynamic>>> seen = [];
  int _i = 0;

  @override
  Future<ForgeChatReply> complete(
    List<Map<String, dynamic>> messages,
    List<Map<String, dynamic>> tools,
  ) async {
    seen.add(messages.map(Map<String, dynamic>.from).toList());
    final reply = replies[_i < replies.length ? _i : replies.length - 1];
    _i++;
    return reply;
  }
}

/// Модель-скрипт с паузой: ход длится дольше, чем экран остаётся на месте.
class _SlowScriptedChat extends _ScriptedChat {
  _SlowScriptedChat(super.replies);

  @override
  Future<ForgeChatReply> complete(
    List<Map<String, dynamic>> messages,
    List<Map<String, dynamic>> tools,
  ) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return super.complete(messages, tools);
  }
}

/// Модель, которая «думает» бесконечно: так проверяется «Стоп».
class _HangChat implements ForgeChat {
  final Completer<void> _never = Completer<void>();

  @override
  String? get lastModel => null;

  @override
  Future<ForgeChatReply> complete(
    List<Map<String, dynamic>> messages,
    List<Map<String, dynamic>> tools,
  ) async {
    await _never.future;
    return const ForgeChatReply();
  }
}

/// Ответ-правка: пишет файл. Затем [finish] завершает ход и открывает PR.
ForgeChatReply _write(String path) => ForgeChatReply(
  toolCalls: [
    ForgeToolCall(
      id: 'w1',
      name: 'write_file',
      arguments: {'path': path, 'content': 'x'},
    ),
  ],
);

const _finish = ForgeChatReply(
  toolCalls: [
    ForgeToolCall(id: 'f1', name: 'finish', arguments: {'summary': 'Готово'}),
  ],
);

/// Текст пузыря чата. Реплики рисуются через SelectableText, поэтому
/// обычный find.text их не находит — ищем по обоим типам.
/// Текст пузыря: реплики рендерятся через `SelectableText.rich`, поэтому
/// читаем и `data`, и `textSpan`.
String _widgetText(Widget w) => w is Text
    ? (w.data ?? w.textSpan?.toPlainText() ?? '')
    : w is SelectableText
    ? (w.data ?? w.textSpan?.toPlainText() ?? '')
    : '';

Finder _chatText(String value) =>
    find.byWidgetPredicate((w) => _widgetText(w) == value);

Finder _chatTextContaining(String part) =>
    find.byWidgetPredicate((w) => _widgetText(w).contains(part));

/// Развернуть поверхность теста: история чата уезжает вниз, и без высокого
/// экрана ListView просто не строит пузыри — их не найти в дереве.
void _tallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 3600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// Нажать «Отправить» и дождаться конца хода. Чтение своего ключа ИИ —
/// настоящий доступ к хранилищу, и поддельные часы теста его не двигают,
/// поэтому ход прогоняем в «живом» времени.
Future<void> _sendAndSettle(WidgetTester tester) async {
  final sendButton = tester.widget<FilledButton>(
    find.byKey(const ValueKey('forge_send')),
  );
  await tester.runAsync(() async {
    sendButton.onPressed!();
    // Ход целиком идёт в «живом» времени (чтение ключа, шаги агента), а
    // поддельные часы теста его не двигают. Даём ему завершиться.
    await Future<void>.delayed(const Duration(seconds: 2));
    // Мигающий курсор живёт настоящим таймером: снимаем фокус ещё здесь,
    // иначе таймер сработает после конца теста, когда виджета уже нет.
    FocusManager.instance.primaryFocus?.unfocus();
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await tester.pumpAndSettle();
}

void main() {
  late Directory tmpDir;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    JsonFile.resetForTesting();
    JsonFile.useEncryptionKeyForTesting(List<int>.filled(32, 1));
    tmpDir = await Directory.systemTemp.createTemp('agysha_forge_chat');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async {
            if (call.method == 'getApplicationDocumentsDirectory') {
              return tmpDir.path;
            }
            return null;
          },
        );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    try {
      await tmpDir.delete(recursive: true);
    } catch (_) {}
  });
  testWidgets('агент запускается без ключа ИИ — на бесплатном пуле', (
    tester,
  ) async {
    _tallSurface(tester);
    // Ключ ИИ в настройках не задан: раньше экран показывал «добавь ключ».
    // Экран высокий — разворачиваем поверхность, чтобы карточка результата
    // была видна без прокрутки.
    tester.view.physicalSize = const Size(1200, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final store = InMemoryForgeTokenStore();
    await store.write('ghp_saved_token');
    final service = ForgeService(client: _okClient(), store: store);

    await tester.pumpWidget(
      _wrap(
        ForgeScreen(
          owner: 'wxstdo-boop',
          repo: 'agysha',
          service: service,
          runner: ForgeRunner(),
          chatFactory: (apiKey) => _ScriptedChat([_write('a.txt'), _finish]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('forge_input_field')),
      'создай a.txt',
    );
    await _sendAndSettle(tester);

    // Ход дошёл до PR: значит ключ ИИ не потребовался.
    expect(_chatTextContaining('pull/1'), findsOneWidget);
    expect(_chatTextContaining('ключ ИИ'), findsNothing);
    // Вопрос пользователя остался в истории чата.
    expect(_chatText('создай a.txt'), findsOneWidget);
  });

  testWidgets('уход с экрана не обрывает прогон агента', (tester) async {
    // Жалоба: «при выходе из кузницы работа останавливаться не должна».
    // Ход живёт в ForgeRunner, поэтому экран можно закрыть на полпути.
    _tallSurface(tester);
    final runner = ForgeRunner();
    final store = InMemoryForgeTokenStore();
    await store.write('ghp_saved_token');
    final service = ForgeService(client: _okClient(), store: store);

    await tester.runAsync(() async {
      await tester.pumpWidget(
        _wrap(
          ForgeScreen(
            owner: 'wxstdo-boop',
            repo: 'agysha',
            service: service,
            runner: runner,
            chatFactory: (apiKey) =>
                _SlowScriptedChat([_write('a.txt'), _finish]),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('forge_input_field')),
      'создай a.txt',
    );
    final sendButton = tester.widget<FilledButton>(
      find.byKey(const ValueKey('forge_send')),
    );
    await tester.runAsync(() async {
      sendButton.onPressed!();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });

    // Экран закрывается, пока агент ещё думает.
    await tester.pumpWidget(_wrap(const SizedBox.shrink()));
    await tester.pump();

    await tester.runAsync(() async {
      for (var i = 0; i < 300 && runner.running; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });

    expect(runner.running, isFalse);
    expect(runner.finished, isNotNull);
    expect(runner.finished!.pullRequestUrl, contains('pull/1'));
    expect(runner.finished!.text, 'Готово');
  });

  testWidgets('уход приложения в фон не обрывает прогон агента', (
    tester,
  ) async {
    // Телефон блокируют или уходят в другое приложение посреди хода:
    // прогон живёт в ForgeRunner, а не в жизненном цикле экрана.
    _tallSurface(tester);
    final runner = ForgeRunner();
    final store = InMemoryForgeTokenStore();
    await store.write('ghp_saved_token');
    final service = ForgeService(client: _okClient(), store: store);

    await tester.runAsync(() async {
      await tester.pumpWidget(
        _wrap(
          ForgeScreen(
            owner: 'wxstdo-boop',
            repo: 'agysha',
            service: service,
            runner: runner,
            chatFactory: (apiKey) =>
                _SlowScriptedChat([_write('a.txt'), _finish]),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('forge_input_field')),
      'создай a.txt',
    );
    final sendButton = tester.widget<FilledButton>(
      find.byKey(const ValueKey('forge_send')),
    );
    await tester.runAsync(() async {
      sendButton.onPressed!();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });

    // Полная цепочка переходов: framework не принимает resumed сразу после
    // paused, а в реальной жизни экран проходит inactive → hidden → paused.
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();

    await tester.runAsync(() async {
      for (var i = 0; i < 300 && runner.running; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });

    for (final state in const [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();

    expect(runner.running, isFalse);
    // Экран открыт, поэтому готовый ответ он уже забрал в чат.
    expect(_chatTextContaining('pull/1'), findsOneWidget);
  });

  testWidgets('вопрос без правок не создаёт ветку и PR', (tester) async {
    _tallSurface(tester);
    // Раньше любой запуск сразу заводил ветку и требовал finish. Теперь
    // на вопрос агент просто отвечает текстом.
    final store = InMemoryForgeTokenStore();
    await store.write('ghp_saved_token');
    final service = ForgeService(client: _okClient(), store: store);

    await tester.pumpWidget(
      _wrap(
        ForgeScreen(
          owner: 'wxstdo-boop',
          repo: 'agysha',
          service: service,
          runner: ForgeRunner(),
          chatFactory: (apiKey) => _ScriptedChat([
            const ForgeChatReply(text: 'Точка входа в lib/main.dart.'),
          ]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('forge_input_field')),
      'где точка входа?',
    );
    await _sendAndSettle(tester);

    expect(_chatText('Точка входа в lib/main.dart.'), findsOneWidget);
    expect(_chatTextContaining('pull/'), findsNothing);
  });

  testWidgets('после отправки поле отпускает клавиатуру', (tester) async {
    // Жалоба: «ввод закрыл, а клавиатура снова вылезает». Фокус оставался
    // в поле, и после очистки текста IME поднимался обратно.
    _tallSurface(tester);
    final store = InMemoryForgeTokenStore();
    await store.write('ghp_saved_token');
    final service = ForgeService(client: _okClient(), store: store);
    await tester.pumpWidget(
      _wrap(
        ForgeScreen(
          owner: 'wxstdo-boop',
          repo: 'agysha',
          service: service,
          runner: ForgeRunner(),
          chatFactory: (_) =>
              _ScriptedChat([const ForgeChatReply(text: 'Привет.')]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('forge_input_field')),
      'привет',
    );
    await tester.pump();
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('forge_input_field')),
    );
    expect(field.focusNode?.hasFocus, isTrue);

    await tester.runAsync(() async {
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('forge_send')))
          .onPressed!();
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    await tester.pump();

    expect(
      field.focusNode?.hasFocus,
      isFalse,
      reason: 'после отправки клавиатура не должна выезжать обратно',
    );
  });

  testWidgets('история чата восстанавливается из хранилища', (tester) async {
    // Разговор хранится в зашифрованном файле: здесь он уже записан, а
    // экран должен его показать. Чтение файла — настоящий ввод-вывод,
    // поэтому открытие идёт в «живом» времени.
    _tallSurface(tester);
    await tester.runAsync(() async {
      await ForgeChatStore.save(const [
        ForgeChatMessage(isUser: true, text: 'привет', ts: 1),
        ForgeChatMessage(isUser: false, text: 'Отвечаю из истории.', ts: 2),
      ]);
    });

    final store = InMemoryForgeTokenStore();
    await store.write('ghp_saved_token');
    final service = ForgeService(client: _okClient(), store: store);

    await tester.runAsync(() async {
      await tester.pumpWidget(
        _wrap(
          ForgeScreen(
            owner: 'wxstdo-boop',
            repo: 'agysha',
            service: service,
            runner: ForgeRunner(),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    expect(_chatText('привет'), findsOneWidget);
    expect(_chatText('Отвечаю из истории.'), findsOneWidget);
  });

  testWidgets('сохранённый токен подставляется при открытии экрана', (
    tester,
  ) async {
    final store = InMemoryForgeTokenStore();
    await store.write('ghp_saved_token');
    final service = ForgeService(client: _okClient(), store: store);

    await tester.pumpWidget(
      _wrap(
        ForgeScreen(owner: 'wxstdo-boop', repo: 'agysha', service: service),
      ),
    );
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('forge_token_field')),
    );
    // Сохранённый ключ НЕ кладём в контроллер: иначе при запуске поле на
    // кадр показывало его открытым текстом. Вместо ключа — подпись-маска.
    expect(field.controller?.text, isEmpty);
    expect(field.obscureText, isTrue);
    expect(field.decoration?.hintText, contains('Ключ сохранён'));
  });

  testWidgets('кнопка очистки чата постоянная, даже когда история пуста', (
    tester,
  ) async {
    final service = ForgeService(
      client: _okClient(),
      store: InMemoryForgeTokenStore(),
    );
    await tester.pumpWidget(
      _wrap(
        ForgeScreen(owner: 'wxstdo-boop', repo: 'agysha', service: service),
      ),
    );
    await tester.pumpAndSettle();

    // Раньше кнопка появлялась только с первым сообщением: шапка прыгала.
    // Теперь это своя метёлка с искрой, и без истории она на месте, но неактивна.
    expect(find.byType(ChatClearButton), findsOneWidget);
    expect(
      tester.widget<ChatClearButton>(find.byType(ChatClearButton)).onPressed,
      isNull,
    );
  });

  testWidgets('заголовок экрана — «AdaCode» в стиле разделов настроек', (
    tester,
  ) async {
    final service = ForgeService(
      client: _okClient(),
      store: InMemoryForgeTokenStore(),
    );
    await tester.pumpWidget(
      _wrap(
        ForgeScreen(owner: 'wxstdo-boop', repo: 'agysha', service: service),
      ),
    );
    await tester.pumpAndSettle();

    final title = tester.widget<Text>(find.text('AdaCode'));
    final cs = Theme.of(tester.element(find.text('AdaCode'))).colorScheme;
    expect(title.style?.fontWeight, cs.sectionHeading.fontWeight);
    expect(title.style?.color, cs.sectionHeading.color);
  });

  testWidgets('вход: блоки проявляются ступенями, а не появляются рывком', (
    tester,
  ) async {
    final service = ForgeService(
      client: _okClient(),
      store: InMemoryForgeTokenStore(),
    );
    await tester.pumpWidget(
      _wrap(
        ForgeScreen(owner: 'wxstdo-boop', repo: 'agysha', service: service),
      ),
    );
    // Первый кадр после входа запускает контроллер (его тик ещё нулевой),
    // затем сдвигаем время в середину входной лестницы: таблетка модели уже
    // проявляется, но ещё не полностью, а токен и чат только начинают.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final pillFades = tester
        .widgetList<FadeTransition>(
          find.ancestor(
            of: find.textContaining('Авто'),
            matching: find.byType(FadeTransition),
          ),
        )
        .map((f) => f.opacity.value)
        .toList();
    expect(pillFades.any((v) => v > 0 && v < 1), isTrue);

    await tester.pumpAndSettle();
    final settled = tester
        .widgetList<FadeTransition>(
          find.ancestor(
            of: find.textContaining('Авто'),
            matching: find.byType(FadeTransition),
          ),
        )
        .map((f) => f.opacity.value)
        .toList();
    expect(settled, isNotEmpty);
    expect(settled.every((v) => v == 1), isTrue);
  });

  testWidgets('поле токена скрыто и без «глазка»', (tester) async {
    final store = InMemoryForgeTokenStore();
    await store.write('ghp_saved_token');
    final service = ForgeService(client: _okClient(), store: store);

    await tester.pumpWidget(
      _wrap(
        ForgeScreen(owner: 'wxstdo-boop', repo: 'agysha', service: service),
      ),
    );
    await tester.pumpAndSettle();

    final token = tester.widget<TextField>(
      find.byKey(const ValueKey('forge_token_field')),
    );
    expect(token.obscureText, isTrue);
    // Глазка быть не должно: секрет не раскрывается на экране.
    expect(find.byIcon(Icons.visibility_outlined), findsNothing);
    expect(find.byIcon(Icons.visibility_off_outlined), findsNothing);
    // Значок удаления на месте.
    expect(find.byIcon(Icons.delete_outline_rounded), findsOneWidget);
  });

  testWidgets('ввод задачи печатается плавно и без лупы', (tester) async {
    final service = ForgeService(
      client: _okClient(),
      store: InMemoryForgeTokenStore(),
    );
    await tester.pumpWidget(
      _wrap(
        ForgeScreen(owner: 'wxstdo-boop', repo: 'agysha', service: service),
      ),
    );
    await tester.pumpAndSettle();

    // Поле задачи — второе: токен, затем задача.
    final task = tester.widget<TextField>(
      find.byKey(const ValueKey('forge_input_field')),
    );
    expect(task.magnifierConfiguration, isA<TextMagnifierConfiguration>());
    expect(task.contextMenuBuilder, isNotNull);
    expect(task.buildCounter, isNotNull);

    await tester.enterText(
      find.byKey(const ValueKey('forge_input_field')),
      'поправь кнопку',
    );
    // Анимация букв не должна «заедать»: после прокачки кадров текст на месте.
    await tester.pump(const Duration(milliseconds: 400));
    expect(task.controller?.text, 'поправь кнопку');
  });

  testWidgets('сбой чтения хранилища не блокирует кнопку сохранения', (
    tester,
  ) async {
    // Жалоба: «вставил токен, а кнопка не активируется». Причина — флаг
    // загрузки снимался только при успешном чтении: одно исключение из
    // Keystore оставляло экран навсегда в состоянии «идёт загрузка».
    final service = ForgeService(
      client: _okClient(),
      store: _BrokenStore(failRead: true),
    );
    await tester.pumpWidget(
      _wrap(
        ForgeScreen(owner: 'wxstdo-boop', repo: 'agysha', service: service),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('forge_token_field')),
      'ghp_typed_token',
    );
    await tester.pump();

    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.byIcon(Icons.verified_user_outlined),
        matching: find.byType(FilledButton),
      ),
    );
    expect(
      button.onPressed,
      isNotNull,
      reason: 'кнопка обязана ожить даже после сбоя хранилища',
    );
  });

  testWidgets('токен сохраняется в хранилище по нажатию кнопки', (
    tester,
  ) async {
    final store = InMemoryForgeTokenStore();
    final service = ForgeService(client: _okClient(), store: store);
    await tester.pumpWidget(
      _wrap(
        ForgeScreen(owner: 'wxstdo-boop', repo: 'agysha', service: service),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('forge_token_field')),
      'ghp_typed_token',
    );
    await tester.pump();

    final finder = find.ancestor(
      of: find.byIcon(Icons.verified_user_outlined),
      matching: find.byType(FilledButton),
    );
    await tester.runAsync(() async {
      tester.widget<FilledButton>(finder).onPressed!.call();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    // Кнопка действительно кладёт токен в хранилище — иначе «вставил, а он
    // не сохранился» повторялось бы после каждого перезапуска.
    expect(await store.read(), 'ghp_typed_token');
  });

  testWidgets('сбой сети не мешает сохранить токен', (tester) async {
    // Сеть отвалилась — проверка не прошла, но введённый токен обязан
    // остаться в хранилище: иначе после перезапуска поле снова пустое.
    final store = InMemoryForgeTokenStore();
    final service = ForgeService(
      client: MockClient((_) async => throw const SocketException('нет сети')),
      store: store,
    );
    await tester.pumpWidget(
      _wrap(
        ForgeScreen(owner: 'wxstdo-boop', repo: 'agysha', service: service),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('forge_token_field')),
      'ghp_typed_token',
    );
    await tester.pump();

    final finder = find.ancestor(
      of: find.byIcon(Icons.verified_user_outlined),
      matching: find.byType(FilledButton),
    );
    await tester.runAsync(() async {
      tester.widget<FilledButton>(finder).onPressed!.call();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    expect(await store.read(), 'ghp_typed_token');
    // И кнопка снова активна — проверку можно повторить.
    expect(tester.widget<FilledButton>(finder).onPressed, isNotNull);
  });

  testWidgets('сбой записи в Keystore не теряет токен — уходит в запасное', (
    tester,
  ) async {
    // Keystore отказал в записи: токен обязан лечь в запасное шифрованное
    // хранилище, а не пропасть с «не удалось сохранить».
    final fallback = InMemoryForgeTokenStore();
    final service = ForgeService(
      client: _okClient(),
      store: ResilientForgeTokenStore(
        secure: _BrokenStore(failRead: false, failWrite: true),
        fallback: fallback,
      ),
    );
    await tester.pumpWidget(
      _wrap(
        ForgeScreen(owner: 'wxstdo-boop', repo: 'agysha', service: service),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('forge_token_field')),
      'ghp_typed_token',
    );
    await tester.pump();

    final finder = find.ancestor(
      of: find.byIcon(Icons.verified_user_outlined),
      matching: find.byType(FilledButton),
    );
    await tester.runAsync(() async {
      tester.widget<FilledButton>(finder).onPressed!.call();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    expect(await fallback.read(), 'ghp_typed_token');
  });

  testWidgets('без сохранённого токена поле пустое', (tester) async {
    final service = ForgeService(
      client: _okClient(),
      store: InMemoryForgeTokenStore(),
    );
    await tester.pumpWidget(
      _wrap(
        ForgeScreen(owner: 'wxstdo-boop', repo: 'agysha', service: service),
      ),
    );
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('forge_token_field')),
    );
    expect(field.controller?.text, isEmpty);
  });

  testWidgets('кнопка «Забыть токен» очищает поле и хранилище', (tester) async {
    final store = InMemoryForgeTokenStore();
    await store.write('ghp_saved_token');
    final service = ForgeService(client: _okClient(), store: store);

    await tester.pumpWidget(
      _wrap(
        ForgeScreen(owner: 'wxstdo-boop', repo: 'agysha', service: service),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.delete_outline_rounded).first);
    await tester.pumpAndSettle();

    expect(await service.loadToken(), isNull);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('forge_token_field')),
    );
    expect(field.controller?.text, isEmpty);
  });

  testWidgets('таблетка моделей показывает пул по силе и запоминает выбор', (
    tester,
  ) async {
    _tallSurface(tester);
    final store = InMemoryForgeTokenStore();
    final service = ForgeService(client: _okClient(), store: store);

    await tester.pumpWidget(
      _wrap(
        ForgeScreen(owner: 'wxstdo-boop', repo: 'agysha', service: service),
      ),
    );
    await tester.pumpAndSettle();

    // Без ключа и без настроек таблетка одна и подписана выбранной
    // моделью: ««Авто · весь пул»» — слово «Модель» из неё убрано.
    const pill = '«Авто · весь пул»';
    expect(find.text(pill), findsOneWidget);
    final pool = FreePoolForgeChat.catalogFor('');
    expect(pool, isNotEmpty);
    // Список моделей живёт в листе по нажатию, а не строкой под заголовком.
    expect(find.text(pool.first.label), findsNothing);

    // Сила убывает: первая модель пула не слабее последней.
    for (var i = 1; i < pool.length; i++) {
      expect(pool[i - 1].power, greaterThanOrEqualTo(pool[i].power));
    }
  });

  testWidgets('долгое нажатие на таблетку открывает лист всех моделей', (
    tester,
  ) async {
    _tallSurface(tester);
    final service = ForgeService(
      client: _okClient(),
      store: InMemoryForgeTokenStore(),
    );

    await tester.pumpWidget(
      _wrap(
        ForgeScreen(owner: 'wxstdo-boop', repo: 'agysha', service: service),
      ),
    );
    await tester.pumpAndSettle();

    await tester.longPress(find.text('«Авто · весь пул»'));
    await tester.pumpAndSettle();

    expect(find.text('Модели для кодинга'), findsOneWidget);
    final pool = FreePoolForgeChat.catalogFor('');
    expect(pool, isNotEmpty);
    // В листе есть и «Авто», и первая модель пула.
    expect(find.text('Авто · весь пул'), findsOneWidget);
    expect(find.text(pool.first.label), findsWidgets);

    await tester.tap(find.text(pool.first.label).last);
    await tester.pumpAndSettle();
    expect(find.text('Модели для кодинга'), findsNothing);
  });

  test('в пуле ровно один Kilo и он подписан «Kilo Free»', () {
    for (final key in <String>['', 'sk-or-test', 'poolside-test']) {
      final pool = FreePoolForgeChat.catalogFor(key);
      final kilo = pool.where((m) => m.vendor == 'Kilo').toList();
      expect(
        kilo.length,
        1,
        reason: 'две подписи Kilo (Auto и Free) путали выбор модели',
      );
      expect(kilo.single.label, 'Kilo Free');
    }
  });

  testWidgets('«Стоп» рядом с очисткой мягко обрывает ход', (tester) async {
    _tallSurface(tester);
    final runner = ForgeRunner();
    final store = InMemoryForgeTokenStore();
    await store.write('ghp_saved_token');
    final service = ForgeService(client: _okClient(), store: store);

    await tester.pumpWidget(
      _wrap(
        ForgeScreen(
          owner: 'wxstdo-boop',
          repo: 'agysha',
          service: service,
          runner: runner,
          chatFactory: (_) => _HangChat(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('forge_input_field')),
      'создай a.txt',
    );
    final send = tester.widget<FilledButton>(
      find.byKey(const ValueKey('forge_send')),
    );
    await tester.runAsync(() async {
      send.onPressed!();
      // Ждём именно запуска хода, а не фиксированные 60 мс: под нагрузкой
      // полного прогона тестов этот срок успевал истечь раньше, чем ход
      // начинался, и тест падал не из-за продукта.
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (!runner.running && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pump();

    expect(runner.running, isTrue);
    expect(find.byIcon(Icons.stop_rounded), findsOneWidget);

    // Жмём сам обработчик кнопки: в тестовом окне AppBar перекрыт
    // системной вставкой, но связка «кнопка → мягкая остановка» та же.
    tester
        .widget<IconButton>(
          find
              .ancestor(
                of: find.byIcon(Icons.stop_rounded),
                matching: find.byType(IconButton),
              )
              .first,
        )
        .onPressed!();
    await tester.pump();

    await tester.runAsync(() async {
      for (var i = 0; i < 200 && runner.running; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pumpAndSettle();

    expect(runner.running, isFalse);
    expect(runner.stopping, isFalse);
    // Ответ «Остановлено…» экран уже забрал из runner'а и показал в чате.
    expect(_chatTextContaining('Остановлено'), findsWidgets);
    // Кнопка остаётся смонтированной (иначе она выдёргивалась из шапки
    // кадром), но полностью погашена и не принимает нажатия.
    final stopOpacity = tester.widget<AnimatedOpacity>(
      find
          .ancestor(
            of: find.byIcon(Icons.stop_rounded),
            matching: find.byType(AnimatedOpacity),
          )
          .first,
    );
    expect(stopOpacity.opacity, 0);
  });
}
