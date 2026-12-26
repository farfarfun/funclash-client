import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/l10n/l10n.dart';
import 'package:funclash_controller/widgets/traffic_statistics.dart';
import 'package:material_ui/material_ui.dart';

typedef _Map = Map<String, dynamic>;

Future<void> _showHistory(
  WidgetTester tester, {
  required _Map Function(_Map) read,
  required FutureOr<bool> Function(_Map) configure,
  DateTime Function()? now,
}) async {
  tester.view.physicalSize = const Size(800, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    localizationsDelegates: const [AppLocalizations.delegate],
    home: Scaffold(
      body: TrafficStatistics(
        padding: EdgeInsets.zero,
        now: now,
        configure: (changes) async => configure(changes),
        read: (args) async => {
          'days': 7, 'details': false,
          'direct': 0, 'proxy': 0, 'up': 0, 'down': 0, 'leaders': [],
          'rows': [
            {'time': (args['bounds'] as List).first, 'total': 0, 'recorded': false},
          ],
          ...read(args),
        },
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  test('local calendar selection includes the last date and rejects oversized ranges', () {
    final start = DateTime(2026, 1, 31);
    expect(trafficBounds(start, DateTime(2026, 2, 2)), hasLength(4));
    expect(trafficBounds(start, start).last * 1000, DateTime(2026, 2).millisecondsSinceEpoch);
    expect(() => trafficBounds(start, DateTime(2026, 4)), throwsRangeError);
  });

  test('fall back distinguishes the two local hours without changing ordinary times', () {
    const early = Duration(hours: -4);
    const late = Duration(hours: -5);
    String label(Duration offset, Duration before, Duration after) =>
        trafficTimeLabel('1:00 AM', offset, before: before, after: after);
    expect(label(early, early, late), '1:00 AM UTC-04:00');
    expect(label(late, early, late), '1:00 AM UTC-05:00');
    expect(label(late, late, late), '1:00 AM');
    expect(label(late, late, early), '1:00 AM');
  });

  testWidgets('refresh follows local dates, drops expired focus and keeps fixed dates', (tester) async {
    var now = DateTime(2026, 12, 26, 23, 59);
    late _Map query;
    await _showHistory(
      tester,
      now: () => now,
      read: (args) {
        query = args;
        return {};
      },
      configure: (_) => false,
    );
    Future<void> tap(String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    final label = MaterialLocalizations.of(tester.element(find.byType(TrafficStatistics)))
        .formatTimeOfDay(const TimeOfDay(hour: 0, minute: 0));
    await tap('$label —');
    expect(query['focus'], DateTime(2026, 12, 26).millisecondsSinceEpoch ~/ 1000);
    await tap('Selected · $label');
    expect(query['focus'], isNull);
    await tap('$label —');
    expect(query['focus'], isNotNull);
    now = DateTime(2026, 12, 27, 0, 3);
    await tap('Update');
    expect(query['bounds'], trafficBounds(now, now));
    expect(query['focus'], isNull);
    await tap('7 days');
    now = DateTime(2026, 12, 28);
    await tap('Update');
    expect(query['bounds'], trafficBounds(DateTime(2026, 12, 22), now));
    await tap('This month');
    now = DateTime(2027);
    await tap('Update');
    expect(query['bounds'], trafficBounds(now, now));
    await tap('Custom');
    final fixed = DateTimeRange(start: DateTime(2026, 12, 26), end: DateTime(2026, 12, 27));
    tester.state<NavigatorState>(find.byType(Navigator).first).pop(fixed);
    await tester.pumpAndSettle();
    now = DateTime(2027, 1, 2);
    await tap('Update');
    expect(query['bounds'], trafficBounds(fixed.start, fixed.end));
  });

  for (final patch in [true, false]) {
    testWidgets('stale retention needs fresh confirmation (settingsPatch=$patch)', (tester) async {
      final writes = <_Map>[];
      final settings = {'days': 7, 'details': true, 'settingsPatch': patch};
      await _showHistory(
        tester,
        read: (_) => settings,
        configure: (changes) {
          writes.add(changes);
          return !patch || writes.length > 1;
        },
      );
      Future<void> selectRetention() async {
        tester.widget<DropdownButton<int>>(find.byType(DropdownButton<int>)).onChanged!(14);
        await tester.pumpAndSettle();
      }

      settings['days'] = 31;
      settings['details'] = false;
      await selectRetention();
      if (patch) {
        expect(writes.single, {
          'expected': {'days': 7, 'details': true}, 'days': 14,
        });
      } else {
        expect(writes, isEmpty);
      }
      expect(find.textContaining('Traffic settings changed'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isFalse);
      await selectRetention();
      expect(find.textContaining('31 → 14'), findsOneWidget);
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(writes.last, patch
          ? {'expected': {'days': 31, 'details': false}, 'days': 14}
          : {'days': 14, 'details': false, 'clear': false});
    });
  }

  testWidgets('damaged settings need explicit confirmation before removing names', (tester) async {
    final writes = <_Map>[];
    await _showHistory(
      tester,
      read: (_) => {'settingsPatch': true, 'settingsError': writes.isEmpty, 'days': 31},
      configure: (changes) {
        writes.add(changes);
        return true;
      },
    );
    expect(find.textContaining('Traffic settings are unreadable'), findsOneWidget);
    await tester.tap(find.text('Save with name recording off'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(writes.single, {
      'expected': {'days': 31, 'details': false, 'settingsError': true}, 'details': false,
    });
    expect(find.textContaining('Traffic settings are unreadable'), findsNothing);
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

  testWidgets(
    'hidden breakdown omits names, filters and unsafe write retries',
    (tester) async {
      final save = Completer<bool>();
      var writes = 0;
      await _showHistory(
        tester,
        read: (args) => {
          'settingsPatch': true,
          'rows': [
            {'time': args['bounds'][0], 'total': 64},
          ],
          'up': 64,
          'proxy': 64,
          'leaders': [
            {'name': 'private-name', 'bytes': 64},
          ],
        },
        configure: (_) {
          writes++;
          return save.future;
        },
      );
      expect(find.text('Breakdown recording is off'), findsOneWidget);
      expect(find.text('private-name'), findsNothing);
      expect(find.byType(ChoiceChip), findsNWidgets(4));
      final toggle = find.byType(SwitchListTile);
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pump();
      expect(find.text('Saving changes…'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(toggle).onChanged, isNull);
      save.completeError(StateError('write failed'));
      await tester.pumpAndSettle();
      final failure = find.textContaining('Could not save.');
      expect(failure, findsOneWidget);
      await tester.tap(failure);
      await tester.pumpAndSettle();
      expect(failure, findsNothing);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect(writes, 1);
    },
  );

  testWidgets(
    'narrow history keeps chart semantics and long ranked names at large scale',
    (tester) async {
      final name = 'long-domain-name.' * 4;
      await _showHistory(
        tester,
        read: (args) => {
          'details': true,
          'captured': true,
          'rows': [
            {'time': args['bounds'][0], 'total': 1024},
          ],
          'down': 1024,
          'proxy': 1024,
          'leaders': [
            {'name': name, 'bytes': 768},
          ],
        },
        configure: (_) => false,
      );
      tester.view.physicalSize = const Size(320, 2300);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      final time = MaterialLocalizations.of(
        tester.element(find.byType(TrafficStatistics)),
      ).formatTimeOfDay(const TimeOfDay(hour: 0, minute: 0));
      expect(find.bySemanticsLabel('$time · 1KB'), findsOneWidget);
      expect(find.text(name), findsOneWidget);
      expect(find.text('768B · 75.0%'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        .75,
      );
      expect(tester.takeException(), isNull);
    },
  );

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
    expect(find.text('0B'), findsOneWidget);
    final chart = find.byWidgetPredicate((widget) =>
        widget is ListView && widget.scrollDirection == Axis.horizontal);
    final scroll = tester.widget<ListView>(chart).controller!;
    final label = MaterialLocalizations.of(tester.element(chart)).formatTimeOfDay(
      const TimeOfDay(hour: 19, minute: 0),
    );
    await tester.scrollUntilVisible(
      find.text('$label —'),
      200,
      scrollable: find.descendant(of: chart, matching: find.byType(Scrollable)).first,
    );
    await tester.pumpAndSettle();
    final offset = scroll.offset;
    await tester.tap(find.text('$label —'));
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('0B'), findsNothing);
    requests.last.complete(report);
    await tester.pumpAndSettle();
    expect(offset, greaterThan(0));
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
