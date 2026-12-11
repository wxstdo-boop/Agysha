import 'dart:async';

/// Lifecycle of a single generated call turn, independent of the call screen.
class AdaLiveReply {
  AdaLiveReply(this.onChunk);

  final bool Function(String) onChunk;
  final _cancelled = Completer<void>();
  bool _hasChunks = false;

  bool get cancelled => _cancelled.isCompleted;
  bool get hasChunks => _hasChunks;
  Future<void> get whenCancelled => _cancelled.future;

  void cancel() {
    if (!cancelled) _cancelled.complete();
  }

  void check() {
    if (cancelled) throw const AdaLiveReplyCancelled();
  }

  /// Only accepted audio counts as committed; a hidden/muted screen may
  /// choose to wait for the full validated reply instead.
  bool emit(String chunk) {
    check();
    if (!onChunk(chunk)) return false;
    _hasChunks = true;
    return true;
  }
}

class AdaLiveReplyCancelled implements Exception {
  const AdaLiveReplyCancelled();
}
