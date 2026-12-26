import 'dart:async';

import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:funclash_controller/providers/providers.dart';
import 'package:funclash_controller/remote/device.dart';
import 'package:funclash_controller/state.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class CoreStatusButton extends ConsumerStatefulWidget {
  const CoreStatusButton({super.key});

  @override
  ConsumerState<CoreStatusButton> createState() => _CoreStatusButtonState();
}

class _CoreStatusButtonState extends ConsumerState<CoreStatusButton> {
  static const _holdDuration = Duration(milliseconds: 600);

  Timer? _holdTimer;
  CoreStatus _status = CoreStatus.disconnected;

  @override
  void initState() {
    super.initState();
    _status = ref.read(coreStatusProvider);
    ref.listenManual(coreStatusProvider, (_, next) {
      _onStatusChanged(next);
    });
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    super.dispose();
  }

  void _onStatusChanged(CoreStatus next) {
    setState(() {
      _status = next;
      switch (next) {
        case CoreStatus.connecting:
          _holdTimer ??= Timer(_holdDuration, () {
            if (mounted) {
              setState(() {
                _holdTimer = null;
              });
            }
          });
          break;
        case CoreStatus.disconnected:
          _holdTimer?.cancel();
          _holdTimer = null;
          break;
        case CoreStatus.connected:
          break;
      }
    });
  }

  Future<void> _handleConnection() async {
    if (_holdTimer != null) {
      return;
    }
    final coreStatus = ref.read(coreStatusProvider);
    if (coreStatus == CoreStatus.connecting) {
      return;
    }
    final tip = coreStatus == CoreStatus.connected
        ? context.appLocalizations.forceRestartCoreTip
        : context.appLocalizations.restartCoreTip;
    final res = await dialogs.showMessage(message: TextSpan(text: tip));
    if (res != true) {
      return;
    }
    try {
      await ref.read(coreActionProvider.notifier).restartCore();
    } catch (error) {
      dialogs.showNotifier(error.toString(), level: MessageLevel.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final coreStatus = _holdTimer != null ? CoreStatus.connecting : _status;
    final l = context.appLocalizations;
    final compact =
        MediaQuery.sizeOf(context).width <
        600 * MediaQuery.textScalerOf(context).scale(14) / 14;
    if (coreStatus != CoreStatus.connected && devices.supportsLocal) {
      return ListenableBuilder(
        listenable: devices,
        builder: (context, _) {
          Future<void> start() async {
            await devices.startLocal();
            if (devices.localError && context.mounted) {
              dialogs.showNotifier(l.hostLocalError, level: MessageLevel.error);
            }
          }

          final label = devices.starting ? l.hostConnecting : l.hostLocal;
          const icon = GlyphIcon(AppGlyphs.cpu, fill: 1);
          return compact
              ? IconButton.filled(
                  tooltip: label,
                  onPressed: devices.starting ? null : start,
                  icon: icon,
                )
              : FilledButton.icon(
                  onPressed: devices.starting ? null : start,
                  icon: icon,
                  label: Text(label),
                );
        },
      );
    }
    final label = switch (coreStatus) {
      CoreStatus.connecting => l.connecting,
      CoreStatus.connected => l.connected,
      CoreStatus.disconnected => l.disconnected,
    };
    final colors = context.colorScheme;
    final background = switch (coreStatus) {
      CoreStatus.connecting => colors.primary,
      CoreStatus.connected => colors.success.opacity12,
      CoreStatus.disconnected => colors.error,
    };
    final foreground = switch (coreStatus) {
      CoreStatus.connecting => colors.onPrimary,
      CoreStatus.connected => colors.success,
      CoreStatus.disconnected => colors.onError,
    };
    final icon = switch (coreStatus) {
      CoreStatus.connecting => SizedBox.square(
        dimension: globalState.measure.bodyMediumHeight,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: CommonCircleLoading(color: foreground),
        ),
      ),
      CoreStatus.connected => const GlyphIcon(AppGlyphs.check, fill: 1),
      CoreStatus.disconnected => const GlyphIcon(AppGlyphs.refresh, fill: 1),
    };
    return FadeScaleBox(
      key: ValueKey(compact),
      alignment: Alignment.centerRight,
      child: compact || coreStatus == CoreStatus.connected
          ? IconButton.filled(
              key: ValueKey(coreStatus),
              tooltip: '${l.coreStatus} · $label',
              style: ElasticPress.buttonStyle.merge(
                IconButton.styleFrom(
                  backgroundColor: background,
                  foregroundColor: foreground,
                ),
              ),
              onPressed: _handleConnection,
              icon: icon,
            )
          : Tooltip(
              key: ValueKey(coreStatus),
              message: l.coreStatus,
              child: FilledButton.icon(
                onPressed: _handleConnection,
                style: ElasticPress.buttonStyle.merge(
                  FilledButton.styleFrom(
                    backgroundColor: background,
                    foregroundColor: foreground,
                  ),
                ),
                icon: icon,
                label: Text(label),
              ),
            ),
    );
  }
}
