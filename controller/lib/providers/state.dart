import 'dart:collection';
import 'dart:math';
import 'dart:typed_data';

import 'package:funclash_controller/common/api_worker_native.dart'
    if (dart.library.js_interop) 'package:funclash_controller/common/api_worker_web.dart';
import 'package:funclash_controller/common/node_favorites.dart';
import 'package:funclash_controller/remote/device.dart' show panelCoreClient;
import 'package:collection/collection.dart';
import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/database/database.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'app.dart';
import 'config.dart';
import 'core.dart';
import 'database.dart';

part 'generated/state.g.dart';
part 'state/proxies.dart';
part 'state/navigation.dart';
part 'state/system.dart';
part 'state/theme.dart';
part 'state/profile.dart';
part 'state/custom.dart';
