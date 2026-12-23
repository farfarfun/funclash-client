import 'dart:async';
import 'dart:js_interop';

@JS('Worker')
extension type _Worker._(JSObject _) implements JSObject {
  external factory _Worker(String url);
  external set onmessage(JSFunction value);
  external set onerror(JSFunction value);
  external void postMessage(JSArray<JSAny?> message);
  external void terminate();
}

extension type _Reply._(JSObject _) implements JSObject {
  external JSArray<JSAny?> get data;
}

final _waiting = <int, Completer<String>>{};
int _sequence = 0;
_Worker? _worker;

void _stop(_Worker worker) {
  if (!identical(worker, _worker)) return;
  _worker = null;
  worker.terminate();
  for (final call in _waiting.values) {
    call.completeError(StateError('API worker unavailable'));
  }
  _waiting.clear();
}

_Worker _start() {
  final worker = _Worker('funclash-worker.js');
  worker.onmessage = ((JSObject event) {
    final data = _Reply._(event).data.toDart;
    final call = _waiting.remove((data[0] as JSNumber).toDartInt);
    if (call == null) return;
    final result = data[1];
    if (result.isA<JSString>()) {
      call.complete((result as JSString).toDart);
    } else {
      call.completeError(const FormatException('Invalid API response'));
    }
  }).toJS;
  worker.onerror = ((JSAny _) => _stop(worker)).toJS;
  return worker;
}

Future<String> invokeApi(String request) {
  final worker = _worker ??= _start();
  final id = ++_sequence;
  final call = Completer<String>();
  _waiting[id] = call;
  try {
    worker.postMessage(<JSAny?>[id.toJS, request.toJS].toJS);
  } catch (_) {
    _stop(worker);
  }
  return call.future.timeout(const Duration(seconds: 30), onTimeout: () {
    _stop(worker);
    throw TimeoutException('API worker timed out');
  });
}
