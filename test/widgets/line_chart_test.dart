import 'package:funclash/widgets/line_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _color = Color(0xFF3366FF);
const _secondary = Color(0xFF995522);

final _canvas = find.descendant(
  of: find.byType(LineChart),
  matching: find.byType(CustomPaint),
);

Widget _chart(
  List<double> values, {
  required int revision,
  List<double>? secondary,
}) {
  return Center(
    child: SizedBox(
      width: 290,
      height: 100,
      child: LineChart(
        values: values,
        revision: revision,
        capacity: 30,
        minScale: 1,
        color: _color,
        secondary: secondary == null
            ? null
            : (values: secondary, color: _secondary),
      ),
    ),
  );
}

Rect _lineBounds(WidgetTester tester) {
  late Rect bounds;
  expect(
    tester.renderObject(_canvas),
    paints..something((method, arguments) {
      if (method != #drawPath ||
          (arguments[1] as Paint).style != PaintingStyle.stroke) {
        return false;
      }
      bounds = (arguments[0] as Path).getBounds();
      return true;
    }),
  );
  return bounds;
}

void main() {
  testWidgets('a new sample redraws the chart and leaves nothing animating', (
    tester,
  ) async {
    await tester.pumpWidget(_chart(const [1, 2, 3], revision: 3));
    await tester.pumpWidget(_chart(const [1, 2, 3, 40], revision: 4));

    expect(
      tester.hasRunningAnimations,
      isFalse,
      reason: 'an animation here repaints the whole window on every vsync',
    );
    expect(
      tester.renderObject(_canvas),
      paints
        ..path(style: PaintingStyle.fill)
        ..path(color: _color, style: PaintingStyle.stroke),
    );
  });

  testWidgets('a dashed second line shares the scale and repaint revision', (
    tester,
  ) async {
    // Fill the smoothing window so a gap cannot skip a peak in the startup ramp.
    const samples = 60;
    final down = List.filled(samples, 10.0);
    final up = List.filled(samples, 20.0);
    await tester.pumpWidget(_chart(down, revision: samples));
    final top = _lineBounds(tester).top;
    await tester.pumpWidget(_chart(down, revision: samples, secondary: up));
    final painter = tester.widget<CustomPaint>(_canvas).painter!;
    late Path dashes;
    expect(_lineBounds(tester).top, closeTo((70 + top) / 2, 0.01));
    expect(
      tester.renderObject(_canvas),
      paints
        ..path(style: PaintingStyle.fill)
        ..path(color: _color, style: PaintingStyle.stroke)
        ..something((method, arguments) {
          if (method != #drawPath) return false;
          final paint = arguments[1] as Paint;
          if (paint.style != PaintingStyle.stroke ||
              paint.color.toARGB32() != _secondary.toARGB32()) {
            return false;
          }
          dashes = arguments[0] as Path;
          return true;
        }),
    );
    expect(dashes.computeMetrics().length, greaterThan(1));
    expect(dashes.getBounds().top, closeTo(top, 0.01));

    await tester.pumpWidget(_chart(down, revision: samples, secondary: up));
    final unchanged = tester.widget<CustomPaint>(_canvas).painter!;
    expect(unchanged.shouldRepaint(painter), isFalse);
    await tester.pumpWidget(_chart(down, revision: samples));
    expect(_lineBounds(tester).top, closeTo(top, 0.01));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a spike stays below the top', (tester) async {
    final idle = List.filled(20, 0.0);
    await tester.pumpWidget(_chart([...idle, 10], revision: 21));
    expect(_lineBounds(tester).top, greaterThan(0));

    await tester.pumpWidget(_chart([...idle, 10, 0], revision: 22));
    expect(_lineBounds(tester).top, greaterThan(0));
  });

  testWidgets('a clear starts the chart over', (tester) async {
    await tester.pumpWidget(_chart(const [1, 2, 3], revision: 3));
    expect(_lineBounds(tester).height, greaterThan(0));

    await tester.pumpWidget(_chart(const [], revision: 0));
    expect(_lineBounds(tester).height, 0);
  });
}
