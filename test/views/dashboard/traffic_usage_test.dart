import 'package:funclash/models/models.dart';
import 'package:funclash/providers/app.dart';
import 'package:funclash/views/dashboard/widget_metrics.dart';
import 'package:funclash/views/dashboard/widgets/traffic_usage.dart';
import 'package:funclash/widgets/donut_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

void main() {
  Future<void> pumpCard(
    WidgetTester tester, {
    required double width,
    required double unitHeight,
  }) async {
    await tester.pumpWidget(
      TestApp(
        overrides: [
          totalTrafficProvider.overrideWithBuild(
            (_, _) => const Traffic(down: 2048, up: 1024),
          ),
        ],
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: DashboardWidgetMetrics(
                unitHeight: unitHeight,
                child: const TrafficUsage(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a tall card centers the total above the two directions', (
    tester,
  ) async {
    await pumpCard(tester, width: 260, unitHeight: 120);

    expect(find.text('Upload'), findsOneWidget);
    final chart = tester.getRect(find.byType(DonutChart));
    expect(chart.center.dx, closeTo(130, 1));
    expect(chart.bottom, lessThan(tester.getRect(find.text('Download')).top));
    expect(tester.getCenter(find.text('3 KB')).dx, closeTo(chart.center.dx, 1));
    expect(tester.getCenter(find.text('3 KB')).dy, closeTo(chart.center.dy, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a compact card keeps both directions and units together', (
    tester,
  ) async {
    await pumpCard(tester, width: 138, unitHeight: 80);

    expect(find.text('Upload'), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);
    final down = tester.getRect(find.text('2 KB'));
    final up = tester.getRect(find.text('1 KB'));
    expect(up.right, closeTo(down.right, 1));
    expect(up.top, greaterThan(down.bottom));
    expect(tester.getSize(find.byType(DonutChart)).width, greaterThan(0));
    expect(tester.takeException(), isNull);
  });
}
