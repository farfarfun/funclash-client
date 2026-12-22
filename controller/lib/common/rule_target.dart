String? resolveMatchTarget(String? override, List<String> rules) {
  final explicit = override?.trim();
  if (explicit != null && explicit.isNotEmpty) return explicit;
  for (final line in rules.reversed) {
    final comma = line.indexOf(',');
    if (comma < 0 || line.substring(0, comma).trim().toUpperCase() != 'MATCH') {
      continue;
    }
    final end = line.indexOf(',', comma + 1);
    final name = line.substring(comma + 1, end < 0 ? null : end).trim();
    if (name.isNotEmpty) return name;
  }
  return null;
}

List<String> mergeProfileRules<T>({
  required List<T> custom,
  required Object? original,
  required List<T> added,
  required String? override,
  required bool Function(T) placeholder,
  required String Function(T, String?) render,
}) {
  if (custom.isNotEmpty) {
    return [for (final rule in custom) render(rule, null)];
  }
  final rules = List<String>.from((original ?? const []) as Iterable);
  if (added.isEmpty) return rules;
  late final target = resolveMatchTarget(override, rules);
  return [
    for (final rule in added) render(rule, placeholder(rule) ? target : null),
    ...rules,
  ];
}
