import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

void main() {
  testWidgets('DetailRow centers its label beside a wrapped value', (
    tester,
  ) async {
    const value = 'udp://119.29.29.29:53 udp://223.5.5.5:53';
    await tester.pumpWidget(
      TestApp(
        child: Center(
          child: SizedBox(
            width: 460,
            child: DetailRow.text(title: 'Source', value: value),
          ),
        ),
      ),
    );

    final label = tester.getRect(find.text('Source'));
    final text = tester.getRect(find.text(value));
    expect(text.height, greaterThan(label.height));
    expect(text.center.dy, moreOrLessEquals(label.center.dy, epsilon: 1));
    final row = tester.getRect(find.byType(DetailRow));
    expect(row.right - text.right, closeTo(label.left - row.left, 1));
    final action = tester.getSemantics(find.byType(DetailRow));
    expect(action, isSemantics(isButton: true, hasTapAction: true));
    expect(action.label, 'Source $value');
  });

  testWidgets('copy actions describe visible content only', (tester) async {
    await tester.pumpWidget(
      const TestApp(
        child: Center(
          child: DetailRow(title: 'Copy report', copyText: 'private contents'),
        ),
      ),
    );
    final action = tester.getSemantics(find.byType(DetailRow));
    expect(action, isSemantics(isButton: true, hasTapAction: true));
    expect(action.label, 'Copy report');
    expect(find.bySemanticsLabel(RegExp('private contents')), findsNothing);
  });

  testWidgets('narrow or enlarged details give the value a whole line', (
    tester,
  ) async {
    const value = 'tls://[2001:db8:1234:56::1]:853';
    for (final (width, scale) in [(240.0, 1.0), (600.0, 1.4)]) {
      await tester.pumpWidget(
        TestApp(
          child: Center(
            child: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: SizedBox(
                width: width,
                child: DetailRow.text(title: 'Source', value: value),
              ),
            ),
          ),
        ),
      );
      final label = tester.getRect(find.text('Source'));
      final detail = tester.getRect(find.text(value));
      expect(detail.top, greaterThanOrEqualTo(label.bottom));
      expect(detail.left, closeTo(label.left, 1));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('DetailRow without a value lets a long title wrap', (
    tester,
  ) async {
    const answer = '2400:cb00:2048:1::6814:1c3b 2400:cb00:2048:1::6814:1d3b';
    Future<double> heightAt(double width) async {
      await tester.pumpWidget(
        TestApp(
          child: Center(
            child: SizedBox(
              width: width,
              child: const DetailRow(title: answer, copyText: answer),
            ),
          ),
        ),
      );
      return tester.getRect(find.text(answer)).height;
    }

    final singleLine = await heightAt(800);
    expect(await heightAt(240), greaterThan(singleLine));
    expect(tester.takeException(), isNull);
  });
}
