import 'dart:async';

import 'package:funclash/common/common.dart';
import 'package:funclash/core/core.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/plugins/app.dart';
import 'package:funclash/plugins/service.dart';
import 'package:funclash/providers/providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AndroidManager extends ConsumerStatefulWidget {
  final Widget child;

  const AndroidManager({super.key, required this.child});

  @override
  ConsumerState<AndroidManager> createState() => AndroidManagerState();
}

class AndroidManagerState extends ConsumerState<AndroidManager>
    with ServiceListener {
  bool _packagesDirty = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(appSettingProvider.select((state) => state.hidden), (
      prev,
      next,
    ) {
      app?.updateExcludeFromRecents(next);
    }, fireImmediately: true);
    ref.listenManual(loadedLocaleProvider, (prev, next) {
      if (prev != null && prev != next && !safeModeBuild) {
        app?.initShortcuts();
      }
    });
    ref.listenManual(sharedStateProvider, (prev, next) {
      if (prev != next) {
        debouncer.call(FunctionTag.saveSharedFile, () async {
          await preferences.saveShareState(next);
        }, duration: const Duration(seconds: 1));
        if (prev?.needSyncSharedState != next.needSyncSharedState) {
          service?.syncState(next.needSyncSharedState);
        }
      }
    });
    service?.addListener(this);
    app?.onPackagesChanged = packagesChanged;
    ref.listenManual(appVisibleProvider, (_, visible) {
      if (visible && _packagesDirty) packagesChanged();
    });
  }

  /// A reload reads every installed app's label, and a round of store updates
  /// reports each app on its own.
  void packagesChanged() {
    if (ref.read(packagesProvider).isEmpty) {
      return;
    }
    _packagesDirty = true;
    if (!ref.read(appVisibleProvider)) return;
    debouncer.call(FunctionTag.reloadPackages, () async {
      if (mounted && ref.read(appVisibleProvider)) {
        _packagesDirty = false;
        await ref.read(systemActionProvider.notifier).getPackages();
      }
    }, duration: const Duration(seconds: 2));
  }

  @override
  void dispose() {
    debouncer.cancel(FunctionTag.reloadPackages);
    if (app?.onPackagesChanged == packagesChanged) {
      app?.onPackagesChanged = null;
    }
    service?.removeListener(this);
    super.dispose();
  }

  @override
  void onServiceEvent(CoreEvent event) {
    coreEventManager.sendEvent(event);
    super.onServiceEvent(event);
  }

  @override
  void onServiceStopped() {
    unawaited(ref.read(setupActionProvider.notifier).setRunning(false));
    super.onServiceStopped();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
