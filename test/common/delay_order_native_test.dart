import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/common/rust_runtime.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';

import '../helpers/reference_selection.dart';
import '../helpers/reference_sort.dart';
import '../plugins/code_forge/support.dart' show initEditorNative;

void main() {
  setUpAll(initEditorNative);

  for (final count in [5, 5000, 10000, 20000]) {
    test('native delay ordering matches the reference for $count nodes', () async {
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
      final unsorted = await buildGroups(
        state.copyWith(sortType: ProxiesSortType.none),
        invokeApi,
      );
      expect(unsorted, hasLength(3));
      expect(unsorted[0].all.map((p) => p.name), ['Nested', ...names]);
      final expected = computeSort(
        groups: unsorted,
        sortType: state.sortType,
        delayMap: state.delayMap,
        selectedMap: state.selectedMap,
        defaultTestUrl: state.defaultTestUrl,
      );
      expect(await toGroupsTask(state), expected);
      final plan = await planSelection(
        invoke: invokeApi,
        groups: unsorted,
        selected: state.selectedMap,
        defaultUrl: state.defaultTestUrl,
        delays: state.delayMap,
      );
      final visible = computeHideTimeout(
        groups: unsorted,
        allGroups: unsorted,
        delayMap: state.delayMap,
        selectedMap: state.selectedMap,
        defaultTestUrl: state.defaultTestUrl,
      );
      expect(plan.choices['Nested']?.leaf, 'node3');
      for (final group in visible) {
        final hidden = plan.hidden[group.name] ?? const <String>{};
        expect(
          unsorted.getGroup(group.name)!.all.where((p) => !hidden.contains(p.name)),
          group.all,
        );
      }
      final samples = <int>[];
      for (var round = 0; round < 5; round++) {
        final watch = Stopwatch()..start();
        final native = await buildGroups(state, invokeApi);
        samples.add(watch.elapsedMicroseconds);
        expect(native, expected);
      }
      final medians = (samples..sort())[2];
      debugPrint('delay-order nodes=$count median-us=$medians');
    });
  }
}
