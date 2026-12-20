import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/common/tray.dart';
import 'package:funclash_controller/common/window.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/l10n/l10n.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/providers/providers.dart';
import 'package:funclash_controller/remote/device.dart';
import 'package:funclash_controller/state.dart';
import 'package:funclash_controller/views/navigation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_color_utilities/palettes/tonal_palette.dart';
import 'package:package_info_plus/package_info_plus.dart';

class Bootstrap {
  static Bootstrap? _instance;

  Bootstrap._internal();

  factory Bootstrap() {
    _instance ??= Bootstrap._internal();
    return _instance!;
  }

  Future<ProviderContainer> init(int version, {bool embedded = false}) async {
    devices = DeviceDirectory(embedded: embedded);
    globalState.appEnv = 'stable';
    windowPort = window;
    trayPort = appTray;
    navigationPort = navigation;
    return _initData(version, await _initDynamicColor());
  }

  Future<DynamicColorSeeds> _initDynamicColor() async {
    TonalPalette? primaryPalette;
    Color? accentColor;
    try {
      primaryPalette = await _getSystemPrimaryPalette();
    } catch (error) {
      commonPrint.log(
        'Failed to get core palette: $error',
        logLevel: LogLevel.warning,
      );
    }
    try {
      accentColor = await DynamicColorPlugin.getAccentColor();
    } catch (error) {
      commonPrint.log(
        'Failed to get accent color: $error',
        logLevel: LogLevel.warning,
      );
    }
    return (
      lightSeed: primaryPalette != null ? Color(primaryPalette.get(40)) : null,
      darkSeed: primaryPalette != null ? Color(primaryPalette.get(80)) : null,
      accentColor: accentColor ?? const Color(defaultPrimaryColor),
    );
  }

  Future<TonalPalette?> _getSystemPrimaryPalette() async {
    final raw = await DynamicColorPlugin.channel.invokeMethod<List<dynamic>>(
      DynamicColorPlugin.methodName,
    );
    if (raw == null || raw.length < TonalPalette.commonSize) {
      return null;
    }
    return TonalPalette.fromList(
      raw.sublist(0, TonalPalette.commonSize).cast<int>(),
    );
  }

  Future<ProviderContainer> _initData(
    int version,
    DynamicColorSeeds dynamicColor,
  ) async {
    globalState.packageInfo = await PackageInfo.fromPlatform();
    final settings = SharedPreferencesAsync();
    const key = 'funclash.controller.appearance';
    var config = Config.realFromJson(null);
    try {
      final saved = await settings.getString(key);
      if (saved != null) {
        final json = jsonDecode(saved) as Map<String, dynamic>;
        config = config.copyWith(
          themeProps: ThemeProps.safeFromJson(
            json['theme'] as Map<String, dynamic>?,
          ),
          appSettingProps: AppSettingProps.safeFromJson(
            json['layout'] as Map<String, dynamic>?,
          ),
          proxiesStyleProps: ProxiesStyleProps.fromJson(
            json['proxies'] as Map<String, dynamic>?,
          ),
        );
      }
    } catch (_) {
      commonPrint.log(
        'Controller preferences unavailable',
        logLevel: LogLevel.warning,
      );
    }
    if (!devices.embedded) {
      await AppLocalizations.load(
        getLocaleForString(config.appSettingProps.locale) ??
            WidgetsBinding.instance.platformDispatcher.locale,
      );
    }
    final appState = AppState(
      brightness: WidgetsBinding.instance.platformDispatcher.platformBrightness,
      version: version,
      viewSize: Size.zero,
      requests: FixedList(maxRequestsLength),
      logs: FixedList(maxLogsLength),
      traffics: FixedList(trafficSampleLength),
      totalTraffic: const Traffic(),
      systemUiOverlayStyle: const SystemUiOverlayStyle(),
    );
    final appStateOverrides = buildAppStateOverrides(appState);
    final configOverrides = buildConfigOverrides(config);
    final container = ProviderContainer(
      overrides: [...appStateOverrides, ...configOverrides],
    );
    globalState.container = container;
    final writes = SerialTaskScheduler();
    void save() {
      final value = jsonEncode({
        'theme': container.read(themeSettingProvider),
        'layout': container.read(appSettingProvider),
        'proxies': container.read(proxiesStyleSettingProvider),
      });
      unawaited(
        writes.run(() => settings.setString(key, value)).catchError((Object _) {
          commonPrint.log(
            'Cannot save controller preferences',
            logLevel: LogLevel.warning,
          );
        }),
      );
    }

    container.listen(themeSettingProvider, (_, _) => save());
    container.listen(appSettingProvider, (_, _) => save());
    container.listen(proxiesStyleSettingProvider, (_, _) => save());
    container
        .read(dynamicColorProvider.notifier)
        .seed(
          lightSeed: dynamicColor.lightSeed,
          darkSeed: dynamicColor.darkSeed,
          accentColor: dynamicColor.accentColor,
        );
    return container;
  }
}

final bootstrap = Bootstrap();
