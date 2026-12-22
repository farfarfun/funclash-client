import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/remote/panel_core_client.dart';

void main() {
  test('advancing through 5000 rows requests each page once', () async {
    final cache = LivePageCache();
    var calls = 0;
    for (var pages = 1; pages <= 25; pages++) {
      final rows = await readLivePages(
        cache: cache,
        query: '',
        pages: pages,
        current: () => true,
        fetch: (args) async {
          final offset = args['cursor'] as int? ?? 0;
          expect(offset, calls++ * 200);
          return {
            'snapshot': 'a',
            'rows': List.generate(200, (i) => <String, dynamic>{'id': i + offset}),
            if (offset < 4800) 'next': offset + 200,
          };
        },
      );
      expect(rows, hasLength(pages * 200));
    }
    expect(calls, 25);
  });

  test('discards an expired prefix and restarts once', () async {
    var calls = 0;
    final rows = await readLivePages(
      query: '东京',
      pages: 2,
      current: () => true,
      fetch: (args) async {
        calls++;
        if (calls == 2) return {'stale': true};
        expect(args.containsKey('cursor'), isFalse);
        return {
          'snapshot': 's$calls',
          'rows': [<String, dynamic>{'id': calls}],
          if (calls == 1) 'next': 1,
        };
      },
    );
    expect(rows!.single['id'], 3);
  });

  test('counts search bytes and never sends an unfiltered overflow', () async {
    final query = List.filled(170, '汉').join();
    expect(liveQueryTooLong('${query}ab'), isFalse);
    expect(await readLivePages(
      query: '${query}汉',
      pages: 1,
      current: () => true,
      fetch: (_) => fail('oversize search must stay local'),
    ), isEmpty);
  });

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
