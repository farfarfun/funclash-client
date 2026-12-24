import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_worker_native.dart'
    if (dart.library.js_interop) 'api_worker_web.dart';

const _maxExpiry = 8640000000000;

DateTime? subscriptionExpiry(int seconds) => seconds > 0 && seconds <= _maxExpiry
    ? DateTime.fromMillisecondsSinceEpoch(seconds * 1000)
    : null;

typedef QuotaEstimate = ({DateTime start, DateTime at, DateTime estimate, int delta});

QuotaEstimate? quotaEstimate(Map<String, int>? sample, int used, DateTime now) {
  if (sample == null) return null;
  final at = subscriptionExpiry(sample['at'] ?? 0);
  final start = subscriptionExpiry(sample['baseAt'] ?? 0);
  final until = subscriptionExpiry(sample['until'] ?? 0);
  final estimate = subscriptionExpiry(sample['estimate'] ?? 0);
  final base = sample['baseUsed'];
  if (at == null || start == null || until == null || estimate == null ||
      base == null || base < 0 || used <= base || at.isAfter(now) ||
      !start.isBefore(at) || !now.isBefore(until) || until.isAfter(estimate)) {
    return null;
  }
  return (start: start, at: at, estimate: estimate, delta: used - base);
}

final subscriptionNotice = FutureProvider.autoDispose
    .family<String, ({DateTime? expires, double? usage})>((ref, input) async {
  final result = jsonDecode(await invokeApi(jsonEncode({
    'op': 'update',
    'action': 'notice',
    'now': DateTime.now().millisecondsSinceEpoch,
    'expires': input.expires?.millisecondsSinceEpoch,
    'usage': input.usage,
  }))) as Map;
  if (ref.mounted && result['next'] is int) {
    final delay = (result['next'] as int) - DateTime.now().millisecondsSinceEpoch;
    // Browser timers use a signed 32-bit delay.
    final timer = Timer(
      Duration(milliseconds: delay.clamp(0, 0x7fffffff).toInt()),
      ref.invalidateSelf,
    );
    ref.onDispose(timer.cancel);
  }
  return result['notice'] as String;
});
