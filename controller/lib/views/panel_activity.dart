import 'package:flutter/widgets.dart';
import 'package:funclash_controller/remote/device.dart';
import 'package:funclash_controller/widgets/active_polling.dart';
import 'package:funclash_controller/widgets/route_motion_hold.dart';

mixin PanelActivity<T extends StatefulWidget, E>
    on State<T>, ActivePollingMixin<T>, RouteMotionHoldMixin<T> {
  bool get usesDevice => true;
  bool? _succeeded;
  bool get activityFailed => _succeeded == false;
  bool get activityReady => _succeeded == true;
  PollGuard? _sameSession;

  Future<List<E>?> readActivity(PollGuard current);
  void applyActivity(List<E> rows);
  void clearActivity();

  @override
  void initState() {
    super.initState();
    if (usesDevice) {
      _bindSession();
      devices.addListener(_deviceChanged);
    }
  }

  void _bindSession() {
    final client = panelCoreClient;
    final valid = client.isLinked
        ? client.sessionGuard()
        : () => !client.isLinked;
    _sameSession = () => client == panelCoreClient && valid();
  }

  void _deviceChanged() {
    if (_sameSession!()) return;
    _bindSession();
    clearActivity();
    reloadActivity();
  }

  void reloadActivity() {
    setState(() => _succeeded = null);
    restartPolling();
  }

  @override
  Future<void> poll(PollGuard isCurrent) async {
    bool current() => isCurrent() && (_sameSession?.call() ?? true);
    final List<E>? rows;
    try {
      rows = await readActivity(current);
    } catch (_) {
      if (current()) {
        updateWhenRouteSettled(() {
          if (current() && !activityFailed) setState(() => _succeeded = false);
        });
      }
      return;
    }
    final result = rows;
    if (result == null || !current()) return;
    updateWhenRouteSettled(() {
      if (!current()) return;
      if (!activityReady) setState(() => _succeeded = true);
      applyActivity(result);
    });
  }

  @override
  void dispose() {
    if (_sameSession != null) devices.removeListener(_deviceChanged);
    super.dispose();
  }
}
