import 'dart:async';

import 'package:flutter/material.dart';

import '../remote/device.dart';
import '../remote/protocol.dart';
import 'chrome.dart';

class Activity extends StatefulWidget {
  const Activity({super.key, required this.device, required this.initial});
  final Device device;
  final String initial;
  @override
  State<Activity> createState() => _ActivityState();
}

class _ActivityState extends State<Activity> {
  late String _tab;
  Timer? _timer;
  List<Json> _rows = [];
  bool _failed = false;
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _tab = widget.initial;
    _load();
  }

  Future<void> _load() async {
    _timer?.cancel();
    final token = ++_version;
    try {
      final rows = await widget.device.activity(_tab);
      if (!mounted || token != _version) return;
      setState(() {
        _rows = rows;
        _failed = false;
      });
    } catch (_) {
      if (!mounted || token != _version) return;
      setState(() => _failed = true);
    }
    if (!_failed) _timer = Timer(const Duration(seconds: 2), _load);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = Strings.of(context)!;
    final c = Theme.of(context).colorScheme;
    final tabs = {'live': l.connections, 'requests': l.requests, 'dns': l.dns};
    return PanelPage(
      title: l.connections,
      actions: [
        IconButton(
          onPressed: _load,
          tooltip: l.refresh,
          icon: const GlyphIcon(AppGlyphs.refresh),
        ),
      ],
      child: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final tab in tabs.entries)
                  TextButton(
                    style: TextButton.styleFrom(
                      backgroundColor: tab.key == _tab
                          ? c.primaryContainer
                          : null,
                    ),
                    onPressed: () {
                      setState(() {
                        _tab = tab.key;
                        _rows = [];
                      });
                      _load();
                    },
                    child: Text(tab.value),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _failed
                ? Center(
                    child: TextButton(onPressed: _load, child: Text(l.retry)),
                  )
                : _rows.isEmpty
                ? Center(child: Text(l.noActivity))
                : ListView.builder(
                    itemCount: _rows.length,
                    itemBuilder: (_, i) {
                      final row = _rows[i];
                      return ListTile(
                        shape: AppShape.control,
                        leading: GlyphIcon(
                          _tab == 'dns' ? AppGlyphs.dns : AppGlyphs.proxies,
                        ),
                        title: Text(
                          [
                            row['host'],
                            if (row['port'] != null) row['port'],
                          ].join(':'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          [row['type'], row['route']].nonNulls.join(' · '),
                        ),
                        trailing: Text(
                          row['delay'] != null
                              ? '${row['delay']} ms'
                              : row['up'] == null
                              ? ''
                              : '↑ ${bytes(row['up'] as int)}\n↓ ${bytes(row['down'] as int)}',
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
