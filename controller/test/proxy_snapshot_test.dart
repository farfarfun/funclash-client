import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/common/proxy_snapshot.dart';

void main() {
  test('delay order rebuilds once per batch and nested picks patch only parents', () async {
    final cache = GroupCache<int>();
    var builds = 0;
    final data = Object();
    final delays = Object();
    Future<int> read(Object batch) => cache.resolve(
      data: data,
      sort: 'delay',
      delays: batch,
      url: 'test',
      selected: const {},
      build: () async => ++builds,
    );
    expect(await Future.wait([read(delays), read(delays)]), [1, 1]);
    expect(await read(Object()), 2);

    final nodes = List.generate(20000, (i) => 'node-$i');
    final groups = [
      (name: 'Pick', members: nodes, now: nodes.first),
      (name: 'Parent', members: ['Pick'], now: 'Pick'),
      (name: 'Other', members: nodes, now: nodes.last),
    ];
    final index = SelectionIndex([
      for (final group in groups) (name: group.name, members: group.members),
    ]);
    var patches = 0;
    var members = 0;
    final changed = index.select(
      groups: groups,
      nodes: {
        'Pick': {'now': nodes.last},
        'Parent': {'now': 'Pick'},
        'Other': {'now': nodes.last},
      },
      name: (group) => group.name,
      selected: (group) => group.now,
      members: (group) => group.members,
      memberName: (String member) => member,
      updateMember: (member, now) {
        members++;
        expect(now, nodes.last);
        return member;
      },
      updateGroup: (group, now, updated) {
        patches++;
        return (name: group.name, members: updated ?? group.members, now: now!);
      },
    );
    expect(changed.first.now, nodes.last);
    expect(changed.last.members, same(nodes));
    expect(changed[1].members, isNot(same(groups[1].members)));
    expect([patches, members], [2, 1]);
  });

  test('reuse only matching snapshots and sort inputs', () async {
    final cache = GroupCache<int>();
    var count = 0;
    final data = Object();
    final delays = Object();
    final selected = {'A': 'n1'};
    Future<int> read({Object? source, Object? delay, String url = 'a', int sort = 0}) =>
        cache.resolve(
          data: source ?? data,
          sort: sort,
          delays: delay ?? delays,
          url: url,
          selected: selected,
          build: () async => ++count,
        );
    expect(await Future.wait([read(), read()]), [1, 1]);
    expect(await read(source: Object()), 2);
    expect(await read(), 1);
    selected['A'] = 'n2';
    expect(await read(), 3);
    expect(await read(delay: Object()), 4);
    expect(await read(), 5);
    expect(await read(url: 'b'), 6);
    expect(await read(url: 'b', sort: 1), 7);
  });

  test('patches stay on the original topology until the session is reset', () async {
    final snapshot = ProxySnapshot();
    final cache = GroupCache<int>();
    var builds = 0;
    Future<int> read(String selection) async {
      final raw = await snapshot.fetch((args) async => {
        'revision': 'v1',
        if (!args.containsKey('revision')) ...{
          'all': ['A'],
          'proxies': <String, dynamic>{
            'A': <String, dynamic>{'now': selection},
          },
        } else
          'selections': {'A': selection},
      });
      final data = snapshot.decode(raw!, (_) => Object());
      expect(raw['proxies']['A']['now'], selection);
      return cache.resolve(
        data: data,
        sort: 0,
        delays: null,
        selected: const {},
        url: '',
        build: () async => ++builds,
        patch: (previous) => previous + 10,
      );
    }
    expect(await read('A'), 1);
    expect(await read('B'), 11);
    expect(await read('A'), 21);
    snapshot.clear();
    expect(await read('A'), 2);
  });

  test('unchanged responses require the matching topology and selection', () async {
    final snapshot = ProxySnapshot();
    final full = await snapshot.fetch((_) async => {
      'revision': 'a', 'selectionRevision': 'x', 'all': [], 'proxies': <String, dynamic>{},
    });
    final next = await snapshot.fetch((request) async {
      expect(request['selectionRevision'], 'x');
      return {...request, 'unchanged': true};
    });
    expect(next, same(full));
    await expectLater(snapshot.fetch((request) async =>
        {...request, 'unchanged': true, 'selectionRevision': 'y'}), throwsFormatException);
  });

  test('Smart quality may change while the selected node stays the same', () async {
    final snapshot = ProxySnapshot();
    final before = await snapshot.fetch((_) async => {
      'revision': 'a', 'selectionRevision': '1', 'all': ['group'],
      'proxies': <String, dynamic>{
        'group': <String, dynamic>{'now': 'one', 'smart': {'score': 50}},
      },
    });
    final after = await snapshot.fetch((_) async => {
      'revision': 'a', 'selectionRevision': '2', 'selections': {'group': 'one'},
      'smart': {'group': {'score': 60}},
    });
    expect(before!['proxies']['group']['smart']['score'], 50);
    expect(after!['proxies']['group']['smart']['score'], 60);
  });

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
