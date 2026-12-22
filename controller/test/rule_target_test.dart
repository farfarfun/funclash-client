import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/common/rule_target.dart';

void main() {
  test('explicit target wins, otherwise use the last nonempty MATCH policy', () {
    const rules = ['MATCH,first', ' match , Work ,extra', 'MATCH, '];
    expect(resolveMatchTarget(' HK ', rules), 'HK');
    expect(resolveMatchTarget(' ', rules), 'Work');
    expect(resolveMatchTarget(null, ['DOMAIN,MATCH,DIRECT', 'MATCH,']), isNull);
  });

  test('merge keeps payloads intact and only changes marked targets', () {
    const nested = 'SUB-RULE,(AND,((NETWORK,TCP),(DST-PORT,443))),MATCH';
    const pattern = 'DOMAIN-REGEX,^a{1,3}\$,';
    List<String> merge(List<String> custom, List<String> original) =>
        mergeProfileRules<String>(
          custom: custom,
          original: original,
          added: const [pattern, nested],
          override: null,
          placeholder: (line) => line == pattern,
          render: (line, target) =>
              line == pattern ? '$line${target ?? 'MATCH'}' : line,
        );
    expect(merge([], ['MATCH,Work']), ['${pattern}Work', nested, 'MATCH,Work']);
    expect(merge([], []), ['${pattern}MATCH', nested]);
    expect(merge(['MATCH,DIRECT'], []), ['MATCH,DIRECT']);
  });
}
