List<(String, String)> connectionTimeline(
  Map<String, int> timings,
  String? failure, {
  required String tls,
  required String firstByte,
  required String failed,
  required String dial,
}) {
  final stages = {'dns': 'DNS', 'tcp': 'TCP', 'tls': tls, 'firstByte': firstByte};
  return [
    for (final stage in stages.entries)
      if (timings[stage.key] case final int us when us >= 0)
        (stage.value, '${(us / 1000).toStringAsFixed(3)} ms'),
    if (failure != null && (failure == 'dial' || stages.containsKey(failure)))
      (failed, stages[failure] ?? dial),
  ];
}
