import 'ada_call_history.dart';
import 'ai_chat_store.dart';
import 'ai_guide_service.dart';

/// Source-labelled excerpt for one outgoing request; never persists a copy.
final class AdaConversationExcerpt extends AiMessage {
  AdaConversationExcerpt(
    AiMessage row, {
    required bool fromCall,
    required bool retrieved,
  }) : super(
         isUser: row.isUser,
         ts: row.ts,
         text:
             '[${retrieved ? 'Ранее; ' : ''}'
             '${fromCall ? (row.isUser ? 'звонок: распознанная речь' : 'звонок: ответ Ады') : 'чат'}] ${row.text}',
       );
}

/// Builds transient model context; returned rows must never be saved to
/// either chat store. Voice turns remain encrypted, with the original expiry.
abstract final class AdaConversationContext {
  static const _voiceWindow = 12;
  static const _retrievedWindow = 4;
  static const _pinnedRecent = 3;

  static const memoryGuidance =
      'Память: различай автора и источник (чат или звонок). Не выдавай '
      'свои слова за слова пользователя. Точно цитируй только видимый текст; '
      'распознавание речи может ошибаться. Нет ясной опоры — скажи, '
      'что не можешь подтвердить, или уточни, не додумывай.';

  static const compactMemoryGuidance =
      'Не путай, кто что сказал. Голос — расшифровка; нет точных слов — не выдумывай.';

  static const recallUnavailable =
      'Не могу подтвердить, что именно было сказано. Не буду угадывать.';

  static final _recallQuestion = RegExp(
    r'^(?:(?:ада|слушай)[, :]+)?(?:а )?'
    r'(?:(?:вспомни|напомни|помнишь|ты помнишь)[, :]+)?'
    r'(?:что (?:я|ты) (?:сказал[аи]?|говорил[аи]?|написал[аи]?)|'
    r'(?:что|о ч[её]м) мы (?:говорили|обсуждали|переписывались))'
    r'(?![а-яё])',
    caseSensitive: false,
  );

  static final _otherRequest = RegExp(
    r'(?:[!?…]\s+(?=[а-яё])|,?\s+(?:и|а затем)\s+'
    r'(?:поставь|проверь|запиши|создай|найди|отправь|объясни)(?![а-яё]))',
    caseSensitive: false,
  );

  static bool isExplicitRecall(String text) {
    final query = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    return _recallQuestion.hasMatch(query) && !_otherRequest.hasMatch(query);
  }

  static final _word = RegExp(r'[а-яёa-z0-9]+', caseSensitive: false);
  static const _stop = <String>{
    'помнишь',
    'помнила',
    'какой',
    'какая',
    'какие',
    'сказал',
    'сказала',
    'говорил',
    'говорила',
    'раньше',
    'тогда',
    'вчера',
    'сегодня',
    'прошлый',
    'имеешь',
    'сейчас',
    'чатом',
    'переписке',
    'переписка',
    'звонке',
    'звонка',
    'звонок',
    'звонил',
    'обсуждали',
    'обсуждала',
    'скажи',
    'расскажи',
    'помоги',
    'назови',
    'слова',
    'вспомни',
    'точно',
    'слово',
    'случилось',
    'который',
    'которое',
    'которая',
    'почему',
    'подскажи',
    'remember',
    'earlier',
    'before',
    'said',
    'which',
    'quote',
    'exact',
  };
  static const _storageBudget = Duration(milliseconds: 450);

  static Future<List<AiMessage>> compose(
    List<AiMessage> local, {
    required bool spokenReply,
    required int? beforeCallTurn,
    int? beforeTypedTurn,
    required String userText,
  }) async {
    final calls = _safe(AdaCallHistory.recentForConversation);
    final typedLoad = spokenReply || beforeTypedTurn != null
        ? _safe(_typedHistory)
        : Future.value(const <AiMessage>[]);
    final wasClearedAt = AiGuideService.chatClearedAtFresh().timeout(
      _storageBudget,
      onTimeout: AiGuideService.chatClearedAt,
    );

    final callRows = await calls;
    final typedRows = await typedLoad;
    final clearedAt = await wasClearedAt;
    final now = DateTime.now();
    final seenVoice = <String>{};
    bool usable(AiMessage row) =>
        !row.isCallSummary &&
        row.text.trim().isNotEmpty &&
        AiGuideService.visibleInChat(row, clearedAt);

    final voice = [
      for (final row in [...callRows, if (spokenReply) ...local])
        if (usable(row) &&
            AdaCallHistory.visible(row, now) &&
            (beforeCallTurn == null || row.ts! < beforeCallTurn) &&
            seenVoice.add(AiChatStore.identity(row)))
          row,
    ]..sort((a, b) => a.ts!.compareTo(b.ts!));
    final seenTyped = <String>{};
    final cutoff = spokenReply ? beforeCallTurn : beforeTypedTurn;
    final typed = [
      for (final row in [...typedRows, if (!spokenReply) ...local])
        if (usable(row) &&
            (cutoff == null || row.ts == null || row.ts! < cutoff) &&
            seenTyped.add(AiChatStore.identity(row)))
          (row: row, fromCall: false),
    ];

    final all =
        [
          ...typed,
          for (final row in voice) (row: row, fromCall: true),
        ].indexed.toList()..sort((a, b) {
          final time = (a.$2.row.ts ?? 0).compareTo(b.$2.row.ts ?? 0);
          return time != 0 ? time : a.$1.compareTo(b.$1);
        });

    // Keep a useful ordinary chronology. Budget recent voice separately, then
    // reserve a few older exact excerpts relevant to this question.
    final recentVoice = voice.reversed.take(_voiceWindow).toSet();
    final baseline = [
      for (final entry in all)
        if (!entry.$2.fromCall || recentVoice.contains(entry.$2.row)) entry,
    ];
    final keepLast = baseline.reversed
        .take(_pinnedRecent)
        .map((e) => e.$1)
        .toSet();
    final query = _keywords(userText);
    final hits =
        [
          if (query.isNotEmpty)
            for (final (index, item) in all)
              if (!keepLast.contains(index))
                (
                  index: index,
                  score: _relevance(query, item.row),
                  ts: item.row.ts ?? 0,
                ),
        ]..sort((a, b) {
          final score = b.score.compareTo(a.score);
          final time = b.ts.compareTo(a.ts);
          return score != 0
              ? score
              : (time != 0 ? time : b.index.compareTo(a.index));
        });
    final selected = hits
        .where((hit) => hit.score > 0)
        .take(_retrievedWindow)
        .map((hit) => hit.index)
        .toSet();
    AdaConversationExcerpt quote(
      (AiMessage, bool) entry, {
      bool retrieved = false,
    }) => AdaConversationExcerpt(
      entry.$1,
      fromCall: entry.$2,
      retrieved: retrieved,
    );

    return [
      for (final (index, item) in baseline)
        if (!keepLast.contains(index) && !selected.contains(index))
          quote((item.row, item.fromCall)),
      // Put matched older excerpts close to the latest turns and mark them:
      // short-context providers retain them without mistaking them for new turns.
      for (final (index, item) in all)
        if (selected.contains(index))
          quote((item.row, item.fromCall), retrieved: true),
      for (final (index, item) in baseline)
        if (keepLast.contains(index)) quote((item.row, item.fromCall)),
    ];
  }

  static Set<String> _keywords(String text) => {
    for (final match in _word.allMatches(
      text.toLowerCase().replaceAll('ё', 'е'),
    ))
      if ((match[0]!.length >= 5 ||
              (match[0]!.length >= 2 && int.tryParse(match[0]!) != null)) &&
          !_stop.contains(match[0]!))
        match[0]!,
  };

  static int _relevance(Set<String> query, AiMessage row) {
    final words = _keywords(row.text);
    var score = 0;
    for (final term in query) {
      if (words.contains(term)) {
        score += 4;
      } else if (term.length >= 6 &&
          words.any(
            (word) => word.length >= 6 && word.startsWith(term.substring(0, 5)),
          )) {
        score++;
      }
    }
    return score == 0 ? 0 : score + (row.isUser ? 1 : 0);
  }

  static Future<List<AiMessage>> _typedHistory() async =>
      (await AiChatStore.load()).messages;

  static Future<List<AiMessage>> _safe(
    Future<List<AiMessage>> Function() load,
  ) async {
    try {
      return await load().timeout(_storageBudget, onTimeout: () => const []);
    } catch (_) {
      // An unreadable or temporarily locked store must not block a live turn.
      return const [];
    }
  }
}
