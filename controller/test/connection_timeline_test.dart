import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/common/connection_timeline.dart';

void main() {
  test('only observed stages and trusted labels enter the timing report', () {
    List<(String, String)> rows(Map<String, int> timings, String? failure) =>
        connectionTimeline(timings, failure,
          tls: 'TLS', firstByte: 'First', failed: 'Failure', dial: 'Dial',
        );
    expect(rows({}, 'private'), isEmpty);
    expect(rows({'firstByte': 20, 'tcp': 1401, 'private': 3, 'dns': -1}, 'tls'), [
      ('TCP', '1.401 ms'),
      ('First', '0.020 ms'),
      ('Failure', 'TLS'),
    ]);
  });
}
