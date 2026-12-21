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
    final response = await send({
      'compact': true,
      if (revision is String) 'revision': revision,
    });
    if (response == null) return null;
    var next = response;
    if (response['selections'] case final Map picks) {
      if (base == null || revision is! String || response['revision'] != revision) {
        throw const FormatException('Stale proxy snapshot');
      }
      final nodes = Map<String, dynamic>.of(base['proxies'] as Map<String, dynamic>);
      for (final name in base['all'] as List) {
        final node = nodes[name] as Map<String, dynamic>;
        if (node['now'] != picks[name]) {
          nodes[name] = {...node, 'now': picks[name]};
        }
      }
      next = {...base, 'proxies': nodes};
    }
    if (generation == _generation) {
      _data = next['revision'] is String ? next : null;
    }
    return next;
  }
}
