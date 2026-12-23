import 'dart:async';

import 'package:funclash_controller/remote/panel_address.dart';
import 'package:funclash_controller/remote/panel_core_client.dart';
import 'package:funclash_controller/remote/panel_dialer.dart';
import 'package:funclash_controller/remote/panel_protocol.dart';
import 'package:funclash_controller/remote/panel_service.dart';
import 'package:funclash_controller/remote/panel_session.dart';

typedef PanelDial = Future<PanelSocket> Function(Uri bridge);

/// Takes a panel from the page it was served on to a linked Core client.
final class PanelLinker {
  PanelLinker(this._client, {PanelDial? dial, Uri? page})
    : _dial = dial,
      _page = page;

  final PanelCoreClient _client;
  final PanelDial? _dial;
  final Uri? _page;

  Future<PanelLinkResult> link({bool requireService = false}) async {
    final page = _page ?? Uri.base;
    final token = tokenInFragment(page.fragment);
    if (token.isEmpty) {
      return const PanelRefused(PanelRejectReason.badToken);
    }
    if (serviceAddress(page.toString()) == null) {
      return const PanelRefused(PanelRejectReason.malformed);
    }
    final address = bridgeBeside(page);
    final pin = Uri.splitQueryString(page.fragment)['sha256'];
    final dial = _dial?.call(address) ?? dialPanel(address, pin);
    final socket = await dial.timeout(
      panelHandshakeTimeout,
      onTimeout: () {
        dial.then((lateSocket) => lateSocket.close()).ignore();
        throw TimeoutException('Connection timed out');
      },
    );
    final result = await linkPanel(socket, token: token);
    if (result case PanelLinked(:final session, :final config)) {
      try {
        final data = config['service'];
        final service = data is Map<String, dynamic>
            ? PanelService.fromJson(data)
            : null;
        if (requireService && (service == null ||
            (data is Map<String, dynamic> &&
              (data['profiles'] as List).any((p) =>
                  int.tryParse(p['id'] as String)?.toString() != p['id'])))) {
          await session.close();
          return const PanelRefused(PanelRejectReason.protocolMismatch);
        }
        await _client.bind(session, service: service);
        _client.origin = page.origin;
      } catch (_) {
        await session.close();
        rethrow;
      }
    }
    return result;
  }
}
