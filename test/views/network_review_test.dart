import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/core/controller.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/state.dart';
import 'package:funclash/views/network_review.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _Core extends Mock implements CoreController {}

void main() {
  testWidgets('diagnostic results exclude raw response and route data', (tester) async {
    final core = _Core();
    registerFallbackValue(const ProbeParams(url: '', timeout: 5000));
    when(() => core.probe(any())).thenAnswer((_) async => const ProbeResult(
      body: 'private-test-data',
      chains: ['private-test-data'],
      statusCode: 204,
      delay: 17,
    ));
    final container = ProviderContainer(overrides: [
      coreHandlerProvider.overrideWithValue(core),
      profilesProvider.overrideWith(TestProfiles.new),
    ]);
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(runTimeProvider.notifier).value = 1;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const TestApp(child: NetworkReview()),
    ));
    await tester.pumpAndSettle();
    verifyNever(() => core.probe(any()));
    await tester.tap(find.widgetWithText(FilledButton, 'Check'));
    await tester.pumpAndSettle();
    verify(() => core.probe(any())).called(2);
    expect(find.textContaining('HTTP 204'), findsNWidgets(2));
    expect(find.textContaining('private-test-data'), findsNothing);
  });
}
