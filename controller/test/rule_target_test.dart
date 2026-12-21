import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/common/rule_target.dart';

void main() {
  test('explicit target wins, otherwise use the last nonempty MATCH policy', () {
    const rules = ['MATCH,first', ' match , Work ,extra', 'MATCH, '];
    expect(resolveMatchTarget(' HK ', rules), 'HK');
    expect(resolveMatchTarget(' ', rules), 'Work');
    expect(resolveMatchTarget(null, ['DOMAIN,MATCH,DIRECT', 'MATCH,']), isNull);
  });
}
