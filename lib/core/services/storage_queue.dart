/// Serializes work across storage instances. Release the last Future when the
/// queue drains so the next caller never depends on a completed caller's zone.
class StorageQueue {
  Future<void>? _tail;

  Future<T> run<T>(Future<T> Function() operation) {
    final result = (_tail ?? Future<void>.value()).then((_) => operation());
    late final Future<void> done;
    void release() {
      if (identical(_tail, done)) _tail = null;
    }

    // Keep errors on the originating call. Later operations can still run.
    done = result.then<void>(
      (_) => release(),
      onError: (Object _, StackTrace _) => release(),
    );
    _tail = done;
    return result;
  }
}
