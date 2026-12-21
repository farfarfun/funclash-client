import 'task_pool.dart';

Future<bool> refreshSubscriptions<T>(
  Iterable<T> items, {
  required bool Function() valid,
  required Future<bool> Function(T) update,
  required void Function(int) remaining,
  required Future<bool> Function(List<(T, Object)>) retry,
}) async {
  final pool = TaskPool(4);
  var queue = items.toList();
  var changed = false;
  while (valid() && queue.isNotEmpty) {
    var left = queue.length;
    remaining(left);
    final failures = await Future.wait([
      for (final item in queue)
        pool.run<(T, Object)?>(() async {
          if (!valid()) return null;
          try {
            if (await update(item)) changed = true;
            return null;
          } catch (error) {
            return (item, error);
          } finally {
            if (valid()) remaining(--left);
          }
        }),
    ]);
    if (!valid()) return false;
    final failed = failures.nonNulls.toList();
    if (failed.isEmpty) return changed;
    if (!await retry(failed)) return false;
    queue = [for (final (item, _) in failed) item];
  }
  return false;
}
