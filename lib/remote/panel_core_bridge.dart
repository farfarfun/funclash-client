import 'dart:async';
import 'dart:convert';

import 'package:funclash/common/print.dart';
import 'package:funclash/core/interface.dart';
import 'package:funclash/core/method.dart';
import 'package:funclash/remote/panel_protocol.dart';
import 'package:funclash/remote/panel_session.dart';

const panelCoreMethods = {
  CoreMethod.getIsInit,
  CoreMethod.forceGc,
  CoreMethod.validateConfig,
  CoreMethod.decryptConfig,
  CoreMethod.validateProxies,
  CoreMethod.validateFilters,
  CoreMethod.convertProxies,
  CoreMethod.encodeShareLinks,
  CoreMethod.decodeShareLinks,
  CoreMethod.getConfig,
  CoreMethod.dumpRuleSet,
  CoreMethod.compileRuleSet,
  CoreMethod.getProxies,
  CoreMethod.getTraffic,
  CoreMethod.getTrafficSnapshot,
  CoreMethod.getTotalTraffic,
  CoreMethod.asyncTestDelay,
  CoreMethod.probe,
  CoreMethod.outboundIp,
  CoreMethod.serviceCheck,
  CoreMethod.getConnections,
  CoreMethod.getConnectionCount,
  CoreMethod.closeConnections,
  CoreMethod.closeConnection,
  CoreMethod.getExternalProviders,
  CoreMethod.getExternalProvider,
  CoreMethod.updateGeoData,
  CoreMethod.updateExternalProvider,
  CoreMethod.sideLoadExternalProvider,
  CoreMethod.getMemoryStats,
  CoreMethod.clearEffect,
  CoreMethod.watchRoute,
};

final class PanelCoreBridge implements PanelChannelHandler {
  PanelCoreBridge({
    CoreHandlerInterface? core,
    Duration? timeout,
    this.hostAction,
  }) : _core = core,
       _timeout = timeout;

  final CoreHandlerInterface? _core;
  final Duration? _timeout;
  Future<Object?> Function(String method, Object? arguments)? hostAction;
  final _panels = <PanelSession>{};
  final _watchers = <PanelSession>{};
  void Function()? onTrafficDemand;
  bool get needsTraffic => _watchers.isNotEmpty;

  void _watch(PanelSession session, bool enabled) {
    final previous = needsTraffic;
    if (enabled) {
      _watchers.add(session);
    } else {
      _watchers.remove(session);
    }
    if (needsTraffic != previous) onTrafficDemand?.call();
  }

  void pushTraffic(TrafficSnapshot sample) {
    if (!needsTraffic) return;
    final frame = json.encode(
      PanelFrame(PanelChannel.core, {
        'traffic': {'rate': sample.rate, 'total': sample.total},
      }).toJson(),
    );
    for (final session in _watchers) {
      session.sendRaw(frame);
    }
  }

  void pushStartTime(int? startedAt) => _broadcast({'startedAt': startedAt});

  void refreshProxies() => _broadcast({'refreshProxies': true});

  void _broadcast(Map<String, Object?> data) {
    for (final session in _panels) {
      session.send(PanelFrame(PanelChannel.core, data));
    }
  }

  @override
  void attach(PanelSession session) {
    _panels.add(session);
    session.frames
        .where((frame) => frame.channel == PanelChannel.core)
        .listen(
          (frame) => unawaited(_serve(session, frame)),
          onDone: () {
            _watch(session, false);
            _panels.remove(session);
          },
        );
  }

  Future<void> _serve(PanelSession session, PanelFrame frame) async {
    if (frame.payload case {'watchTraffic': final bool enabled}) {
      _watch(session, enabled);
      return;
    }
    final call = PanelCall.fromJson(frame.payload);
    if (call == null) {
      return;
    }
    final reply = await _answer(call);
    session.send(PanelFrame(PanelChannel.core, reply.toJson()));
  }

  Future<PanelReply> _answer(PanelCall call) async {
    if (call.method.startsWith('panel.')) {
      try {
        final action = hostAction;
        if (action == null) {
          throw StateError('the panel host is not ready');
        }
        return PanelReply(
          id: call.id,
          result: await action(call.method, call.arguments),
        );
      } catch (failure) {
        return PanelReply.failed(
          call.id,
          code: 'panel_action_failed',
          message: compactError(failure),
        );
      }
    }
    final core = _core;
    if (core == null) {
      return PanelReply.failed(
        call.id,
        code: 'panel_core_unavailable',
        message: 'this host holds no Core',
      );
    }
    final method = CoreMethod.values.asNameMap()[call.method];
    if (method == null) {
      return PanelReply.failed(
        call.id,
        code: 'panel_unknown_method',
        message: '${call.method} is not a Core method',
      );
    }
    if (!panelCoreMethods.contains(method)) {
      return PanelReply.failed(
        call.id,
        code: 'panel_method_refused',
        message: '${call.method} belongs to the host alone',
      );
    }
    try {
      return PanelReply(
        id: call.id,
        result: await core.invokeMethod<Object>(
          method: method,
          arguments: call.arguments,
          timeout: _timeout,
        ),
      );
    } on CoreMethodException catch (failure) {
      return PanelReply(
        id: call.id,
        error: CoreMethodError(
          code: failure.code,
          message: failure.message,
          details: failure.details,
        ),
      );
    } catch (failure) {
      return PanelReply.failed(
        call.id,
        code: 'panel_call_failed',
        message: compactError(failure),
      );
    }
  }
}
