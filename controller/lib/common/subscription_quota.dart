const _maxExpiry = 8640000000000;
const _maxCount = 9007199254740991;

DateTime? subscriptionExpiry(int seconds) => seconds > 0 && seconds <= _maxExpiry
    ? DateTime.fromMillisecondsSinceEpoch(seconds * 1000)
    : null;

Map<String, int> parseSubscriptionQuota(String? header) {
  final counts = <String, int>{};
  if (header == null) return counts;
  for (final field in header.split(';')) {
    final separator = field.indexOf('=');
    if (separator < 1) continue;
    final key = field.substring(0, separator).trim().toLowerCase();
    if (!const {'upload', 'download', 'total', 'expire'}.contains(key)) continue;
    final value = double.tryParse(field.substring(separator + 1).trim());
    final limit = key == 'expire' ? _maxExpiry : _maxCount;
    if (value != null && value >= 0 && value <= limit) {
      counts[key] = value.truncate();
    }
  }
  return counts;
}
