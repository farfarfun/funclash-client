import 'package:collection/collection.dart' show CombinedMapView;
import 'package:flutter/foundation.dart' show mapEquals;

class ProxySnapshot {
  Map<String, dynamic>? _data;
  int _generation = 0;
  final _topologies = Expando<Map<String, dynamic>>();
  static final _roots = Expando<Object>();

  T decode<T extends Object>(Map<String, dynamic> data, T Function(Map<String, dynamic>) parse) {
    final decoded = parse(data);
    _roots[decoded] = _topologies[data] ?? data;
    return decoded;
  }

  void clear() {
    _generation++;
    _data = null;
  }

  Future<Map<String, dynamic>?> fetch(
    Future<Map<String, dynamic>?> Function(Map<String, dynamic>) send,
  ) async {
    final generation = ++_generation;
    final base = _data;
    final revision = base?['revision'];
    final selection = base?['selectionRevision'];
    final response = await send({
      'compact': true,
      if (revision is String) 'revision': revision,
      if (selection is String) 'selectionRevision': selection,
    });
    if (response == null) return null;
    if (response['unchanged'] == true) {
      if (selection is! String || response['selectionRevision'] != selection ||
          response['revision'] != revision) {
        throw const FormatException('Stale proxy snapshot');
      }
      return base;
    }
    var next = response;
    if (response['selections'] case final Map picks) {
      if (base == null || revision is! String || response['revision'] != revision) {
        throw const FormatException('Stale proxy snapshot');
      }
      final root = _topologies[base] ?? base;
      final original = root['proxies'] as Map<String, dynamic>;
      final current = base['proxies'] as Map<String, dynamic>;
      final changes = <String, dynamic>{};
      var changed = false;
      for (final name in base['all'] as List) {
        final node = original[name] as Map<String, dynamic>;
        final pick = picks[name] as String?;
        if (current[name]['now'] != pick) changed = true;
        final status = (response['smart'] as Map?)?[name];
        if (node['now'] != pick || status != null) {
          changes[name as String] = {
            ...node, 'now': pick, if (status != null) 'smart': status,
          };
        }
      }
      final token = response['selectionRevision'];
      next = !changed && token == selection
          ? base
          : {
              ...base,
              'proxies': changes.isEmpty
                  ? original
                  : CombinedMapView<String, dynamic>([changes, original]),
              'selectionRevision': token,
            };
      if (!identical(next, root)) _topologies[next] = root;
    }
    if (generation == _generation) {
      _data = next['revision'] is String ? next : null;
    }
    return next;
  }
}

final class GroupCache<T> {
  final _entries = Expando<({
    Object data,
    Object sort,
    Object? delays,
    String url,
    Map<String, String> selected,
    Future<T> groups,
  })>();

  Future<T> resolve({
    required Object data,
    required Object sort,
    required Object? delays,
    required String url,
    required Map<String, String> selected,
    required Future<T> Function() build,
    T Function(T)? patch,
  }) async {
    final key = patch == null ? data : ProxySnapshot._roots[data] ?? data;
    final previous = _entries[key];
    final Future<T> groups;
    if (previous != null &&
        previous.sort == sort &&
        identical(previous.delays, delays) &&
        previous.url == url &&
        mapEquals(previous.selected, selected)) {
      if (identical(previous.data, data)) return previous.groups;
      groups = previous.groups.then(patch!);
    } else {
      groups = build();
    }
    _entries[key] = (
      data: data,
      sort: sort,
      delays: delays,
      url: url,
      selected: Map<String, String>.of(selected),
      groups: groups,
    );
    try {
      return await groups;
    } catch (_) {
      if (identical(_entries[key]?.groups, groups)) _entries[key] = null;
      rethrow;
    }
  }
}

final class SelectionIndex {
  final _nested = <int, List<int>>{};

  SelectionIndex(List<({String name, Iterable<String> members})> groups) {
    final names = groups.map((group) => group.name).toSet();
    for (final (index, group) in groups.indexed) {
      for (final (slot, name) in group.members.indexed) {
        if (names.contains(name)) (_nested[index] ??= []).add(slot);
      }
    }
  }

  List<G> select<G, P>({
    required List<G> groups,
    required Map<String, dynamic> nodes,
    required String Function(G) name,
    required String? Function(G) selected,
    required List<P> Function(G) members,
    required String Function(P) memberName,
    required P Function(P, String?) updateMember,
    required G Function(G, String?, List<P>?) updateGroup,
    bool Function(G, Map<String, dynamic>)? changedStatus,
  }) {
    final changed = <String, String?>{};
    for (final group in groups) {
      final key = name(group);
      final now = nodes[key]['now'] as String?;
      if (now != selected(group) ||
          changedStatus?.call(group, nodes[key] as Map<String, dynamic>) == true) {
        changed[key] = now;
      }
    }
    if (changed.isEmpty) return groups;
    final next = List.of(groups);
    for (final (index, group) in groups.indexed) {
      List<P>? updated;
      for (final slot in _nested[index] ?? const <int>[]) {
        final original = members(group);
        final member = original[slot];
        final key = memberName(member);
        if (!changed.containsKey(key)) continue;
        updated ??= List.of(original);
        updated[slot] = updateMember(member, changed[key]);
      }
      final key = name(group);
      if (updated != null || changed.containsKey(key)) {
        next[index] = updateGroup(group, nodes[key]['now'] as String?, updated);
      }
    }
    return next;
  }
}
