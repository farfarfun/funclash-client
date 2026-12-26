import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/models/common.dart';
import 'package:material_ui/material_ui.dart';

import 'donut_chart.dart';

typedef _Map = Map<String, dynamic>;

List<int> trafficBounds(DateTime start, DateTime end) {
  DateTime day(DateTime at, [int delta = 0]) => DateTime(at.year, at.month, at.day + delta);
  final first = day(start);
  final stop = day(end, 1);
  final hourly = first == day(end);
  final result = <int>[];
  var cursor = first;
  while (cursor.isBefore(stop)) {
    if (result.length >= 31) throw RangeError('traffic range');
    result.add(cursor.millisecondsSinceEpoch ~/ 1000);
    cursor = hourly ? cursor.add(const Duration(hours: 1)) : day(cursor, 1);
  }
  if (result.isEmpty) throw RangeError('traffic range');
  return [...result, stop.millisecondsSinceEpoch ~/ 1000];
}

class TrafficStatistics extends StatefulWidget {
  const TrafficStatistics({
    super.key,
    this.device,
    required this.read,
    required this.configure,
    required this.padding,
  });

  final Future<_Map> Function(_Map) read;
  final Future<bool> Function(_Map) configure;
  final EdgeInsets padding;
  final String? device;

  @override
  State<TrafficStatistics> createState() => _TrafficStatisticsState();
}

class _TrafficStatisticsState extends State<TrafficStatistics> {
  final _trendScroll = ScrollController();
  int _revision = 0;
  bool _loading = false;

  String get _target {
    final l = context.appLocalizations;
    return widget.device == null ? l.hostLocal : '${l.remote} · ${widget.device}';
  }

  @override
  void dispose() {
    _trendScroll.dispose();
    super.dispose();
  }

  int _range = 0;
  int? _focus;
  String _dimension = 'app';
  late List<int> _edges;
  _Map? _data;
  bool _error = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _preset(0);
  }

  void _preset(int index) {
    final now = DateTime.now();
    final first = switch (index) {
      1 => DateTime(now.year, now.month, now.day - 6),
      2 => DateTime(now.year, now.month),
      _ => now,
    };
    _range = index;
    _edges = trafficBounds(first, now);
    _focus = null;
    _refresh(reset: true);
  }

  Future<void> _choose() async {
    final now = DateTime.now();
    final dates = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year, now.month, now.day - 30),
      lastDate: now,
    );
    if (!mounted || dates == null) return;
    _range = 3;
    _edges = trafficBounds(dates.start, dates.end);
    _focus = null;
    await _refresh(reset: true);
  }

  Future<void> _refresh({bool reset = false}) async {
    final revision = ++_revision;
    if (reset && _trendScroll.hasClients) _trendScroll.jumpTo(0);
    setState(() {
      if (reset) _data = null;
      _loading = true;
      _error = false;
    });
    try {
      final result = await widget.read({
        'bounds': _edges,
        'dimension': _dimension,
        'focus': _focus,
      });
      if (mounted && revision == _revision) {
        setState(() {
          _loading = false;
          _data = result;
        });
      }
    } catch (_) {
      if (mounted && revision == _revision) {
        setState(() {
          _loading = false;
          _error = true;
        });
      }
    }
  }

  Future<void> _save({bool? details, int? days, bool clear = false}) async {
    final data = _data;
    if (data == null || _saving) return;
    final l = context.appLocalizations;
    if (clear || details == false || (days != null && days < (data['days'] as int))) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(clear ? l.usageClear : details == false ? l.usageForget : l.usageRetention),
          content: Text([
            _target,
            if (clear) l.usageClearScope
            else if (days != null) '${data['days']} → $days · ${l.usageShorten}'
            else l.usageTotalsKept,
          ].join('\n\n')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(l.confirm)),
          ],
        ),
      );
      if (!mounted || proceed != true || data != _data) return;
    }
    setState(() => _saving = true);
    try {
      final ok = await widget.configure({
        'days': days ?? data['days'],
        'details': details ?? data['details'],
        'clear': clear,
      });
      if (!ok) throw StateError('traffic settings');
      if (mounted) await _refresh(reset: clear || details == false || days != null);
    } catch (_) {
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _label(int time) {
    final at = DateTime.fromMillisecondsSinceEpoch(time * 1000);
    final material = MaterialLocalizations.of(context);
    return _edges[1] - _edges[0] <= 3600
        ? material.formatTimeOfDay(TimeOfDay.fromDateTime(at))
        : material.formatShortDate(at);
  }

  Widget _trend(List<dynamic> rows) {
    final peak = rows.fold<int>(0, (max, item) => item['total'] > max ? item['total'] as int : max);
    final colors = context.colorScheme;
    return SizedBox(
      height: 128,
      child: ListView.separated(
        controller: _trendScroll,
        scrollDirection: Axis.horizontal,
        itemCount: rows.length,
        separatorBuilder: (_, _) => const SizedBox(width: 4),
        itemBuilder: (context, index) {
          final row = rows[index] as _Map;
          final time = row['time'] as int;
          final total = row['total'] as int;
          final label = _label(time);
          final l = context.appLocalizations;
          final value = [
            row['recorded'] == false ? l.usageNoRecord : total.traffic.show,
            if (row['damaged'] == true) l.usageDamaged,
          ].join(' · ');
          final selected = time == _focus;
          return Semantics(
            selected: selected,
            label: '$label · $value',
            child: Tooltip(
              message: '$label · $value',
              child: InkWell(
                customBorder: AppShape.sm,
                onTap: () {
                  _focus = selected ? null : time;
                  _refresh();
                },
                child: SizedBox(
                  width: 52,
                  child: Column(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            width: 24,
                            height: peak == 0 ? 2 : 2 + 86 * total / peak,
                            decoration: ShapeDecoration(
                              shape: AppShape.xs,
                              color: row['damaged'] == true ? colors.error
                                  : selected ? colors.tertiary : total == 0
                                  ? colors.outlineVariant : colors.primary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      FittedBox(fit: BoxFit.scaleDown, child: Text(
                        row['recorded'] == false ? '$label —' : label,
                      )),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _snapshot(_Map data) {
    final l = context.appLocalizations;
    final colors = context.colorScheme;
    final up = data['up'] as int;
    final down = data['down'] as int;
    final direct = data['direct'] as int;
    final proxy = data['proxy'] as int;
    final total = up + down;
    final days = data['days'] as int;
    final rows = data['rows'] as List<dynamic>;
    final selected = rows.where((row) => _focus == null || row['time'] == _focus);
    final recorded = selected.any((row) => row['recorded'] != false);
    final ready = !_loading && !_error;
    final first = data['first'] as int?;
    final last = data['last'] as int?;
    String stamp(int time) {
      final at = DateTime.fromMillisecondsSinceEpoch(time * 1000);
      final material = MaterialLocalizations.of(context);
      return '${material.formatShortDate(at)} ${material.formatTimeOfDay(TimeOfDay.fromDateTime(at))}';
    }
    String percent(int bytes) => total == 0 ? '—' : '${(100 * bytes / total).toStringAsFixed(1)}%';
    Widget rank(String name, int bytes) => ListTile(
      title: Text(name),
      subtitle: Text('${bytes.traffic.show} · ${percent(bytes)}'),
    );
    final dimensions = {'app': l.app, 'domain': l.domain, 'node': l.proxies, 'group': l.proxyGroup};
    return [
      if (data['storageError'] == true)
        Text(l.usageStorageError, style: TextStyle(color: colors.error)),
      Text(l.trafficHistoryNote),
      if (rows.any((row) => row['damaged'] == true))
        Text(l.usageDamaged, style: TextStyle(color: colors.error)),
      if (first != null && last != null)
        Text('${l.usageSamples} · ${stamp(first)} – ${stamp(last)}'),
      _trend(rows),
      if (_focus case final time?)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: InputChip(label: Text('${l.selected} · ${_label(time)}'), onDeleted: () {
            _focus = null;
            _refresh();
          }),
        ),
      if (_focus == null) Text(l.usageWholeRange),
      const SizedBox(height: 12),
      if (_loading)
        const LinearProgressIndicator()
      else if (_error)
        TextButton(onPressed: _refresh, child: Text('${l.serviceFailed} · ${l.retry}'))
      else if (!recorded) ...[
        Text('${l.totalTraffic} · —'),
        Semantics(liveRegion: true, child: Text(l.usageNoRecord)),
      ] else
        Row(
        children: [
          SizedBox.square(
            dimension: 92,
            child: DonutChart(
              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : commonDuration,
              data: [
                DonutChartData(value: proxy.toDouble(), color: colors.primary),
                DonutChartData(value: direct.toDouble(), color: colors.tertiary),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text([
                '${l.totalTraffic} · ${total.traffic.show}',
                '${l.upload} · ${up.traffic.show}',
                '${l.download} · ${down.traffic.show}',
                '${l.usageProxy} · ${proxy.traffic.show} · ${percent(proxy)}',
                '${l.direct} · ${direct.traffic.show} · ${percent(direct)}',
              ].join('\n')),
            ),
          ),
        ],
      ),
      const Divider(height: 32),
      Text(l.usageRanking, style: context.textTheme.titleMedium),
      if (data['details'] == true) Text(l.usageApproximate),
      Wrap(spacing: 8, children: [
        for (final entry in dimensions.entries)
          ChoiceChip(
            label: Text(entry.value),
            selected: _dimension == entry.key,
            onSelected: (_) {
              _dimension = entry.key;
              _refresh();
            },
          ),
      ]),
      if (ready && recorded) ...[
        if (data['details'] == false)
          Text(l.usageDisabled)
        else if (data['captured'] != true)
          Text(l.usageMissing),
        for (final row in data['leaders'] as List)
          rank(row['name'] as String, row['bytes'] as int),
        if (data['other'] case final int value when value > 0) rank(l.other, value),
        if (data['unknown'] case final int value when value > 0) rank(l.usageUnassigned, value),
      ],
      const Divider(),
      SwitchListTile(
        title: Text(l.usageDetails),
        subtitle: Text(_target),
        value: data['details'] == true,
        onChanged: (v) => _save(details: v),
      ),
      ListTile(
        title: Text(l.usageRetention),
        subtitle: Text(l.usageExtraHours),
        trailing: DropdownButton<int>(
          value: days,
          items: [
            for (final d in {1, 7, 14, 31, days})
              DropdownMenuItem(value: d, child: Text('$d')),
          ],
          onChanged: (v) => _save(days: v),
        ),
      ),
      TextButton(onPressed: () => _save(clear: true), child: Text(l.clearData)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final labels = [l.usageToday, l.usageWeek, l.usageMonth, l.custom];
    return SelectionArea(
      child: IgnorePointer(
        ignoring: _saving,
        child: Padding(
          padding: EdgeInsets.only(top: widget.padding.top),
          child: ListView(
            padding: widget.padding.copyWith(top: 0),
            children: [
            Text(_target, style: context.textTheme.titleSmall),
            Wrap(spacing: 8, children: [
              for (var i = 0; i < labels.length; i++)
                ChoiceChip(
                  label: Text(labels[i]),
                  selected: _range == i,
                  onSelected: (_) {
                    if (i == 3) {
                      _choose();
                    } else {
                      _preset(i);
                    }
                  },
                ),
              TextButton(onPressed: _refresh, child: Text(l.update)),
            ]),
            if (_data case final data?)
              ..._snapshot(data)
            else if (_error)
              TextButton(onPressed: _refresh, child: Text('${l.serviceFailed} · ${l.retry}'))
            else
              const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
    );
  }
}
