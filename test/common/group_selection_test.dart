import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/common/rust_runtime.dart';
import 'package:funclash_controller/common/selection.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/models/models.dart';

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
