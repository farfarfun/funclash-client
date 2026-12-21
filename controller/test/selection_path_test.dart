import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/common/selection_path.dart';

void main() {
  test('deep paths are iterative and reuse the resolved suffix', () {
    var calls = 0;
    final paths = SelectionPath((name) {
      calls++;
      final i = int.parse(name);
      return i == 20000 ? null : (name: '${i + 1}', testUrl: name);
    });
    expect(paths.resolve('0'), (name: '20000', testUrl: '19999'));
    expect(paths.resolve('1'), (name: '20000', testUrl: '19999'));
    expect(calls, 20001);
  });

  test('a cycle never invents a selected exit', () {
    final paths = SelectionPath((name) => (name: name == 'a' ? 'b' : 'a', testUrl: 'x'));
    expect(paths.resolve('a').name, 'a');
    expect(paths.resolve('b').name, 'b');
  });
}
