import 'dart:async';

import 'package:funclash_controller/common/api_worker_native.dart'
    if (dart.library.js_interop) 'package:funclash_controller/common/api_worker_web.dart';
import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/core/core.dart';
import 'package:funclash_controller/core/interface.dart' show TrafficSnapshot;
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/providers/providers.dart';
import 'package:funclash_controller/remote/device.dart';
import 'package:funclash_controller/state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:url_launcher/url_launcher.dart';

part 'actions/common.dart';
part 'actions/setup.dart';
part 'actions/core.dart';
part 'actions/system.dart';
part 'actions/theme.dart';
part 'actions/proxies.dart';
part 'actions/profiles.dart';
part 'generated/action.g.dart';
