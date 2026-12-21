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
