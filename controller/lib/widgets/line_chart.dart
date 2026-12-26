import 'dart:math' as math;

import 'package:funclash_controller/common/shape.dart';
import 'package:material_ui/material_ui.dart';

class LineChart extends StatefulWidget {
  const LineChart({
    super.key,
    required this.values,
    required this.revision,
    required this.capacity,
    required this.minScale,
    required this.color,
    this.secondary,
  }) : assert(capacity > 1),
       assert(minScale > 0);

  final List<double> values;

  /// Advances by one for each sample appended to [values]. Any other change,
  /// such as a clear, starts the chart over.
  final int revision;

  final int capacity;

  /// The least value the top stands for, so idle noise stays near the baseline.
  final double minScale;

  final Color color;
  final ({List<double> values, Color color})? secondary;

  @override
  State<LineChart> createState() => _LineChartState();
}

class _LineChartState extends State<LineChart> {
  late _Series _series;
  _Series? _secondary;

  @override
  void initState() {
    super.initState();
    _update();
  }

  @override
  void didUpdateWidget(LineChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update(oldWidget);
  }

  void _update([LineChart? previous]) {
    final length = widget.capacity + _Series.radius + 1;
    final appended = widget.revision - (previous?.revision ?? 0);
    _Series update(_Series? series, List<double> values) {
      if (series == null ||
          widget.capacity != previous?.capacity ||
          appended < 0 ||
          appended > values.length) {
        return _Series.of(values, length);
      }
      if (appended == 0) return series;
      return series.append(values.sublist(values.length - appended));
    }

    _series = update(previous == null ? null : _series, widget.values);
    final secondary = widget.secondary;
    _secondary = secondary == null
        ? null
        : update(_secondary, secondary.values);
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox.expand(
        child: CustomPaint(
          painter: _LineChartPainter(
            series: _series,
            secondary: _secondary,
            secondaryColor: widget.secondary?.color,
            capacity: widget.capacity,
            minScale: widget.minScale,
            color: widget.color,
          ),
        ),
      ),
    );
  }
}

const _dashLength = 6.0;
const _dashGap = 5.0;

class LineSample extends StatelessWidget {
  const LineSample({super.key, required this.color, required this.dashed});

  final Color color;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: _dashGap,
      children: [
        for (var i = 0; i < (dashed ? 2 : 1); i++)
          Container(
            width: dashed ? _dashLength : 2 * _dashLength + _dashGap,
            height: 2,
            decoration: ShapeDecoration(shape: AppShape.full, color: color),
          ),
      ],
    );
  }
}

@immutable
class _Series {
  _Series._(this.values) : heights = _blur(values);

  factory _Series.of(List<double> window, int length) {
    final count = math.min(window.length, length);
    return _Series._(
      List.filled(length, 0.0)
        ..setAll(length - count, window.sublist(window.length - count)),
    );
  }

  static const _sigma = 1.5;
  static final radius = (_sigma * 2.5).ceil();
  static final _kernel = [
    for (var d = 0; d <= radius; d++) math.exp(-d * d / (2 * _sigma * _sigma)),
  ];

  final List<double> values;

  final List<double> heights;

  _Series append(List<double> samples) {
    final next = [...values, ...samples];
    return _Series._(next.sublist(next.length - values.length));
  }

  static List<double> _blur(List<double> values) {
    return [for (var i = 0; i < values.length; i++) _blurAt(values, i)];
  }

  static double _blurAt(List<double> values, int i) {
    var sum = 0.0;
    var weight = 0.0;
    final from = math.max(i - radius, 0);
    final to = math.min(i + radius, values.length - 1);
    for (var j = from; j <= to; j++) {
      final w = _kernel[(j - i).abs()];
      sum += w * values[j];
      weight += w;
    }
    return sum / weight;
  }

  /// Catmull-Rom slopes, clamped so no control point and no curve dips below 0.
  static List<double> slopesOf(List<double> values) {
    final last = values.length - 1;
    return [
      for (var i = 0; i <= last; i++)
        i == 0 || i == last
            ? 0.0
            : ((values[i + 1] - values[i - 1]) / 2).clamp(
                -3 * values[i],
                3 * values[i],
              ),
    ];
  }
}

class _LineChartPainter extends CustomPainter {
  _LineChartPainter({
    required this.series,
    required this.secondary,
    required this.secondaryColor,
    required this.capacity,
    required this.minScale,
    required this.color,
  });

  static const _strokeWidth = 2.0;

  /// Keeps the zero line clear of the card's rounded bottom corners.
  static const _baselineRatio = 0.7;

  final _Series series;
  final _Series? secondary;
  final Color? secondaryColor;
  final int capacity;
  final double minScale;
  final Color color;

  Paint _stroke(Color tint) => Paint()
    ..color = tint
    ..strokeWidth = _strokeWidth
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke;

  Path _curve(_Series data, Size size) {
    final step = size.width / (capacity - 1);
    final heights = data.heights;
    final slopes = _Series.slopesOf(heights);
    var x = size.width - (heights.length - 1) * step;
    var y = -heights[0];
    final curve = Path()..moveTo(x, y);
    for (var i = 1; i < heights.length; i++) {
      final nextX = x + step;
      final nextY = -heights[i];
      curve.cubicTo(
        x + step / 3,
        y - slopes[i - 1] / 3,
        nextX - step / 3,
        nextY + slopes[i] / 3,
        nextX,
        nextY,
      );
      x = nextX;
      y = nextY;
    }
    return curve;
  }

  Path _dashes(Path line) {
    final dashes = Path();
    for (final metric in line.computeMetrics()) {
      for (var x = 0.0; x < metric.length; x += _dashLength + _dashGap) {
        dashes.addPath(metric.extractPath(x, x + _dashLength), Offset.zero);
      }
    }
    return dashes;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final baseline = size.height * _baselineRatio;
    if (size.isEmpty || baseline <= _strokeWidth) return;
    final curve = _curve(series, size);
    final other = secondary == null ? null : _curve(secondary!, size);
    final top = math.max(
      minScale,
      math.max(-curve.getBounds().top, -(other?.getBounds().top ?? 0.0)),
    );
    final transform =
        (Matrix4.identity()
              ..translateByDouble(0, baseline, 0, 1)
              ..scaleByDouble(1, (baseline - _strokeWidth) / top, 1, 1))
            .storage;
    final line = curve.transform(transform);
    final area = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(line.getBounds().left, size.height)
      ..close();
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [color.withValues(alpha: 0.20), color.withValues(alpha: 0.03)],
      ).createShader(Offset.zero & size);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawPath(area, fillPaint)
      ..drawPath(line, _stroke(color));
    if (other != null) {
      canvas.drawPath(
        _dashes(other.transform(transform)),
        _stroke(secondaryColor!),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LineChartPainter oldDelegate) {
    return oldDelegate.series != series ||
        oldDelegate.secondary != secondary ||
        oldDelegate.secondaryColor != secondaryColor ||
        oldDelegate.capacity != capacity ||
        oldDelegate.minScale != minScale ||
        oldDelegate.color != color;
  }
}
