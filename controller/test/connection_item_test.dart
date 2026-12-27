import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/common/theme.dart';
import 'package:funclash_controller/features/connection/connection.dart';
import 'package:funclash_controller/l10n/l10n.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/state.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';

TrackerInfo _tracker({String id = '1'}) => TrackerInfo(
  id: id,
  start: DateTime.fromMillisecondsSinceEpoch(0),
  metadata: const Metadata(
    network: 'tcp',
    host: '2001:db8::1',
    destinationPort: '8443',
  ),
  chains: const ['DIRECT'],
  rule: '',
  rulePayload: '',
);

Widget _app(Widget child) {
  return ProviderScope(
    child: MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.delegate.supportedLocales,
      builder: (context, child) {
        globalState.measure = Measure.of(context, 1);
        globalState.theme = CommonTheme.of(context, 1);
        return child!;
      },
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  test(
    'paused requests keep the shown snapshot until the latest replaces it',
    () {
      final controller = TrackerInfoListController();
      addTearDown(controller.dispose);
      controller.setTrackerInfos([_tracker()]);
      controller.setAutoScrollToEnd(false);
      for (var i = 0; i < 5; i++) {
        controller.setTrackerInfos([_tracker(), _tracker(id: '2')]);
      }
      expect(controller.visible, [_tracker()]);
      final latest = [_tracker(id: '2'), _tracker(id: '2')];
      controller.resumeAutoScrollToEnd(latest);
      expect(controller.visible, latest);
      expect(controller.value.autoScrollToEnd, isTrue);
      controller.setTrackerInfos([]);
      expect(controller.visible, isEmpty);
    },
  );

  testWidgets('live panel distinguishes missing and zero speeds', (
    tester,
  ) async {
    Future<void> pumpRows(TrackerInfo tracker, {bool live = true}) async {
      await tester.pumpWidget(
        _app(
          TrackerInfoList(
            trackerInfos: [tracker],
            detailTitle: 'detail',
            isLive: live,
          ),
        ),
      );
      await tester.pump();
    }

    final legacy = _tracker();
    await pumpRows(legacy);
    expect(find.text('TCP'), findsOneWidget);
    expect(find.textContaining('/s'), findsNothing);
    expect(find.textContaining('1970'), findsNothing);
    final row = legacy.copyWith(start: DateTime(2026, 1, 1), uploadSpeed: 0);
    await pumpRows(row);
    expect(find.text('0B/s'), findsOneWidget);
    expect(find.textContaining('/s'), findsOneWidget);
    await pumpRows(row.copyWith(downloadSpeed: 4096));
    expect(find.text('4KB/s'), findsOneWidget);
    final context = tester.element(find.byType(TrackerInfoItem));
    expect(
      find.text(row.start.getLastUpdateTimeDesc(context, compact: true)),
      findsOneWidget,
    );
    await pumpRows(row, live: false);
    expect(find.text(row.start.showFull), findsOneWidget);
    expect(find.textContaining('/s'), findsNothing);
    await pumpRows(legacy, live: false);
    expect(find.byType(RecordTimestamp), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('panel detail copies host and port without a separate IP', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        SheetProvider(
          type: SheetType.page,
          child: TrackerInfoDetailView(trackerInfo: _tracker()),
        ),
      ),
    );
    await tester.pump();
    final copies = tester
        .widgetList<DetailRow>(find.byType(DetailRow))
        .map((row) => row.copyText);
    expect(copies, contains('[2001:db8::1]:8443'));
    expect(find.text('DIRECT'), findsOneWidget);
    expect(find.textContaining('1970'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
