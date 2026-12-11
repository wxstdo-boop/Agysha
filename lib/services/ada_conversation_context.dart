import 'ada_call_history.dart';
import 'ai_chat_store.dart';
import 'ai_guide_service.dart';

/// Builds transient model context; returned rows must never be saved to
/// either chat store. Voice turns remain encrypted, with the original expiry.
abstract final class AdaConversationContext {
  static const _voiceWindow = 12;
  static const _storageBudget = Duration(milliseconds: 450);

  static Future<List<AiMessage>> compose(
    List<AiMessage> local, {
    required bool spokenReply,
    required int? beforeCallTurn,
  }) async {
    final calls = _safe(AdaCallHistory.recentForConversation);
    final typed = spokenReply ? _safe(_typedHistory) : Future.value(local);
    final wasClearedAt = AiGuideService.chatClearedAtFresh().timeout(
      _storageBudget,
      onTimeout: AiGuideService.chatClearedAt,
    );

    final callRows = await calls;
    final typedRows = await typed;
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
    final recent = voice.length > _voiceWindow
        ? voice.skip(voice.length - _voiceWindow)
        : voice;

    final merged = [
      for (final row in typedRows)
        if (usable(row)) row,
      for (final row in recent)
        AiMessage(
          isUser: row.isUser,
          text: '[Ранее в звонке] ${row.text}',
          ts: row.ts,
        ),
    ];
    // Preserve the saved order for legacy records without a timestamp or
    // equal timestamps, while interleaving calls with the typed conversation.
    final indexed = merged.indexed.toList()
      ..sort((a, b) {
        final time = (a.$2.ts ?? 0).compareTo(b.$2.ts ?? 0);
        return time != 0 ? time : a.$1.compareTo(b.$1);
      });
    return [for (final entry in indexed) entry.$2];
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
