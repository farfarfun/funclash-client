import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import 'api_call.dart';

Future<Map<String, dynamic>> fetchQuality(
  ApiCall invoke,
  Dio dio,
  String ip,
  CancelToken cancelToken,
  Duration timeout,
  Duration hedge,
) async {
  final events = StreamController<Map<String, Object?>>();
  Timer? timer;
  Object? state;

  void send(Map<String, Object?> event) {
    if (!events.isClosed) events.add(event);
  }

  Future<void> fetch(String source, String url) async {
    try {
      final response = await dio
          .get<String>(
            url,
            cancelToken: cancelToken,
            options: Options(
              responseType: ResponseType.plain,
              validateStatus: (_) => true,
            ),
          )
          .timeout(timeout);
      send({
        'source': source,
        'status': response.statusCode,
        'body': response.data,
      });
    } catch (error) {
      final timedOut = switch (error) {
        TimeoutException() => true,
        DioException(
          type: DioExceptionType.connectionTimeout ||
              DioExceptionType.sendTimeout ||
              DioExceptionType.receiveTimeout,
        ) => true,
        _ => false,
      };
      send({'source': source, 'timeout': timedOut});
    }
  }

  unawaited(cancelToken.whenCancel.then((error) {
    if (!events.isClosed) events.addError(error);
  }));
  try {
    send(const {});
    await for (final event in events.stream) {
      if (cancelToken.isCancelled) throw cancelToken.cancelError!;
      final result = jsonDecode(await invoke(jsonEncode({
        'op': 'quality',
        'ip': ip,
        if (state != null) 'state': state,
        'event': event,
      }))) as Map<String, dynamic>;
      if (cancelToken.isCancelled) throw cancelToken.cancelError!;
      state = result['state'];
      if (state == null) return result;
      if (result['start'] case final List requests) {
        timer?.cancel();
        for (final item in requests.cast<Map<String, dynamic>>()) {
          unawaited(fetch(item['source'] as String, item['url'] as String));
        }
        if (result['hedge'] case final int wave) {
          timer = Timer(hedge, () => send({'hedge': wave}));
        }
      }
    }
    throw StateError('IP quality request ended without a result');
  } finally {
    timer?.cancel();
    unawaited(events.close());
    cancelToken.cancel();
  }
}
