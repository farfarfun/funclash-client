import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute, debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/common/rust_runtime.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';

import '../plugins/code_forge/support.dart' show initEditorNative;

Future<List<Group>> _worker(ComputeGroupsState state) async {
  await initEditorNative();
  return buildGroups(state, native: true);
}

void main() {
  setUpAll(initEditorNative);

  for (final count in [5000, 10000, 20000]) {
    test('native delay ordering matches the fallback for $count nodes', () async {
      final names = [for (var i = 0; i < count; i++) 'node$i'];
      final values = {
        for (var i = 0; i < count; i++) names[i]: (i * 97) % 151 - 2,
      };
      final state = ComputeGroupsState(
        proxiesData: ProxiesData(
          all: const ['Main', 'Nested', 'Empty'],
          proxies: {
            'Main': {
              'name': 'Main',
              'type': 'Selector',
              'all': ['Nested', ...names],
            },
            'Nested': {
              'name': 'Nested',
              'type': 'Selector',
              'all': names.take(10).toList(),
              'now': 'node1',
              'testUrl': 'override',
            },
            'Empty': {'name': 'Empty', 'type': 'Selector', 'all': []},
            for (final name in names) name: {'name': name, 'type': 'Direct'},
          },
        ),
        sortType: ProxiesSortType.delay,
        delayMap: {
          'default': values,
          'override': const {'node1': -1, 'node3': 1},
        },
        selectedMap: const {'Nested': 'node3'},
        defaultTestUrl: 'default',
      );
      final fallback = await buildGroups(state);
      expect(fallback, hasLength(3));
      expect(await buildGroups(state, native: true), fallback);
      expect(await compute(_worker, state), fallback);
      final samples = <String, List<int>>{};
      final watch = Stopwatch();
      void record(String key) {
        samples.putIfAbsent(key, () => []).add(watch.elapsedMicroseconds);
        watch.reset();
      }

      for (var round = 0; round < 5; round++) {
        watch
          ..reset()
          ..start();
        final delays = Int32List.fromList(values.values.toList());
        final flags = Uint8List(count);
        final sizes = Uint32List.fromList([count]);
        record('pack');
        final order = await delayOrder(delays: delays, groups: flags, sizes: sizes);
        record('bridge+sort');
        expect(order, hasLength(count));
        watch.reset();
        final dart = await buildGroups(state);
        record('dart-total');
        final native = await buildGroups(state, native: true);
        record('native-total');
        expect(native, dart);
      }
      final medians = {
        for (final entry in samples.entries)
          entry.key: (entry.value..sort())[2],
      };
      debugPrint('delay-order nodes=$count median-us=$medians');
    });
  }
}
