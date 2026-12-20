import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/models/models.dart';

void main() {
  for (final type in [GroupType.URLTest, GroupType.Fallback]) {
    test('$type follows the service when the selected node changes', () {
      final group = Group(name: 'Auto', type: type, now: 'Tokyo');
      expect(group.getCurrentSelectedName('Paris'), 'Tokyo');
      expect(group.copyWith(now: 'London').getCurrentSelectedName('Paris'), 'London');
      expect(group.copyWith(now: '').getCurrentSelectedName('Paris'), 'Paris');
    });
  }

  test('manual selection is ignored after a node disappears', () {
    const group = Group(
      name: 'Manual',
      type: GroupType.Selector,
      now: 'London',
      all: [Proxy(name: 'London', type: 'ss')],
    );
    expect(group.getCurrentSelectedName('Paris'), 'London');
  });
}
