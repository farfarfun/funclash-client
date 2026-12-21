import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/common/proxy_snapshot.dart';

void main() {
  test('merge selections without mutating earlier snapshots and forget on unbind', () async {
    final snapshot = ProxySnapshot();
    final first = await snapshot.fetch((request) async {
      expect(request, {'compact': true});
      return {
        'revision': 'a',
        'all': ['group'],
        'proxies': <String, dynamic>{
          'group': <String, dynamic>{'now': 'one'},
        },
      };
    });
    final second = await snapshot.fetch((request) async {
      expect(request['revision'], 'a');
      return {'revision': 'a', 'selections': {'group': 'two'}};
    });
    expect(first!['proxies']['group']['now'], 'one');
    expect(second!['proxies']['group']['now'], 'two');
    final unchanged = await snapshot.fetch((_) async =>
        {'revision': 'a', 'selections': {'group': 'two'}});
    expect(unchanged, same(second));
    snapshot.clear();
    await expectLater(
      snapshot.fetch((_) async => {'revision': 'a', 'selections': {}}),
      throwsFormatException,
    );
    final old = await snapshot.fetch((request) async {
      expect(request, {'compact': true});
      return {'all': [], 'proxies': {}};
    });
    expect(old!['proxies'], isEmpty);
  });
}
