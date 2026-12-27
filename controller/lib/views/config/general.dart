import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:funclash_controller/models/config.dart';
import 'package:funclash_controller/providers/providers.dart';
import 'package:funclash_controller/remote/device.dart';
import 'package:funclash_controller/state.dart';
import 'package:funclash_controller/views/proxies/setting.dart';
import 'package:funclash_controller/views/remote_panel.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';

class GeneralView extends ConsumerWidget {
  const GeneralView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final client = panelCoreClient;
    final ready = ref.watch(initProvider);
    final selected = ref.watch(
      patchClashConfigProvider.select((state) => state.mode),
    );
    final settings = ref.watch(appSettingProvider);
    final app = ref.read(appSettingProvider.notifier);
    return CommonScaffold(
      title: l.general,
      body: Builder(
        builder: (context) => ListView(
          padding: EdgeInsets.fromLTRB(16, context.contentTopPadding, 16, 16),
          children: [
            generateSectionV3(
              title: l.dashboard,
              items: [
                ListItem.toggle(
                  title: Text(l.hideIp),
                  value: settings.hideIp,
                  onChanged: (value) =>
                      app.update((state) => state.copyWith(hideIp: value)),
                ),
                ListItem(
                  title: Text(l.reset),
                  onTap: () async {
                    final reset = await dialogs.showMessage(
                      message: TextSpan(text: l.resetTip),
                    );
                    if (reset == true && context.mounted) {
                      app.update(
                        (state) => state.copyWith(
                          dashboardWidgets: defaultDashboardWidgets,
                        ),
                      );
                    }
                  },
                ),
              ],
            ),
            generateSectionV3(
              title: l.proxies,
              items: [
                if (ready)
                  ListItem<Mode>.options(
                    title: Text(l.outboundMode),
                    subtitle: Text(selected.label),
                    dialogTitle: l.outboundMode,
                    options: Mode.values,
                    value: selected,
                    textBuilder: (mode) => mode.label,
                    onChanged: (mode) async {
                      if (mode == null || client != panelCoreClient) return;
                      await globalState.safeRun(
                        () => client.setMode(mode.name),
                        silence: false,
                      );
                    },
                  ),
                ListItem.open(
                  leading: const GlyphIcon(AppGlyphs.sliders),
                  title: Text(l.settings),
                  trailing: const GlyphIcon(AppGlyphs.chevronForward, size: 18),
                  widget: CommonScaffold(
                    title: l.proxies,
                    body: const ProxiesSetting(),
                  ),
                ),
                ListItem.open(
                  leading: const GlyphIcon(AppGlyphs.devices),
                  title: Text(l.hostDevices),
                  trailing: const GlyphIcon(AppGlyphs.chevronForward, size: 18),
                  widget: const RemotePanelView(),
                  forceFull: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
