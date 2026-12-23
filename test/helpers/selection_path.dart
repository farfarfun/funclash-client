typedef Selection = ({String name, String? testUrl});

class SelectionPath {
  SelectionPath(this.next);

  final Selection? Function(String) next;
  final _resolved = <String, Selection>{};

  Selection resolve(String name) {
    final cached = _resolved[name];
    if (cached != null) return cached;
    final first = next(name);
    if (first == null) return (name: name, testUrl: null);
    Selection step = first;
    final path = {name};
    while (true) {
      final child = step.name;
      final known = _resolved[child];
      if (known != null) {
        step = known;
        break;
      }
      if (path.contains(child)) {
        for (final group in path) {
          _resolved[group] = (name: group, testUrl: null);
        }
        return _resolved[name]!;
      }
      final following = next(child);
      if (following == null) break;
      path.add(child);
      step = following;
    }
    for (final group in path) {
      _resolved[group] = step;
    }
    return step;
  }
}
