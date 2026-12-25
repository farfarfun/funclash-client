import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funclash/core/controller.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/state.dart';
import 'package:funclash/views/network_review.dart';
import 'package:funclash/views/tailnet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _Core extends Mock implements CoreController {}

void main() {
  testWidgets('tailnet checks status without connecting and only starts on request', (tester) async {
    final core = _Core();
    final profile = Profile.normal(label: 'Local profile');
    when(() => core.tailnet(profile.id, 'status')).thenAnswer((_) async => {'state': 'off'});
    when(() => core.tailnet(profile.id, 'start')).thenAnswer((_) async => {
      'state': 'online', 'peers': [{'ip': '100.64.0.2', 'online': true}],
    });
    when(() => core.tailnet(profile.id, 'logout')).thenAnswer((_) async => {'state': 'off'});
    final container = ProviderContainer(overrides: [
      coreHandlerProvider.overrideWithValue(core),
      profilesProvider.overrideWith(() => TestProfiles([profile])),
      currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
    ]);
    addTearDown(container.dispose);
    globalState.container = container;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const TestApp(child: TailnetView()),
    ));
    await tester.pumpAndSettle();
    verifyNever(() => core.tailnet(profile.id, 'start'));
    await tester.tap(find.widgetWithText(FilledButton, 'Start'));
    await tester.pumpAndSettle();
    expect(find.text('100.64.0.2'), findsOneWidget);
    verify(() => core.tailnet(profile.id, 'status')).called(1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 11));
    verifyNever(() => core.tailnet(profile.id, 'status'));
    when(() => core.tailnet(profile.id, 'status')).thenAnswer((_) async => {
      'state': 'online', 'peers': [{'ip': '100.64.0.3', 'online': true}],
    });
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('100.64.0.3'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Sign out and clear session'));
    await tester.pumpAndSettle();
    expect(find.text('100.64.0.3'), findsNothing);
  });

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
