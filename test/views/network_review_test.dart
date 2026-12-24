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
    const result = ProbeResult(
      body: 'private-test-data',
      chains: ['private-test-data'],
      statusCode: 204,
      delay: 17,
    );
    when(() => core.networkState(any())).thenAnswer(
      (_) async => {'running': true, 'port': 7890, 'tun': false, 'redirect': false},
    );
    when(core.networkReview).thenAnswer(
      (_) async => const {'direct': result, 'routed': result},
    );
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
    verifyNever(core.networkReview);
    await tester.tap(find.widgetWithText(FilledButton, 'Check'));
    await tester.pumpAndSettle();
    verify(core.networkReview).called(1);
    expect(find.textContaining('HTTP 204'), findsNWidgets(2));
    expect(find.textContaining('private-test-data'), findsNothing);
    container.read(runTimeProvider.notifier).value = null;
    await tester.pumpAndSettle();
    expect(find.textContaining('HTTP 204'), findsNothing);
  });

  testWidgets('diagnoses a busy port while stopped without sending a probe', (tester) async {
    final core = _Core();
    when(() => core.networkState(any())).thenAnswer(
      (_) async => {'running': false, 'portBusy': true, 'dnsLoop': true},
    );
    final container = ProviderContainer(overrides: [
      coreHandlerProvider.overrideWithValue(core),
      profilesProvider.overrideWith(TestProfiles.new),
    ]);
    addTearDown(container.dispose);
    globalState.container = container;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const TestApp(child: NetworkReview()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Check'));
    await tester.pumpAndSettle();
    verifyNever(core.networkReview);
    expect(find.text('Port in use'), findsOneWidget);
    expect(find.text('DNS upstream points to this listener'), findsOneWidget);
    container.read(patchClashConfigProvider.notifier).update(
      (value) => value.copyWith(mixedPort: 8011),
    );
    await tester.pumpAndSettle();
    expect(find.text('Port in use'), findsNothing);
  });
}
