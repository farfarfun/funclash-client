import 'package:flutter/foundation.dart' show mapEquals;

class ProxySnapshot {
  Map<String, dynamic>? _data;
  int _generation = 0;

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
      final original = base['proxies'] as Map<String, dynamic>;
      Map<String, dynamic>? nodes;
      for (final name in base['all'] as List) {
        final node = original[name] as Map<String, dynamic>;
        if (node['now'] != picks[name]) {
          nodes ??= Map<String, dynamic>.of(original);
          nodes[name] = {...node, 'now': picks[name]};
        }
      }
      final token = response['selectionRevision'];
      next = nodes == null && token == selection
          ? base
          : {...base, 'proxies': nodes ?? original, 'selectionRevision': token};
    }
    if (generation == _generation) {
      _data = next['revision'] is String ? next : null;
    }
    return next;
  }
}

final class GroupCache<T> {
  final _entries = Expando<({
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
  }) async {
    final previous = _entries[data];
    if (previous != null &&
        previous.sort == sort &&
        identical(previous.delays, delays) &&
        previous.url == url &&
        mapEquals(previous.selected, selected)) {
      return previous.groups;
    }
    final groups = build();
    _entries[data] = (
      sort: sort,
      delays: delays,
      url: url,
      selected: Map<String, String>.of(selected),
      groups: groups,
    );
    try {
      return await groups;
    } catch (_) {
      if (identical(_entries[data]?.groups, groups)) _entries[data] = null;
      rethrow;
    }
  }
}
