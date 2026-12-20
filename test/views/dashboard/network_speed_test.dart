import 'package:funclash/models/models.dart';
import 'package:funclash/providers/app.dart';
import 'package:funclash/views/dashboard/widgets/network_speed.dart';
import 'package:funclash/widgets/line_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

void main() {
  testWidgets('a narrow card separates both rates and charts their sum', (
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
    expect(chart.values.last, 2098176);
    expect(tester.takeException(), isNull);
  });
}
