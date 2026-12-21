import 'dart:async';

import 'common/common.dart';
import 'core/method.dart' show CoreMethodException;
import 'enum/enum.dart';
import 'models/models.dart';

import 'package:funclash/common/theme.dart';
import 'package:funclash/providers/app.dart';
import 'package:funclash/providers/config.dart';
import 'package:funclash/providers/panel.dart' show panelSettingProvider;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

class GlobalState {
  static GlobalState? _instance;
  GlobalKey<NavigatorState> get navigatorKey => rootNavigatorKey;
  late final String appEnv;
  late final PackageInfo packageInfo;
  Function? updateCurrentDelayDebounce;
  late Measure measure;
  late CommonTheme theme;
  late ProviderContainer container;
  bool needInitStatus = true;

  bool get isPre => appEnv != 'stable';

  bool get canCrashCore => canCrashCoreFor(isDebug: kDebugMode, appEnv: appEnv);

  @visibleForTesting
  static bool canCrashCoreFor({required bool isDebug, required String appEnv}) {
    return isDebug || appEnv == 'dev';
  }

  String? lastConfigMd5;
  bool isAttach = false;

  GlobalState._internal();

  factory GlobalState() {
    _instance ??= GlobalState._internal();
    return _instance!;
  }

  String get ua => container
      .read(patchClashConfigProvider.select((state) => state.globalUa))
      .takeFirstValid([packageInfo.ua]);

  Future<T?> loadingRun<T>(
    FutureOr<T> Function() futureFunction, {
    String? title,
    required LoadingTag? tag,
    bool silence = false,
  }) async {
    return globalState.safeRun(
      futureFunction,
      silence: silence,
      title: title,
      onStart: () {
        if (tag != null) {
          container.read(loadingProvider(tag).notifier).start();
        }
      },
      onEnd: () {
        if (tag != null) {
          container.read(loadingProvider(tag).notifier).stop();
        }
      },
    );
  }

  /// Concurrent [loadingRun]s would let the first to finish clear [tag].
  Future<void> batchRun<T>(
    List<T> items,
    Future<void> Function(T item) task, {
    required String Function(T item) label,
    required int concurrency,
    required LoadingTag? tag,
  }) async {
    final pool = TaskPool(concurrency);
    final failures = List<UpdatingMessage?>.filled(items.length, null);
    await loadingRun(
      () => Future.wait([
        for (final (index, item) in items.indexed)
          pool.run(() async {
            try {
              await task(item);
            } catch (e, s) {
              commonPrint.log(
                '${label(item)} ===> ${compactError(e)}, $s',
                logLevel: LogLevel.warning,
              );
              failures[index] = UpdatingMessage(
                label: label(item),
                message: userFacingErrorMessage(e, currentAppLocalizations),
              );
            }
          }),
      ]),
      tag: tag,
    );
    dialogs.showFailures(failures.nonNulls.toList());
  }

  MessageActionState? _portAction(Object error, String message) {
    if (kIsWeb || (error is! CoreMethodException && error is! MessageException)) {
      return null;
    }
    final conflict = PortConflict.parse(message);
    if (conflict == null) return null;
    final config = container.read(patchClashConfigProvider);
    final updated = conflict.change(config);
    if (updated == null) return null;
    final next = conflict.next;
    final l10n = currentAppLocalizations;
    return MessageActionState(
      actionText: l10n.switchPort(next),
      action: () {
        unawaited(safeRun(() async {
          if (config != container.read(patchClashConfigProvider) ||
              !await canBindPort(
                conflict.host,
                next,
                udp: conflict.udp || config.port != conflict.port,
              )) {
            throw MessageException(l10n.portUnavailable(next));
          }
          final panel = container.read(panelSettingProvider);
          if ((panel.isUsable && panel.port == next) ||
              config != container.read(patchClashConfigProvider)) {
            throw MessageException(l10n.portUnavailable(next));
          }
          container.read(patchClashConfigProvider.notifier).update((_) => updated);
          dialogs.showNotifier(l10n.portSaved(next));
        }));
      },
    );
  }

  Future<T?> safeRun<T>(
    FutureOr<T> Function() futureFunction, {
    String? title,
    VoidCallback? onStart,
    VoidCallback? onEnd,
    bool silence = true,
  }) async {
    try {
      onStart?.call();
      return await futureFunction();
    } catch (e, s) {
      commonPrint.log(
        title == null
            ? '${compactError(e)}, $s'
            : '$title ===> ${compactError(e)}, $s',
        logLevel: LogLevel.warning,
      );
      final message = userFacingErrorMessage(e, currentAppLocalizations);
      final action = _portAction(e, message);
      if (silence || action != null) {
        dialogs.showNotifier(
          message,
          level: MessageLevel.error,
          actionState: action,
        );
      } else {
        unawaited(
          dialogs.showMessage(
            title: title ?? currentAppLocalizations.tip,
            message: TextSpan(text: message),
          ),
        );
      }
      return null;
    } finally {
      onEnd?.call();
    }
  }
}

final globalState = GlobalState();
