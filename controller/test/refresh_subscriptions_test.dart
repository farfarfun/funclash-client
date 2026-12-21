import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/common/refresh_subscriptions.dart';

void main() {
  test('bound concurrency and retry only failed subscriptions', () async {
    var active = 0;
    var peak = 0;
    final calls = <int>[];
    final progress = <int>[];
    final done = await refreshSubscriptions(
      List.generate(12, (i) => i),
      valid: () => true,
      remaining: progress.add,
      update: (i) async {
        calls.add(i);
        if (++active > peak) peak = active;
        await Future<void>.delayed(Duration.zero);
        active--;
        if (i == 1 && calls.length <= 12) throw StateError('offline');
        return true;
      },
      retry: (failed) async => failed.single.$1 == 1,
    );
    expect(done, isTrue);
    expect(peak, 4);
    expect(calls, [...List.generate(12, (i) => i), 1]);
    expect(progress, [...List.generate(13, (i) => 12 - i), 1, 0]);
  });

  test('a host change abandons queued updates and suppresses retry', () async {
    var connected = true;
    var count = 0;
    final done = await refreshSubscriptions(
      List.generate(9, (i) => i),
      valid: () => connected,
      remaining: (_) {},
      update: (i) async {
        count++;
        connected = false;
        throw StateError('gone');
      },
      retry: (_) async => fail('stale retry'),
    );
    expect(done, isFalse);
    expect(count, 1);
  });
}
