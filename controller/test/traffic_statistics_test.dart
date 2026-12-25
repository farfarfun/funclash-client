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
}
