import 'dart:async';

import 'package:dio/dio.dart';
import 'package:funclash/common/common.dart';
import 'package:funclash/common/ip_quality.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/ip_quality.g.dart';

Duration? _noRetry(int retryCount, Object error) => null;

@Riverpod(keepAlive: true)
Duration? ipQualityFailureCooldown(Ref ref) => null;

@Riverpod(retry: _noRetry)
Future<IpQuality> ipQuality(Ref ref, String ip) async {
  final cancelToken = CancelToken();
  ref.onDispose(cancelToken.cancel);
  try {
    final quality = await lookupIpQuality(
      request.dio,
      ip,
      cancelToken: cancelToken,
    );
    ref.keepAlive();
    return quality.copyWith(checkedAt: DateTime.now());
  } on IpQualityLookupException catch (error) {
    if (!ref.mounted) {
      rethrow;
    }
    commonPrint.log(
      'ip quality lookup failed: '
      '${error.failures.map((f) => '${f.source.label} ${f.status.name}').join(', ')}',
      logLevel: LogLevel.warning,
    );
    final link = ref.keepAlive();
    final timer = Timer(
      ref.read(ipQualityFailureCooldownProvider) ?? error.retryAfter,
      link.close,
    );
    ref.onDispose(timer.cancel);
    rethrow;
  }
}
