import 'dart:async';

import 'package:funclash/common/common.dart';
import 'package:funclash/core/controller.dart';
import 'package:funclash/core/interface.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/app.dart';
import 'package:funclash/providers/database.dart';
import 'package:funclash/state.dart';
import 'package:funclash/views/connection/connections.dart';
import 'package:funclash/widgets/null_status.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class MockCoreHandlerInterface extends Mock implements CoreHandlerInterface {}

TrackerInfo _tracker({
  required String id,
  String host = 'example.com',
  String process = 'curl',
  List<String> chains = const ['Proxy'],
  int upload = 0,
  int download = 0,
  DateTime? start,
}) {
  return TrackerInfo(
    id: id,
    upload: upload,
    download: download,
    start: start ?? DateTime.utc(2026),
    metadata: Metadata(
      network: 'tcp',
      host: host,
      destinationIP: '1.1.1.1',
      destinationPort: '443',
      process: process,
    ),
    chains: chains,
    rule: 'DOMAIN',
    rulePayload: host,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockCoreHandlerInterface core;
  late ProviderContainer container;

  setUpAll(() {
    core = MockCoreHandlerInterface();
    CoreController.resetInstance();
    CoreController.test(core);
  });

  tearDownAll(CoreController.resetInstance);

  setUp(() {
    reset(core);
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        viewSizeProvider.overrideWithBuild((_, _) => const Size(1400, 1000)),
      ],
    );
    globalState.container = container;
  });

  tearDown(() => container.dispose());

  Future<void> pumpConnections(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: ConnectionsView()),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> pumpPastArrivalHold(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(commonDuration);
  }

  Future<void> teardownView(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  }

  testWidgets('shows the empty state when core reports no connections', (
    tester,
  ) async {
    when(core.getConnections).thenAnswer((_) async => const <TrackerInfo>[]);

    await pumpConnections(tester);

    expect(find.byType(NullStatus), findsOneWidget);
    expect(tester.takeException(), null);

    await teardownView(tester);
  });

  testWidgets('shows the empty state until core answers', (tester) async {
    final pending = Completer<List<TrackerInfo>>();
    when(core.getConnections).thenAnswer((_) => pending.future);

    await pumpConnections(tester);
    expect(find.byType(NullStatus), findsOneWidget);

    pending.complete([_tracker(id: 'a', host: 'alpha.test')]);
    await tester.pump();
    expect(find.byType(NullStatus), findsOneWidget);

    await pumpPastArrivalHold(tester);

    expect(find.byType(NullStatus), findsNothing);
    expect(find.textContaining('alpha.test'), findsWidgets);
    expect(tester.takeException(), null);

    await teardownView(tester);
  });

  testWidgets('renders one row per reported connection', (tester) async {
    when(core.getConnections).thenAnswer(
      (_) async => [
        _tracker(id: 'a', host: 'alpha.test'),
        _tracker(id: 'b', host: 'beta.test'),
      ],
    );

    await pumpConnections(tester);
    await pumpPastArrivalHold(tester);

    expect(find.byType(NullStatus), findsNothing);
    expect(find.textContaining('alpha.test'), findsWidgets);
    expect(find.textContaining('beta.test'), findsWidgets);
    expect(tester.takeException(), null);

    await teardownView(tester);
  });

  testWidgets('preserves the order returned by the host', (tester) async {
    when(core.getConnections).thenAnswer(
      (_) async => [
        _tracker(id: 'b', host: 'beta.test', upload: 300, download: 300),
        _tracker(
          id: 'c',
          host: 'gamma.test',
          download: 100,
          start: DateTime.utc(2026, 2),
        ),
        _tracker(id: 'a', host: 'alpha.test', download: 100),
      ],
    );

    await pumpConnections(tester);
    await pumpPastArrivalHold(tester);

    double topOf(String host) =>
        tester.getTopLeft(find.textContaining(host).first).dy;
    expect(topOf('beta.test'), lessThan(topOf('gamma.test')));
    expect(topOf('gamma.test'), lessThan(topOf('alpha.test')));
    expect(tester.takeException(), null);

    await teardownView(tester);
  });

  testWidgets('shows a retry action when core throws', (tester) async {
    when(core.getConnections).thenThrow(StateError('core down'));

    await pumpConnections(tester);
    expect(find.text('Couldn’t load records'), findsOneWidget);
    when(core.getConnections).thenAnswer((_) async => [_tracker(id: 'a')]);
    await tester.tap(find.byTooltip('Retry'));
    await tester.pump();
    expect(find.text('Couldn’t load records'), findsNothing);
    expect(find.byType(NullStatus), findsOneWidget);

    await pumpPastArrivalHold(tester);
    when(core.getConnections).thenThrow(StateError('timed out'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(
      find.text('Refresh failed · showing earlier records'),
      findsOneWidget,
    );
    expect(find.textContaining('example.com'), findsWidgets);
    expect(tester.takeException(), null);

    await teardownView(tester);
  });

  testWidgets('stops polling once the view is disposed', (tester) async {
    when(core.getConnections).thenAnswer((_) async => const <TrackerInfo>[]);

    await pumpConnections(tester);
    await teardownView(tester);
    clearInteractions(core);

    await tester.pump(const Duration(seconds: 3));

    verifyNever(core.getConnections);
  });

  testWidgets('cancelling leaves every connection alone', (tester) async {
    when(core.getConnections).thenAnswer((_) async => [_tracker(id: 'a')]);
    await pumpConnections(tester);
    await pumpPastArrivalHold(tester);
    await tester.tap(find.byTooltip('Close connections'));
    await tester.pump();
    await tester.pump(commonDuration);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pump();
    await tester.pump(commonDuration);
    verifyNever(core.closeConnections);
    expect(find.textContaining('example.com'), findsWidgets);
    await teardownView(tester);
  });

  testWidgets(
    'a pending close cannot be requested twice and a failure releases it',
    (tester) async {
      final closing = Completer<bool>();
      when(core.getConnections).thenAnswer((_) async => [_tracker(id: 'a')]);
      when(() => core.closeConnection('a')).thenAnswer((_) => closing.future);
      await pumpConnections(tester);
      await pumpPastArrivalHold(tester);
      final close = find.bySemanticsLabel('Block connection · example.com:443');
      await tester.tap(close);
      await tester.tap(close);
      await tester.pump();
      verify(() => core.closeConnection('a')).called(1);
      closing.completeError(StateError('offline'));
      await tester.pump();
      when(() => core.closeConnection('a')).thenAnswer((_) async => false);
      await tester.tap(close);
      await tester.pump();
      verify(() => core.closeConnection('a')).called(1);
      expect(tester.takeException(), isNull);
      await teardownView(tester);
    },
  );

  testWidgets('waits for closeConnections before refreshing the list', (
    tester,
  ) async {
    final closing = Completer<bool>();
    var reads = 0;
    when(core.getConnections).thenAnswer((_) async {
      reads++;
      return closing.isCompleted
          ? const <TrackerInfo>[]
          : [_tracker(id: 'a', host: 'alpha.test')];
    });
    when(core.closeConnections).thenAnswer((_) => closing.future);

    await pumpConnections(tester);
    await pumpPastArrivalHold(tester);
    final beforeTap = reads;

    await tester.tap(find.byTooltip('Close connections'));
    await tester.pump();
    await tester.pump(commonDuration);
    verifyNever(core.closeConnections);
    expect(
      tester
          .widget<SelectableText>(find.byType(SelectableText))
          .textSpan
          ?.toPlainText(),
      contains('including those hidden'),
    );
    await tester.tap(find.widgetWithText(TextButton, 'Close connections'));
    await tester.pump();
    verify(core.closeConnections).called(1);
    expect(reads, beforeTap);

    closing.complete(true);
    await tester.pump();
    await tester.pump();
    expect(reads, beforeTap + 1);

    await teardownView(tester);
  });
}
