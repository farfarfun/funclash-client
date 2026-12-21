import 'dart:async';

typedef ProbeRequest = Future<Map<String, dynamic>?> Function(List<String>);

class ProbeBatch {
  final _pending = <Object, Map<String, Completer<int?>>>{};

  Future<int?> enqueue(Object scope, String name, ProbeRequest send) {
    final batch = _pending.putIfAbsent(scope, () => {});
    if (batch.isEmpty) {
      scheduleMicrotask(() async {
        if (identical(_pending[scope], batch)) _pending.remove(scope);
        try {
          final result = await send(batch.keys.toList());
          for (final entry in batch.entries) {
            final value = result?[entry.key];
            entry.value.complete(value is int ? value : null);
          }
        } catch (error, stack) {
          for (final pending in batch.values) {
            pending.completeError(error, stack);
          }
        }
      });
    }
    final pending = batch.putIfAbsent(name, Completer<int?>.new);
    if (batch.length == 6) _pending.remove(scope);
    return pending.future;
  }
}
