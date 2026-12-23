import 'package:dio/dio.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/common/quality_transport.dart';

import 'api_worker_native.dart'
    if (dart.library.js_interop) 'api_worker_web.dart';

typedef IpQualityFailure = ({
  IpQualitySource source,
  IpQualitySourceStatus status,
});

class IpQualityLookupException implements Exception {
  const IpQualityLookupException(this.failures, {this.retryAfter = Duration.zero});

  final Duration retryAfter;

  final List<IpQualityFailure> failures;
}

Future<IpQuality> lookupIpQuality(
  Dio dio,
  String ip, {
  required CancelToken cancelToken,
  Duration timeout = const Duration(seconds: 8),
  Duration hedge = const Duration(seconds: 1),
}) async {
  final result = await fetchQuality(invokeApi, dio, ip, cancelToken, timeout, hedge);
  if (result['quality'] case final Map<String, dynamic> quality) {
    return IpQuality.fromJson(quality);
  }
  throw IpQualityLookupException([
    for (final item in (result['failures'] as List).cast<Map<String, dynamic>>())
      (
        source: IpQualitySource.values.byName(item['source'] as String),
        status: IpQualitySourceStatus.values.byName(item['status'] as String),
      ),
  ], retryAfter: Duration(seconds: result['retryAfterSeconds'] as int));
}
