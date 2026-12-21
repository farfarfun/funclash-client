import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/common/node_favorites.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('favorites follow the profile and host and survive reopening', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final a = nodeFavorites('a:1');
    final b = nodeFavorites('b:1');
    final sub = container.listen(a, (_, _) {});
    container.listen(b, (_, _) {});
    expect(await container.read(a.notifier).toggle('Tokyo'), isTrue);
    expect(container.read(b).names, isEmpty);
    sub.close();
    await container.pump();
    container.listen(a, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    expect(container.read(a).names, {'Tokyo'});
    container.read(a.notifier).filter();
    expect(container.read(a).only, isTrue);
    await container.read(a.notifier).toggle('Tokyo');
    expect(container.read(a).only, isFalse);
  });
}
