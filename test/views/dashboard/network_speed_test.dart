import 'package:funclash/models/models.dart';
import 'package:funclash/providers/app.dart';
import 'package:funclash/views/dashboard/widgets/network_speed.dart';
import 'package:funclash/widgets/line_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

void main() {
  testWidgets('a narrow card matches each rate to its own chart line', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(
          child: Scaffold(body: SizedBox(width: 260, child: NetworkSpeed())),
        ),
      ),
    );
    expect(find.text('0 B/s'), findsNWidgets(2));
    final upload = tester.getTopLeft(find.text('Upload'));
    expect(upload.dx, greaterThan(tester.getTopLeft(find.text('Download')).dx));
    container
        .read(trafficsProvider.notifier)
        .addTraffic(const Traffic(up: 1024, down: 2097152));
    await tester.pump();

    expect(tester.getTopLeft(find.text('Upload')), upload);
    expect(find.text('2 MB/s'), findsOneWidget);
    expect(find.text('1 KB/s'), findsOneWidget);
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    expect(chart.values.last, 2097152);
    expect(chart.secondary?.values.last, 1024);
    final samples = tester.widgetList<LineSample>(find.byType(LineSample));
    expect(samples.first.dashed, isFalse);
    expect(samples.first.color, chart.color);
    expect(samples.last.dashed, isTrue);
    expect(samples.last.color, chart.secondary?.color);
    expect(tester.widget<Text>(find.text('2 MB/s')).style?.color, chart.color);
    expect(
      tester.widget<Text>(find.text('1 KB/s')).style?.color,
      chart.secondary?.color,
    );
    expect(tester.takeException(), isNull);
  });
}
