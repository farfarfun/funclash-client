import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/common/probe_batch.dart';

void main() {
  test('deduplicate, cap at six, and isolate destinations', () async {
    final queue = ProbeBatch();
    final calls = <List<String>>[];
    Future<Map<String, int>> send(List<String> nodes) async {
      calls.add(nodes);
      return {for (final name in nodes) name: int.parse(name)};
    }

    final results = await Future.wait([
      queue.enqueue('a', '0', send),
      for (var i = 0; i < 7; i++) queue.enqueue('a', '$i', send),
      queue.enqueue('b', '0', send),
    ]);
    expect(results, [0, 0, 1, 2, 3, 4, 5, 6, 0]);
    expect(calls.map((nodes) => nodes.length), [6, 1, 1]);
    await expectLater(
      queue.enqueue('a', '0', (_) async => throw StateError('lost')),
      throwsStateError,
    );
    expect(await queue.enqueue('a', '1', send), 1);
  });
}
