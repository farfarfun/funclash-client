import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/remote/panel_core_client.dart';

void main() {
  test('follows a filtered cursor, stops at the end and preserves IDs', () async {
    var calls = 0;
    final rows = await readLivePages(
      query: '香港 443',
      pages: 5,
      current: () => true,
      fetch: (args) async {
        expect(args['query'], '香港 443');
        calls++;
        if (calls == 1) {
          expect(args.containsKey('cursor'), isFalse);
          return {
            'rows': List.generate(200, (i) => <String, dynamic>{'id': '$i'}),
            'snapshot': 'a',
            'next': 305,
          };
        }
        expect(args['snapshot'], 'a');
        expect(args['cursor'], 305);
        return {
          'snapshot': 'a',
          'rows': [<String, dynamic>{'id': '305'}],
        };
      },
    );
    expect(calls, 2);
    expect(rows, hasLength(201));
    expect(rows!.last['id'], '305');
  });

  test('drops a response after the session or search changed', () async {
    expect(await readLivePages(
      query: '',
      pages: 2,
      current: () => false,
      fetch: (_) async => {'rows': [], 'next': 200},
    ), isNull);
  });

  test('rejects a changed snapshot instead of mixing results', () async {
    await expectLater(readLivePages(
      query: '',
      pages: 2,
      current: () => true,
      fetch: (args) async => {
        'snapshot': args.containsKey('cursor') ? 'b' : 'a',
        'rows': [<String, dynamic>{'id': '1'}],
        'next': 1,
      },
    ), throwsFormatException);
  });
}
