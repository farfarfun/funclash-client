import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/common/rust_runtime.dart';
import 'package:funclash_controller/common/selection.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/models/models.dart';

Future<String> _checkMembers(String request) {
  final data = jsonDecode(request) as Map<String, dynamic>;
  final groups = data['groups'] as Map<String, dynamic>;
  final outer = groups['Outer']['all'] as List;
  final inner = groups['Inner']['all'] as List;
  if (outer.length != (data.containsKey('delays') ? 1 : 0) || inner.length != 2) {
    throw StateError('Unexpected selection members');
  }
  return invokeApi(request);
}

Future<String> _selected(Group group) async {
  final result = await planSelection(
    invoke: invokeApi,
    groups: [group],
    selected: {group.name: 'Paris'},
    defaultUrl: 'default',
  );
  return result.choices[group.name]!.child;
}

void main() {
  test('compact selection keeps nested choices and timeout filtering', () async {
    const groups = [
      Group(
        name: 'Outer',
        type: GroupType.Selector,
        now: 'Inner',
        all: [Proxy(name: 'Inner', type: 'Selector')],
      ),
      Group(
        name: 'Inner',
        type: GroupType.Selector,
        now: 'Tokyo',
        all: [Proxy(name: 'Tokyo', type: 'ss'), Proxy(name: 'Paris', type: 'ss')],
      ),
    ];
    for (final hide in [false, true]) {
      final plan = await planSelection(
        invoke: _checkMembers,
        groups: groups,
        selected: const {'Inner': 'Paris'},
        defaultUrl: 'default',
        delays: hide ? const {'default': {'Tokyo': -1}} : null,
      );
      expect(plan.choices['Outer']?.child, 'Inner');
      expect(plan.choices['Outer']?.leaf, 'Paris');
      expect(plan.hidden['Inner'], hide ? const {'Tokyo'} : null);
    }
  });

  for (final type in [GroupType.URLTest, GroupType.Fallback]) {
    test('$type follows the service when the selected node changes', () async {
      final group = Group(name: 'Auto', type: type, now: 'Tokyo');
      expect(await _selected(group), 'Tokyo');
      expect(await _selected(group.copyWith(now: 'London')), 'London');
      expect(await _selected(group.copyWith(now: '')), 'Paris');
    });
  }

  test('manual selection is ignored after a node disappears', () async {
    const group = Group(
      name: 'Manual',
      type: GroupType.Selector,
      now: 'London',
      all: [Proxy(name: 'London', type: 'ss')],
    );
    expect(await _selected(group), 'London');
  });
}
