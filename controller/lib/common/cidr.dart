import 'package:funclash_controller/common/ip_address.dart';

import 'api_call.dart';
import 'api_worker_native.dart'
    if (dart.library.js_interop) 'api_worker_web.dart';
import 'task.dart' show decodeJSONTask, encodeJSONTask;

Future<List<String>> subtractCidrsTask(
  List<String> include,
  List<String> exclude, {
  bool wholeWhenEmpty = false,
  ApiCall? invoke,
}) async {
  final request = await encodeJSONTask({
    'op': 'cidr',
    'include': include,
    'exclude': exclude,
    'whole': wholeWhenEmpty,
  });
  final result = await (invoke ?? invokeApi)(request);
  return (await decodeJSONTask<List>(result)).cast<String>();
}

final _decimal = RegExp(r'^(0|[1-9][0-9]{0,2})$');

/// A single invalid prefix can invalidate the whole profile.
bool isCidr(String value) {
  final slash = value.lastIndexOf('/');
  if (slash < 0) {
    return false;
  }
  final prefix = value.substring(slash + 1);
  if (!_decimal.hasMatch(prefix)) {
    return false;
  }
  final address = parseIpAddress(value.substring(0, slash));
  if (address == null) {
    return false;
  }
  return int.parse(prefix) <= address.length * 8;
}
