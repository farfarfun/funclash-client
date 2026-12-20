import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:funclash_controller/models/common.dart';
import 'package:funclash_controller/models/core.dart';
import 'package:funclash_controller/models/profile.dart';
import 'package:funclash_controller/remote/panel_core_client.dart';
import 'package:funclash_controller/state.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';

part 'provider_list.dart';

class ProvidersView extends StatefulWidget {
  const ProvidersView({
    super.key,
    required this.client,
    required this.profileId,
  });

  final PanelCoreClient client;
  final int profileId;

  @override
  State<ProvidersView> createState() => _ProvidersViewState();
}

class _ProvidersViewState extends State<ProvidersView> {
  List<ExternalProvider>? _providers;
  ExternalProvider? _updating;
  bool _busy = true;
  late final bool Function() _valid;

  @override
  void initState() {
    super.initState();
    _valid = widget.client.sessionGuard();
    _load();
  }

  Future<void> _load() async {
    final providers = await globalState.safeRun(
      () => widget.client.providers(widget.profileId),
    );
    if (!mounted) return;
    setState(() {
      _providers = _valid() ? providers : null;
      _busy = false;
      _updating = null;
    });
  }

  Future<void> _update(List<ExternalProvider> providers) async {
    if (_busy) return;
    final l = context.appLocalizations;
    final failures = <UpdatingMessage>[];
    for (final provider in providers) {
      if (!mounted) return;
      if (!_valid()) {
        dialogs.showNotifier(l.disconnected, level: MessageLevel.error);
        setState(() {
          _busy = false;
          _updating = null;
        });
        return;
      }
      setState(() {
        _busy = true;
        _updating = provider;
      });
      try {
        await widget.client.refreshProvider(widget.profileId, provider);
      } catch (error) {
        failures.add(
          UpdatingMessage(
            label: provider.name,
            message: userFacingErrorMessage(error, l),
          ),
        );
      }
    }
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    if (failures.isEmpty && _providers != null && _valid()) {
      dialogs.showNotifier(l.hostDone);
    } else {
      dialogs.showFailures(failures);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final providers = _providers;
    if (providers == null || providers.isEmpty) {
      return CommonScaffold(
        title: l.providers,
        isLoading: _busy,
        body: Center(
          child: _busy
              ? const SizedBox.shrink()
              : providers == null
              ? TextButton(
                  onPressed: () {
                    setState(() => _busy = true);
                    _load();
                  },
                  child: Text(l.retry),
                )
              : Text(l.noData),
        ),
      );
    }
    return ProviderListView(
      providers: providers,
      onUpdate: () => _update(providers),
      itemBuilder: (provider) => ContextMenuRegion(
        menuItems: _busy
            ? null
            : [
                CommonPopupMenuItem(
                  glyph: AppGlyphs.sliders,
                  label: l.details(l.providers),
                  onPressed: () => dialogs.showMessage(
                    title: l.details(l.providers),
                    cancelable: false,
                    message: TextSpan(text: [
                      provider.type == 'Rule' ? l.rules : l.proxies,
                      '${provider.count}',
                      if (provider.updateAt.millisecondsSinceEpoch > 0)
                        '${l.lastUpdated} · ${provider.updateAt.toLocal()}',
                    ].join('\n')),
                  ),
                ),
                CommonPopupMenuItem(
                  glyph: AppGlyphs.sync,
                  label: l.sync,
                  onPressed: () => _update([provider]),
                ),
              ],
        child: ExternalProviderItem(
          provider: provider,
          isUpdating: _updating == provider,
          onPressed: _busy ? null : () => _update([provider]),
        ),
      ),
    );
  }
}
