import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/l10n/l10n.dart';
import 'package:funclash_controller/widgets/traffic_statistics.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('local calendar selection includes the last date and rejects oversized ranges', () {
    final start = DateTime(2026, 1, 31);
    expect(trafficBounds(start, DateTime(2026, 2, 2)), hasLength(4));
    expect(trafficBounds(start, start).last * 1000, DateTime(2026, 2).millisecondsSinceEpoch);
    expect(() => trafficBounds(start, DateTime(2026, 4)), throwsRangeError);
  });

  testWidgets('only the latest period can publish data, even when empty', (tester) async {
    final requests = <Completer<Map<String, dynamic>>>[];
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [AppLocalizations.delegate],
      home: Scaffold(
        body: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: TrafficStatistics(
            padding: EdgeInsets.zero,
            configure: (_) async => false,
            read: (_) {
              final pending = Completer<Map<String, dynamic>>();
              requests.add(pending);
              return pending.future;
            },
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.tap(find.text('7 days'));
    await tester.pump();
    expect(requests, hasLength(2));
    final empty = <String, dynamic>{
      'days': 7, 'first': null, 'rows': [{'time': 0, 'total': 0, 'recorded': false, 'damaged': true}],
      'direct': 0, 'proxy': 0, 'up': 0, 'down': 0, 'leaders': [],
    };
    requests.last.complete(empty);
    await tester.pumpAndSettle();
    requests.first.complete({...empty, 'up': 837, 'direct': 837});
    await tester.pumpAndSettle();
    expect(find.textContaining('837'), findsNothing);
    expect(find.textContaining('Part of the history'), findsOneWidget);
    expect(find.text('No samples recorded'), findsOneWidget);
    expect(find.textContaining('NaN'), findsNothing);
    expect(find.textContaining('Total traffic'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('delayed focus keeps the chart and separates zero from missing samples', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <Completer<Map<String, dynamic>>>[];
    final writes = <Map<String, dynamic>>[];
    const host = 'https://office.example:8080';
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [AppLocalizations.delegate],
      home: Scaffold(
        body: TrafficStatistics(
          device: host,
          padding: EdgeInsets.zero,
          configure: (value) async {
            writes.add(value);
            return true;
          },
          read: (_) {
            final pending = Completer<Map<String, dynamic>>();
            requests.add(pending);
            return pending.future;
          },
        ),
      ),
    ));
    final rows = [
      for (var hour = 0; hour < 24; hour++)
        {'time': DateTime(2026, 1, 1, hour).millisecondsSinceEpoch ~/ 1000,
         'total': 0, 'recorded': hour != 19},
    ];
    final report = <String, dynamic>{
      'rows': rows, 'days': 7, 'details': true, 'captured': false,
      'direct': 0, 'proxy': 0, 'up': 0, 'down': 0, 'leaders': [],
    };
    requests.single.complete(report);
    await tester.pumpAndSettle();
    expect(find.textContaining('Total traffic · 0'), findsOneWidget);
    final chart = find.byWidgetPredicate((widget) =>
        widget is ListView && widget.scrollDirection == Axis.horizontal);
    await tester.drag(chart, const Offset(-900, 0));
    await tester.pumpAndSettle();
    final scroll = tester.widget<ListView>(chart).controller!;
    final offset = scroll.offset;
    final label = MaterialLocalizations.of(tester.element(chart)).formatTimeOfDay(
      const TimeOfDay(hour: 19, minute: 0),
    );
    await tester.tap(find.text('$label —'));
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.textContaining('Total traffic · 0'), findsNothing);
    requests.last.complete(report);
    await tester.pumpAndSettle();
    expect(scroll.offset, offset);
    expect(find.text('No samples recorded'), findsOneWidget);
    expect(find.textContaining('No breakdown'), findsNothing);
    await tester.drag(find.byType(TrafficStatistics), const Offset(0, -800));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear data'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.textContaining(host)), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
  });
}
