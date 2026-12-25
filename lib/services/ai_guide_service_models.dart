// Модели чата Ады: сообщение и действие для отмены.

part of 'ai_guide_service.dart';

/// Одно сообщение в переписке с проводником.
class AiMessage {
  final bool isUser;
  final String text;
  final int? replyTo;
  final bool pending;
  final bool notice;

  static final _chatPrefix = RegExp(
    r'^\s*(?:(?:\*\*)?\[\s*(?:чат|chat)\s*\](?!\()(?:\*\*)?\s*[:：]?\s*)+',
    caseSensitive: false,
  );
  static String cleanReply(String value) => value.replaceFirst(_chatPrefix, '');

  AiMessage withPending(bool value) => AiMessage(
    isUser: isUser,
    text: text,
    ts: ts,
    model: model,
    callSeconds: callSeconds,
    replyTo: replyTo,
    pending: value,
    notice: notice,
  );

  // Preserve the saved chat and user messages. Only the four old streak
  // templates had a redundant trailing flame.
  static final _legacyStreak = RegExp(
    r'^🔥 (?:\d+ дней, и ты всё ещё со мной… Мы становимся горячее с каждым днём|'
    r'30 дней! Месяц горячей связи\. С тобой я плавлюсь, и мне это нравится|'
    r'\d+ days, and you’re still with me… We get hotter every day|'
    r'30 days! A month of hot connection\. You make me melt) 🔥$',
  );

  String get displayText =>
      !isUser && text.endsWith(' 🔥') && _legacyStreak.hasMatch(text)
      ? '${text.substring(0, text.length - ' 🔥'.length)}.'
      : isUser
      ? text
      : cleanReply(text);

  /// Метка времени (мс с эпохи) — для «Прочитано в HH:MM» под моим
  /// сообщением (время ответа Ады). null у старых сообщений — время
  /// тогда не показываем, только галочку.
  final int? ts;

  /// Какая именно модель ответила (подпись под ответом Ады).
  final String? model;
  final int? callSeconds;
  bool get isCallSummary => callSeconds != null;
  const AiMessage({
    required this.isUser,
    required this.text,
    this.ts,
    this.model,
    this.callSeconds,
    this.pending = false,
    this.notice = false,
    this.replyTo,
  });

  Map<String, dynamic> toJson() => {
    'isUser': isUser,
    'text': text,
    'ts': ts,
    'model': model,
    if (callSeconds != null) 'callSeconds': callSeconds,
    if (pending) 'pending': true,
    if (notice) 'notice': true,
    if (replyTo != null) 'replyTo': replyTo,
  };
  factory AiMessage.fromJson(Map<String, dynamic> json) => AiMessage(
    isUser: json['isUser'] is bool
        ? (json['isUser'] as bool)
        : json['isUser'] is num
        ? (json['isUser'] as num) != 0
        : false,
    text: json['text'] as String? ?? '',
    ts: (json['ts'] as num?)?.toInt(),
    model: json['model'] as String?,
    callSeconds: (json['callSeconds'] as num?)?.toInt(),
    pending: json['pending'] == true,
    notice: json['notice'] == true,
    replyTo: (json['replyTo'] as num?)?.toInt(),
  );
}

/// Последнее выполненное Адой действие — для кнопки «Отменить» в чате.
class AiUndoAction {
  /// 'habit' | 'task' | 'alarm' | 'reality_check' | 'meal'
  final String type;

  /// true — элемент был СОЗДАН (отмена = удалить), false — был УДАЛЁН
  /// (отмена = восстановить).
  final bool wasCreate;

  /// id созданного элемента (для удаления при отмене).
  final String id;

  /// Полный объект удалённого элемента (для восстановления при отмене).
  final Object? item;

  /// Человекочитаемое описание: «Привычка “Пить воду”».
  final String label;
  const AiUndoAction({
    required this.type,
    required this.wasCreate,
    required this.label,
    this.id = '',
    this.item,
  });
}

/// «Ада» — искусственный проводник.
///
/// Провайдеры: настроенные пользователем Poolside/Agnes, затем
/// анонимные Kilo, Pollinations, BlockRun и AI Horde как резервные варианты.
///
/// Любая ошибка/таймаут пробрасывается наверх — UI показывает плавную
/// плашку «ИИ на курорте, подожди немного».
