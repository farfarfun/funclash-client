import 'package:funclash_controller/common/cidr.dart' as controller;

import 'rust_runtime.dart';

export 'package:funclash_controller/common/cidr.dart' show isCidr;

Future<List<String>> subtractCidrsTask(
  List<String> include,
  List<String> exclude, {
  bool wholeWhenEmpty = false,
}) => controller.subtractCidrsTask(
  include,
  exclude,
  wholeWhenEmpty: wholeWhenEmpty,
  invoke: invokeApi,
);
