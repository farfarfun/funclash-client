import 'dart:async';
import 'dart:convert';

import 'package:funclash/common/rust_runtime.dart' show desktopPanelAllows;
import 'package:funclash/core/interface.dart';
import 'package:funclash/core/method.dart';
import 'package:funclash/remote/panel_protocol.dart';
import 'package:funclash/remote/panel_session.dart';

final class PanelCoreBridge implements PanelChannelHandler {
  PanelCoreBridge({
    CoreHandlerInterface? core,
    Duration? timeout,
    this.hostAction,
  }) : _core = core,
       _timeout = timeout;

  final CoreHandlerInterface? _core;
  final Duration? _timeout;
  Future<Object?> Function(String method, Object? arguments, bool Function() authorized)? hostAction;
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

  bool get connected => _panels.isNotEmpty;

  void pushService(Map<String, Object?> service) =>
      _broadcast({'service': service});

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
    session.frames.listen(
          (frame) => unawaited(_serve(session, frame)),
          onDone: () {
            _watch(session, false);
            _panels.remove(session);
          },
        );
  }

  Future<void> _serve(PanelSession session, PanelFrame frame) async {
    if (session.isClosed) return;
    if (frame.channel != PanelChannel.core) {
      final reply = PanelReply.failed(
        PanelCall.fromJson(frame.payload)?.id ?? '',
        code: 'panel_protocol_mismatch',
        message: 'Upgrade the panel to use service commands',
      );
      session.send(PanelFrame(frame.channel, reply.toJson()));
      return;
    }
    if (frame.payload case {'watchTraffic': final bool enabled}) {
      _watch(session, enabled);
      return;
    }
    final call = PanelCall.fromJson(frame.payload);
    if (call == null) {
      return;
    }
    final reply = await _answer(session, call);
    session.send(PanelFrame(PanelChannel.core, reply.toJson()));
  }

  Future<PanelReply> _answer(PanelSession session, PanelCall call) async {
    final host = call.method.startsWith('panel.');
    final method = CoreMethod.values.asNameMap()[call.method];
    if (!host && method == null) {
      return PanelReply.failed(
        call.id,
        code: 'panel_unknown_method',
        message: 'unknown Core method',
      );
    }
    if (!desktopPanelAllows(method: call.method)) {
      return PanelReply.failed(
        call.id,
        code: 'panel_method_refused',
        message: 'method not available on this host',
      );
    }
    if (method == null) {
      try {
        final action = hostAction;
        if (action == null) {
          throw StateError('the panel host is not ready');
        }
        return PanelReply(
          id: call.id,
          result: await action(call.method, call.arguments, () => !session.isClosed && identical(hostAction, action)),
        );
      } catch (_) {
        return PanelReply.failed(
          call.id,
          code: 'panel_action_failed',
          message: 'Host action failed or is no longer available',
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
      return PanelReply.failed(
        call.id,
        code: failure.code,
        message: 'Core request failed',
      );
    } catch (_) {
      return PanelReply.failed(
        call.id,
        code: 'panel_call_failed',
        message: 'Host request failed',
      );
    }
  }
}
