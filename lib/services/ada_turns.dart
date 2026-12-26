import 'dart:async';
import 'dart:convert';
import 'dart:math' show max;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'ai_chat_store.dart';
import 'ai_guide_service.dart';
import 'json_file.dart';
import 'screen_reader_service.dart';
import '../widgets/ada_avatars.dart';

/// A typed request belongs to the conversation. Windows only render progress.
/// Pending questions survive process loss in the existing encrypted history.
class AdaTurns {
  static const _channel = MethodChannel('com.wetcorp.agysha/typed_reply');
  static final active = ValueNotifier<int?>(null);
  static int _epoch = 0;
  static bool get busy => active.value != null;

  static Future<void> _native(String method) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel
          .invokeMethod<void>(method)
          .timeout(const Duration(seconds: 2));
    } on MissingPluginException {
      // The floating engine and widget tests do not own an Android activity.
    } catch (e) {
      debugPrint('Ada background service: $e');
    }
  }

  static final _reward = RegExp(r'^(?:🎁|🎖|🏆|🔥 \d+)');

  static int replyIndex(List<AiMessage> rows, int question) {
    final q = rows[question];
    if (!q.isUser) return -1;
    if (q.ts != null) {
      final linked = rows.indexWhere(
        (r) => !r.isUser && !r.isCallSummary && r.replyTo == q.ts,
        question + 1,
      );
      if (linked >= 0) return linked;
    }
    for (var i = question + 1; i < rows.length; i++) {
      final row = rows[i];
      if (row.isUser || row.isCallSummary || row.replyTo != null) break;
      if (row.notice || _reward.hasMatch(row.text)) {
        continue;
      }
      return i;
    }
    return -1;
  }

  static int questionIndex(List<AiMessage> rows, int answer) {
    if (rows[answer].isUser ||
        rows[answer].isCallSummary ||
        rows[answer].notice) {
      return -1;
    }
    final id = rows[answer].replyTo;
    final q = rows.lastIndexWhere(
      (r) => r.isUser && (id == null || r.ts == id),
      answer,
    );
    return q >= 0 && replyIndex(rows, q) == answer ? q : -1;
  }

  // Serialize revision updates so two rapid deletions cannot publish the
  // older revision last. Local row animations do not wait for this file.
  static Future<void> _syncTail = Future<void>.value();

  @visibleForTesting
  static Future<void> get pendingSync => _syncTail;

  static Future<void> _notify() =>
      _syncTail = _syncTail.then((_) => _publishRevision());

  static Future<void> _publishRevision() async {
    final rev = DateTime.now().millisecondsSinceEpoch;
    AiChatStore.tick.value = rev;
    await writeAdaSyncState(
      historyRev: rev,
      model: AiGuideService.lastUsedModel,
    );
    AiGuideService.adaReportTick.value++;
  }

  static const pinsKey = 'ai_pinned_messages';

  static Future<void> _updatePin(AiMessage previous, AiMessage next) async {
    try {
      await JsonFile.mutate(pinsKey, (raw) {
        final rows = AiChatStore.parse(raw);
        final i = rows.indexWhere(
          (m) => AiChatStore.identity(m) == AiChatStore.identity(previous),
        );
        if (i < 0) return null;
        rows[i] = next;
        return jsonEncode(rows);
      });
    } catch (e) {
      debugPrint('Ada pin update: $e');
    }
  }

  /// Remove a conversation turn by its link, preserving notices and reports
  /// that arrived between the two messages. Legacy unpaired rows use order.
  static Future<
    ({List<AiMessage> messages, List<AiMessage> removed, String snapshot})
  >
  deleteLastTwo({int? pendingQuestion}) async {
    late List<AiMessage> rows;
    late List<AiMessage> removed;
    late String snapshot;
    await JsonFile.mutate(AiChatStore.key, (raw) {
      rows = AiChatStore.parse(raw);
      final int last;
      if (pendingQuestion != null) {
        final q = rows.lastIndexWhere(
          (row) => row.isUser && row.ts == pendingQuestion,
        );
        // Cancellation can win the race with the first history write.
        if (q < 0) {
          removed = [];
          snapshot = jsonEncode(rows);
          return null;
        }
        final reply = replyIndex(rows, q);
        last = reply < 0 ? q : reply;
      } else {
        last = rows.lastIndexWhere(
          (row) =>
              !row.notice &&
              !row.isCallSummary &&
              (row.isUser ||
                  row.replyTo != null ||
                  !_reward.hasMatch(row.text)),
        );
      }
      final question = last < 0 ? -1 : questionIndex(rows, last);
      if (question >= 0) {
        final answer = rows.removeAt(last);
        removed = [rows.removeAt(question), answer];
      } else if (last >= 0 && rows[last].isUser) {
        // An answer may still be generating. Keep the preceding turn intact.
        removed = [rows.removeAt(last)];
      } else {
        final start = max(0, rows.length - 2);
        removed = rows.sublist(start);
        rows.removeRange(start, rows.length);
      }
      snapshot = jsonEncode(rows);
      return removed.isEmpty ? null : snapshot;
    });
    // Saved pins live separately, as they do for a full clear.
    // The local animation can start once history is durable. Publishing the
    // revision to the floating engine uses a separate file and lock.
    if (removed.isNotEmpty) unawaited(_notify());
    return (messages: rows, removed: removed, snapshot: snapshot);
  }

  static void invalidate() {
    _epoch++;
    active.value = null;
    unawaited(_native('end'));
  }

  static Future<void> resume() async {
    if (busy) return;
    final rows = (await AiChatStore.load()).messages;
    final i = rows.lastIndexWhere((r) => r.pending && r.isUser && r.ts != null);
    if (i < 0 || busy || replyIndex(rows, i) >= 0) return;
    final q = rows[i];
    final cutoff = await AiGuideService.chatClearedAtFresh();
    if (busy || !AiGuideService.visibleInChat(q, cutoff)) return;
    if (DateTime.now().millisecondsSinceEpoch - q.ts! >
        const Duration(minutes: 15).inMilliseconds) {
      await _finish(q, null, null);
      return;
    }
    await send(
      question: q,
      history: rows.take(i).toList(),
      language: 'system',
      replay: true,
    );
  }

  static Future<void> _finish(
    AiMessage q,
    AiMessage? answer,
    AiMessage? replace,
  ) async {
    await JsonFile.mutate(AiChatStore.key, (raw) {
      final rows = AiChatStore.parse(raw);
      final i = rows.indexWhere(
        (r) => AiChatStore.identity(r) == AiChatStore.identity(q),
      );
      if (i < 0) return null;
      rows[i] = rows[i].withPending(false);
      if (answer != null) {
        if (replace != null) {
          final j = rows.indexWhere(
            (r) => AiChatStore.identity(r) == AiChatStore.identity(replace),
          );
          if (j < 0) return null;
          rows[j] = answer;
        } else if (!rows.any((m) => m.replyTo == q.ts && !m.isUser)) {
          var at = i + 1;
          while (at < rows.length && rows[at].notice) {
            at++;
          }
          rows.insert(at, answer);
        }
      }
      return jsonEncode(
        rows.length > 1000 ? rows.sublist(rows.length - 1000) : rows,
      );
    });
  }

  static Future<AiMessage?> send({
    required AiMessage question,
    required List<AiMessage> history,
    required String language,
    bool web = false,
    bool screenAware = false,
    AiMessage? replace,
    bool replay = false,
    Future<String> Function()? generate,
    ValueChanged<AiMessage>? onNotice,
  }) async {
    if (busy || question.ts == null) return null;
    final epoch = ++_epoch;
    active.value = question.ts;
    final lease = _native('begin');
    var recorded = false;
    var accepting = true;
    try {
      if (replace == null) {
        final cutoff = await AiGuideService.chatClearedAtFresh();
        if (epoch != _epoch ||
            !AiGuideService.visibleInChat(question, cutoff)) {
          return null;
        }
        try {
          await JsonFile.mutate(AiChatStore.key, (raw) {
            if (!accepting || epoch != _epoch) return null;
            final rows = AiChatStore.parse(raw);
            final i = rows.indexWhere(
              (m) => AiChatStore.identity(m) == AiChatStore.identity(question),
            );
            if (i < 0) {
              if (replay) return null;
              rows.add(question.withPending(true));
            } else {
              rows[i] = question.withPending(true);
            }
            recorded = true;
            return jsonEncode(
              rows.length > 1000 ? rows.sublist(rows.length - 1000) : rows,
            );
          }).timeout(
            const Duration(seconds: 4),
            onTimeout: () {
              accepting = false;
              if (!recorded) throw TimeoutException('History lock');
            },
          );
          if (!recorded) return null;
        } catch (e) {
          recorded = false;
          if (replay) rethrow;
          debugPrint('Ada history unavailable: $e');
        }
      }
      await lease;
      if (epoch != _epoch) return null;
      if (!replay && replace == null) {
        final line = await AiGuideService.bumpAdaStreak().timeout(
          const Duration(seconds: 2),
          onTimeout: () => null,
        );
        if (epoch != _epoch) return null;
        if (line != null) {
          final notice = AiMessage(
            isUser: false,
            text: line,
            notice: true,
            ts: question.ts! + 1,
          );
          if (recorded) {
            await JsonFile.mutate(AiChatStore.key, (raw) {
              final rows = AiChatStore.parse(raw);
              final i = rows.indexWhere(
                (r) =>
                    AiChatStore.identity(r) == AiChatStore.identity(question),
              );
              if (i < 0 || epoch != _epoch) return null;
              rows.insert(i + 1, notice);
              return jsonEncode(rows);
            });
          }
          onNotice?.call(notice);
        }
      }
      final screen = screenAware && !replay && replace == null
          ? await ScreenReaderService.snapshot().timeout(
              const Duration(seconds: 2),
              onTimeout: () => '',
            )
          : null;
      final raw =
          await (generate?.call() ??
                  AiGuideService.send(
                    userText: question.text,
                    history: history,
                    shareConversation: true,
                    beforeTypedTurn: question.ts,
                    languageCode: language,
                    useWebSearch: web,
                    screenContext: screen,
                    screenAware: screen != null,
                    replay: replay || replace != null,
                  ))
              .timeout(const Duration(seconds: 145));
      if (epoch != _epoch) return null;
      final text = AiMessage.cleanReply(raw).trim();
      if (text.isEmpty) throw StateError('Empty answer');
      final answer = AiMessage(
        isUser: false,
        text: text,
        replyTo: question.ts,
        ts:
            replace?.ts ??
            max(DateTime.now().millisecondsSinceEpoch, question.ts! + 2),
        model: AiGuideService.lastUsedModel,
      );
      if (recorded || replace != null) {
        await _finish(question, answer, replace);
        if (epoch != _epoch) return null;
        if (replace != null) await _updatePin(replace, answer);
        await _notify();
      }
      return answer;
    } catch (_) {
      if (epoch == _epoch && recorded) await _finish(question, null, null);
      rethrow;
    } finally {
      if (epoch == _epoch) {
        active.value = null;
        await _native('end');
      }
    }
  }
}
