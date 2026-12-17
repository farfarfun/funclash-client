import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../remote/device.dart';
import '../remote/protocol.dart';
import 'chrome.dart';

enum _Order { original, name, delay }

List<String> _filter((List<String>, String, _Order, Map<String, int?>) input) {
  final (names, query, order, delays) = input;
  final text = query.trim().toLowerCase();
  final result = names
      .where((name) => name.toLowerCase().contains(text))
      .toList();
  if (order == _Order.name) result.sort();
  if (order == _Order.delay)
    result.sort((a, b) => (delays[a] ?? 999999).compareTo(delays[b] ?? 999999));
  return result;
}

class Nodes extends StatefulWidget {
  const Nodes({super.key, required this.device, required this.add});
  final Device device;
  final VoidCallback add;
  @override
  State<Nodes> createState() => _NodesState();
}

class _NodesState extends State<Nodes> {
  final _scroll = ScrollController();
  String _query = '';
  bool _search = false;
  _Order _order = _Order.original;
  List<String>? _filtered;
  int _revision = 0;
  Device get device => widget.device;

  @override
  void didUpdateWidget(Nodes old) {
    super.didUpdateWidget(old);
    if (_source != device.selector?.names) {
      _filtered = null;
      _apply();
    }
  }

  List<String>? _source;
  Future<void> _apply() async {
    final revision = ++_revision;
    final names = _source = device.selector?.names;
    if (names == null || (_query.isEmpty && _order == _Order.original)) {
      if (_filtered != null) setState(() => _filtered = null);
      return;
    }
    final filtered = await compute(_filter, (
      names,
      _query,
      _order,
      Map<String, int?>.of(device.delays),
    ));
    if (mounted && revision == _revision) setState(() => _filtered = filtered);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = Strings.of(context)!;
    final c = Theme.of(context).colorScheme;
    final state = device.status!;
    final selector = device.selector;
    final names = _filtered ?? selector?.names ?? const <String>[];
    final columns =
        ((MediaQuery.sizeOf(context).width < 700
                    ? MediaQuery.sizeOf(context).width
                    : MediaQuery.sizeOf(context).width - 220) /
                196)
            .floor()
            .clamp(2, 8);
    final extent = 84.0 * MediaQuery.textScalerOf(context).scale(14) / 14;
    return PanelPage(
      title: l.proxies,
      actions: [
        IconButton(
          tooltip: l.search,
          icon: GlyphIcon(_search ? AppGlyphs.close : AppGlyphs.search),
          onPressed: () {
            setState(() => _search = !_search);
            if (!_search) {
              _query = '';
              _apply();
            }
          },
        ),
        IconButton(
          tooltip: l.locate,
          icon: const GlyphIcon(AppGlyphs.center),
          onPressed: () {
            final index = names.indexOf(selector?.current ?? '');
            if (index >= 0 && _scroll.hasClients)
              _scroll.animateTo(
                ((index ~/ columns) * (extent + 10))
                    .clamp(0, _scroll.position.maxScrollExtent)
                    .toDouble(),
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOut,
              );
          },
        ),
        IconButton(
          tooltip: l.sort,
          icon: const GlyphIcon(AppGlyphs.ellipsis),
          onPressed: () async {
            final order = await choose(context, l.sort, {
              _Order.original: l.defaultOrder,
              _Order.name: l.byName,
              _Order.delay: l.byDelay,
            });
            if (!mounted || order == null) return;
            _order = order;
            await _apply();
          },
        ),
      ],
      floating: names.isEmpty
          ? null
          : ActionButton(
              device.probing ? l.connecting : l.delay,
              AppGlyphs.delay,
              device.probing
                  ? null
                  : () async {
                      await device.probe(names);
                      if (mounted && _order == _Order.delay) await _apply();
                    },
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_search)
            TextField(
              autofocus: true,
              onChanged: (v) {
                _query = v;
                _apply();
              },
              decoration: InputDecoration(
                hintText: l.search,
                prefixIcon: const GlyphIcon(AppGlyphs.search),
              ),
            ),
          if (state.active != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 16, bottom: 16),
                child: Column(
                  children: [
                    Text(
                      state.group,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: c.primary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: 36,
                      height: 3,
                      child: Material(color: c.primary, shape: AppShape.pill),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: state.active == null
                ? Center(
                    child: ActionButton(l.addConfig, AppGlyphs.add, widget.add),
                  )
                : state.mode == Routing.direct
                ? Center(child: Text(l.selectNode))
                : device.nodesUnavailable
                ? Center(
                    child: TextButton(
                      onPressed: device.loadNodes,
                      child: Text(l.retry),
                    ),
                  )
                : selector == null
                ? const Center(child: CircularProgressIndicator())
                : names.isEmpty
                ? Center(child: Text(l.noResults))
                : GridView.builder(
                    controller: _scroll,
                    itemCount: names.length,
                    padding: const EdgeInsets.only(bottom: 90),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisExtent: extent,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                    ),
                    itemBuilder: (_, i) {
                      final name = names[i];
                      final selected = name == selector.current;
                      final latency = device.delays[name];
                      final shade = latency == null || latency > 500
                          ? c.error
                          : latency > 200
                          ? const Color(0xffa76a12)
                          : Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xffbadb91)
                          : const Color(0xff486f22);
                      return TileSurface(
                        selected: selected,
                        onTap: device.busy
                            ? null
                            : () => device.run(
                                Command.choose(
                                  state.active!,
                                  state.group,
                                  name,
                                ),
                              ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (selected)
                                    GlyphIcon(
                                      AppGlyphs.check,
                                      size: 15,
                                      color: c.primary,
                                    ),
                                ],
                              ),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      selector.types[name] ?? '',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: c.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                  if (device.delays.containsKey(name))
                                    Material(
                                      shape: AppShape.pill,
                                      color: shade.withValues(alpha: 0.12),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        child: Text(
                                          latency == null ? '—' : '$latency ms',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: shade,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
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
