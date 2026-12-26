import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:funclash_controller/models/common.dart';
import 'package:material_ui/material_ui.dart';

import 'donut_chart.dart';

typedef _Map = Map<String, dynamic>;

List<int> trafficBounds(DateTime start, DateTime end) {
  DateTime day(DateTime at, [int delta = 0]) =>
      DateTime(at.year, at.month, at.day + delta);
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

String trafficTimeLabel(
  String label,
  Duration offset, {
  required Duration before,
  required Duration after,
}) {
  if (before <= offset && offset <= after) return label;
  final minutes = offset.inMinutes.abs();
  final hour = (minutes ~/ 60).toString().padLeft(2, '0');
  final minute = (minutes % 60).toString().padLeft(2, '0');
  return '$label UTC${offset.isNegative ? '-' : '+'}$hour:$minute';
}

class TrafficStatistics extends StatefulWidget {
  const TrafficStatistics({
    super.key,
    this.device,
    this.now,
    required this.read,
    required this.configure,
    required this.padding,
  });

  final Future<Map<String, dynamic>> Function(Map<String, dynamic>) read;
  final Future<bool> Function(Map<String, dynamic>) configure;
  final EdgeInsets padding;
  final String? device;
  final DateTime Function()? now;

  @override
  State<TrafficStatistics> createState() => _TrafficStatisticsState();
}

class _TrafficStatisticsState extends State<TrafficStatistics> {
  final _trendScroll = ScrollController();
  int _revision = 0;
  bool _loading = false;

  int _range = 0;
  int? _focus;
  String _dimension = 'app';
  List<int> _edges = const [];
  _Map? _data;
  bool _error = false;
  bool _saving = false;
  bool _saveFailed = false;

  String get _target {
    final l = context.appLocalizations;
    return widget.device == null
        ? l.hostLocal
        : '${l.remote} · ${widget.device}';
  }

  @override
  void dispose() {
    _trendScroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _preset(0);
  }

  void _preset(int index) {
    _range = index;
    _focus = null;
    _refresh(reset: true);
  }

  Future<void> _choose() async {
    final now = widget.now?.call() ?? DateTime.now();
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

  bool _updateRange() {
    if (_range == 3) return false;
    final now = widget.now?.call() ?? DateTime.now();
    final first = switch (_range) {
      1 => DateTime(now.year, now.month, now.day - 6),
      2 => DateTime(now.year, now.month),
      _ => now,
    };
    final edges = trafficBounds(first, now);
    if (intListEquality.equals(edges, _edges)) return false;
    if (_focus case final time?) {
      final old = _edges.indexOf(time);
      final next = edges.indexOf(time);
      if (old < 0 ||
          old + 1 >= _edges.length ||
          next < 0 ||
          next + 1 >= edges.length ||
          _edges[old + 1] != edges[next + 1]) {
        _focus = null;
      }
    }
    _edges = edges;
    return true;
  }

  _Map get _query => {
    'bounds': _edges,
    'dimension': _dimension,
    'focus': _focus,
  };

  Future<void> _refresh({bool reset = false}) async {
    final revision = ++_revision;
    final changed = _updateRange() || reset;
    if (changed && _trendScroll.hasClients) _trendScroll.jumpTo(0);
    setState(() {
      if (changed) _data = null;
      _loading = true;
      _error = false;
      _saveFailed = false;
    });
    try {
      final result = await widget.read(_query);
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

  bool get _current => !_loading && !_error && !_saveFailed;
  bool get _ready => !_saving && _current;

  Future<void> _save({bool? details, int? days, bool clear = false}) async {
    final data = _data;
    if (data == null || !_ready) return;
    if (days != null && days == data['days']) return;
    final l = context.appLocalizations;
    final damaged = data['settingsError'] == true;
    final shorten = days != null && days < (data['days'] as int);
    if (clear || details == false || shorten || damaged) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            clear
                ? l.usageClear
                : details == false
                ? l.usageForget
                : days != null
                ? l.usageRetention
                : l.usageDetails,
          ),
          content: Text(
            [
              _target,
              if (clear) l.usageClearScope,
              if (!clear && damaged) l.usageSettingsDamaged,
              if (shorten) '${data['days']} → $days · ${l.usageShorten}',
              if (details == false) l.usageTotalsKept,
            ].join('\n\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l.confirm),
            ),
          ],
        ),
      );
      if (!mounted || proceed != true || data != _data) return;
    }
    setState(() => _saving = true);
    try {
      final ok = await _configure(data, {
        'days': ?days,
        'details': ?details,
        if (clear) 'clear': true,
      });
      if (!mounted) return;
      await _refresh(reset: !ok || clear || details == false || days != null);
      if (!ok && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l.usageSettingsChanged)));
      }
    } catch (_) {
      if (mounted) setState(() => _saveFailed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool> _configure(_Map data, _Map changes) async {
    final expected = {
      'days': data['days'],
      'details': data['details'],
      if (data['settingsError'] == true) 'settingsError': true,
    };
    if (data['settingsPatch'] == true) {
      return widget.configure({'expected': expected, ...changes});
    }
    final current = await widget.read(_query);
    if (!mounted ||
        current['settingsPatch'] == true ||
        expected.entries.any((e) => current[e.key] != e.value)) {
      return false;
    }
    return widget.configure({...expected, 'clear': false, ...changes});
  }

  String _time(DateTime at) {
    const hour = Duration(hours: 1);
    return trafficTimeLabel(
      MaterialLocalizations.of(
        context,
      ).formatTimeOfDay(TimeOfDay.fromDateTime(at)),
      at.timeZoneOffset,
      before: at.subtract(hour).timeZoneOffset,
      after: at.add(hour).timeZoneOffset,
    );
  }

  String _label(int time) {
    final at = DateTime.fromMillisecondsSinceEpoch(time * 1000);
    return _edges[1] - _edges[0] <= 3600
        ? _time(at)
        : MaterialLocalizations.of(context).formatShortDate(at);
  }

  Widget _trend(List<dynamic> rows) {
    final peak = rows.fold<int>(
      0,
      (max, item) => item['total'] > max ? item['total'] as int : max,
    );
    final colors = context.colorScheme;
    return SizedBox(
      height: 108 + MediaQuery.textScalerOf(context).scale(20),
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
          void select() {
            _focus = selected ? null : time;
            _refresh();
          }

          return Semantics(
            button: true,
            selected: selected,
            excludeSemantics: true,
            label: '$label · $value',
            onTap: select,
            child: Tooltip(
              message: '$label · $value',
              child: InkWell(
                customBorder: AppShape.sm,
                onTap: select,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 52),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  decoration: selected
                      ? ShapeDecoration(
                          shape: AppShape.sm.copyWith(
                            side: BorderSide(color: colors.primary, width: 2),
                          ),
                          color: colors.primaryContainer,
                        )
                      : null,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    spacing: 6,
                    children: [
                      Container(
                        width: 24,
                        height: peak == 0 ? 2 : 2 + 86 * total / peak,
                        decoration: ShapeDecoration(
                          shape: AppShape.xs,
                          color: row['damaged'] == true
                              ? colors.error
                              : total == 0
                              ? colors.outline
                              : colors.primary,
                        ),
                      ),
                      Text(
                        row['recorded'] == false ? '$label —' : label,
                        style: context.textTheme.labelMedium?.copyWith(
                          color: selected
                              ? colors.onPrimaryContainer
                              : colors.onSurfaceVariant,
                        ),
                      ),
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

  String _date(int time) => MaterialLocalizations.of(
    context,
  ).formatShortDate(DateTime.fromMillisecondsSinceEpoch(time * 1000));

  String _percent(int bytes, int total) =>
      total == 0 ? '—' : '${(100 * bytes / total).toStringAsFixed(1)}%';

  Widget _overview(_Map data, bool recorded) {
    final l = context.appLocalizations;
    final colors = context.colorScheme;
    final text = context.textTheme;
    final up = data['up'] as int;
    final down = data['down'] as int;
    final direct = data['direct'] as int;
    final proxy = data['proxy'] as int;
    final total = up + down;
    final first = _date(_edges.first);
    final last = _date(_edges.last - 1);
    final range = switch (_focus) {
      final time? => first == last ? '$first · ${_label(time)}' : _label(time),
      null => first == last ? first : '$first – $last',
    };
    final visible = _current && recorded;
    Widget legend(String label, int bytes, Color color) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        DecoratedBox(
          decoration: ShapeDecoration(shape: AppShape.full, color: color),
          child: const SizedBox.square(dimension: 10),
        ),
        Flexible(
          child: Text(
            visible
                ? '$label  ${bytes.traffic.show} · ${_percent(bytes, total)}'
                : '$label  —',
          ),
        ),
      ],
    );
    return Material(
      shape: AppShape.xl,
      color: colors.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text('${l.totalTraffic} · $range', style: text.titleSmall),
            Semantics(
              liveRegion: true,
              child: Text(
                visible ? total.traffic.show : '—',
                style: text.headlineLarge?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (_loading)
              const SizedBox(
                height: 20,
                child: Center(child: LinearProgressIndicator()),
              )
            else if (_error)
              TextButton(
                onPressed: _refresh,
                child: Text('${l.serviceFailed} · ${l.retry}'),
              )
            else if (!recorded)
              Semantics(liveRegion: true, child: Text(l.usageNoRecord))
            else
              Wrap(
                spacing: 20,
                runSpacing: 4,
                children: [
                  for (final (icon, label, bytes) in [
                    (AppGlyphs.arrowUp, l.upload, up),
                    (AppGlyphs.arrowDown, l.download, down),
                  ])
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 4,
                      children: [
                        GlyphIcon(
                          icon,
                          size: 16,
                          color: colors.onSurfaceVariant,
                        ),
                        Flexible(
                          child: Text(
                            visible
                                ? '$label  ${bytes.traffic.show}'
                                : '$label  —',
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            const Divider(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox.square(
                  dimension: 64,
                  child: DonutChart(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : commonDuration,
                    data: [
                      DonutChartData(
                        value: visible ? proxy.toDouble() : 0,
                        color: colors.primary,
                      ),
                      DonutChartData(
                        value: visible ? direct.toDouble() : 0,
                        color: colors.tertiary,
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    legend(l.usageProxy, proxy, colors.primary),
                    legend(l.direct, direct, colors.tertiary),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _rank(String name, int bytes, int total) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          children: [
            Text(name, style: context.textTheme.titleSmall),
            Text('${bytes.traffic.show} · ${_percent(bytes, total)}'),
          ],
        ),
        ExcludeSemantics(
          child: LinearProgressIndicator(
            value: total == 0 ? 0 : (bytes / total).clamp(0.0, 1.0),
          ),
        ),
      ],
    ),
  );

  List<Widget> _snapshot(_Map data) {
    final l = context.appLocalizations;
    final colors = context.colorScheme;
    final heading = context.textTheme.titleMedium;
    final note = context.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final total = (data['up'] as int) + (data['down'] as int);
    final days = data['days'] as int;
    final rows = data['rows'] as List<dynamic>;
    final selected = rows.where(
      (row) => _focus == null || row['time'] == _focus,
    );
    final recorded = selected.any((row) => row['recorded'] != false);
    final first = data['first'] as int?;
    final last = data['last'] as int?;
    String stamp(int time) {
      final at = _time(DateTime.fromMillisecondsSinceEpoch(time * 1000));
      return _edges[1] - _edges[0] <= 3600 ? at : '${_date(time)} $at';
    }
    final dimensions = {
      'app': l.app,
      'domain': l.domain,
      'node': l.proxies,
      'group': l.proxyGroup,
    };
    return [
      if (data['settingsError'] == true)
        Text(l.usageSettingsDamaged, style: TextStyle(color: colors.error))
      else if (data['storageError'] == true)
        Text(l.usageStorageError, style: TextStyle(color: colors.error)),
      if (rows.any((row) => row['damaged'] == true))
        Text(l.usageDamaged, style: TextStyle(color: colors.error)),
      const SizedBox(height: 8),
      _overview(data, recorded),
      const SizedBox(height: 16),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text(l.usageTrend, style: heading),
          if (_focus case final time?)
            TextButton.icon(
              onPressed: () {
                _focus = null;
                _refresh();
              },
              icon: const GlyphIcon(AppGlyphs.close, size: 18),
              label: Text(
                '${l.selected} · ${_label(time)}',
                semanticsLabel: '${_label(time)} · ${l.usageWholeRange}',
              ),
            )
          else
            Text(l.usageWholeRange, style: note),
        ],
      ),
      Text(l.trafficHistoryNote, style: note),
      _trend(rows),
      if (first != null && last != null)
        Text(
          '${l.usageSamples} · ${stamp(first)} – ${stamp(last)}',
          style: note,
        ),
      const Divider(height: 32),
      Text(l.usageRanking, style: heading),
      if (data['details'] == true) ...[
        Text(l.usageApproximate, style: note),
        Wrap(
          spacing: 8,
          children: [
            for (final entry in dimensions.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: _dimension == entry.key,
                onSelected: (_) {
                  _dimension = entry.key;
                  _refresh();
                },
              ),
          ],
        ),
        if (_current && recorded) ...[
          if (data['captured'] != true) Text(l.usageMissing),
          for (final row in data['leaders'] as List)
            _rank(row['name'] as String, row['bytes'] as int, total),
          if (data['other'] case final int value when value > 0)
            _rank(l.other, value, total),
          if (data['unknown'] case final int value when value > 0)
            _rank(l.usageUnassigned, value, total),
        ],
      ] else
        Text(l.usageDisabled, style: note),
      const Divider(height: 32),
      Text(l.usageRecording, style: heading),
      if (_saving)
        Semantics(liveRegion: true, child: Text(l.usageSaving))
      else if (_saveFailed)
        Semantics(
          liveRegion: true,
          child: TextButton(
            onPressed: _refresh,
            child: Text(
              '${l.usageSaveFailed} · ${l.update}',
              style: TextStyle(color: colors.error),
            ),
          ),
        ),
      if (data['settingsError'] == true)
        TextButton(
          onPressed: _ready ? () => _save(details: false) : null,
          child: Text(l.usageSettingsRecover),
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(l.usageDetails),
        subtitle: Text(_target),
        value: data['details'] == true,
        onChanged: _ready ? (v) => _save(details: v) : null,
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(l.usageRetention),
        subtitle: Text(l.usageExtraHours),
        trailing: DropdownButton<int>(
          value: days,
          items: [
            for (final d in {1, 7, 14, 31, days})
              DropdownMenuItem(value: d, child: Text('$d')),
          ],
          onChanged: _ready ? (v) => _save(days: v) : null,
        ),
      ),
      const Divider(),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: _ready ? () => _save(clear: true) : null,
          style: TextButton.styleFrom(foregroundColor: colors.error),
          icon: const GlyphIcon(AppGlyphs.delete),
          label: Text(l.clearData),
        ),
      ),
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
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(_target, style: context.textTheme.titleSmall),
                  TextButton.icon(
                    onPressed: _refresh,
                    icon: const GlyphIcon(AppGlyphs.refresh, size: 18),
                    label: Text(l.update),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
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
                ],
              ),
              if (_data case final data?)
                ..._snapshot(data)
              else if (_error)
                TextButton(
                  onPressed: _refresh,
                  child: Text('${l.serviceFailed} · ${l.retry}'),
                )
              else
                const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
    );
  }
}
