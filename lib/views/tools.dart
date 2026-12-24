import 'package:funclash/common/common.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/l10n/l10n.dart';
import 'package:funclash/models/models.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/views/about.dart';
import 'package:funclash/views/access.dart';
import 'package:funclash/views/backup_and_restore.dart';
import 'package:funclash/views/config/general.dart';
import 'package:funclash/views/controller.dart';
import 'package:funclash/views/hotkey.dart';
import 'package:funclash/views/remote_panel.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config/advanced.dart';
import 'config/custom_resources.dart';
import 'developer.dart';
import 'disclaimer.dart';
import 'network_review.dart';
import 'tailnet.dart';
import 'theme.dart';

class ToolsView extends ConsumerStatefulWidget {
  const ToolsView({super.key});

  @override
  ConsumerState<ToolsView> createState() => _ToolViewState();
}

class _ToolViewState extends ConsumerState<ToolsView> {
  Widget _buildNavigationMenuItem(NavigationItem navigationItem) {
    return ListItem.open(
      leading: GlyphIcon(navigationItem.glyph),
      title: Text(navigationItem.label.label),
      widget: navigationItem.builder(context),
      forceFull: navigationItem.modes.contains(NavigationItemMode.moreFull),
    );
  }

  Widget _getOtherList(bool enableDeveloperMode) {
    return generateSectionV3(
      title: context.appLocalizations.other,
      items: [
        const _DisclaimerItem(),
        if (enableDeveloperMode) const _DeveloperItem(),
        const _InfoItem(),
      ],
    );
  }

  Widget _getDevices() {
    return generateSectionV3(
      title: context.appLocalizations.devicesAndData,
      items: [
        ListItem.open(
          leading: const GlyphIcon(AppGlyphs.devices),
          title: Text(context.appLocalizations.remotePanel),
          subtitle: Text(context.appLocalizations.server),
          widget: system.isWeb
              ? const RemotePanelView()
              : const ControllerView(),
          forceFull: true,
        ),
        ListItem.open(
          leading: const GlyphIcon(AppGlyphs.networkCheck),
          title: const Text('Tailscale'),
          widget: const TailnetView(),
        ),
        const _BackupItem(),
      ],
    );
  }

  Widget _getSettingList() {
    return generateSectionV3(
      title: context.appLocalizations.settings,
      items: [
        const _LocaleItem(),
        const _ThemeItem(),
        if (system.isDesktop) const _HotkeyItem(),
        if (system.isAndroid) const _AccessItem(),
        const _GeneralItem(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final appSetting = ref.watch(
      appSettingProvider.select(
        (state) => (locale: state.locale, developerMode: state.developerMode),
      ),
    );
    final navigationItems = ref
        .watch(moreToolsSelectorStateProvider)
        .navigationItems;
    bool inCore(NavigationItem item) =>
        item.label == PageLabel.resources || item.label == PageLabel.logs;
    final core = generateSectionV3(
      title: context.appLocalizations.core,
      items: [
        const _AdvancedConfigItem(),
        const _CustomResourcesItem(),
        ...navigationItems.where(inCore).map(_buildNavigationMenuItem),
      ],
    );
    final more = generateSectionV3(
      title: context.appLocalizations.networkDiagnostics,
      items: [
        if (!system.isWeb) ...[
          ListItem.open(
            title: Text(context.appLocalizations.networkDetection),
            leading: const GlyphIcon(AppGlyphs.networkCheck),
            widget: const NetworkReview(),
          ),
          ListItem.open(
            title: Text(context.appLocalizations.trafficHistoryTitle),
            leading: const GlyphIcon(AppGlyphs.dataUsage),
            widget: const TrafficHistoryView(),
          ),
        ],
        for (final item in navigationItems)
          if (!inCore(item)) _buildNavigationMenuItem(item),
      ],
    );
    final settings = _getSettingList();
    final connections = _getDevices();
    final other = _getOtherList(appSetting.developerMode);
    return CommonScaffold(
      title: context.appLocalizations.tools,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= maxLaptopWidth;
          return ListView(
            key: toolsStoreKey,
            padding: EdgeInsets.fromLTRB(
              16,
              context.appBarInset,
              16,
              20 + BottomInsetScope.of(context),
            ),
            children: wide
                ? [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 20,
                      children: [
                        Expanded(flex: 3, child: Column(children: [connections, settings])),
                        Expanded(
                          flex: 2,
                          child: Column(children: [more, core, other]),
                        ),
                      ],
                    ),
                  ]
                : [more, core, connections, settings, other],
          );
        },
      ),
    );
  }
}

class _LocaleItem extends ConsumerWidget {
  const _LocaleItem();

  String _getLocaleString(BuildContext context, Locale? locale) {
    if (locale == null) return context.appLocalizations.defaultText;
    return locale.label;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(
      appSettingProvider.select((state) => state.locale),
    );
    final currentLocale = getLocaleForString(locale);
    return ListItem<Locale?>.options(
      leading: const GlyphIcon(AppGlyphs.language),
      title: Text(context.appLocalizations.language),
      subtitle: Text(_getLocaleString(context, currentLocale)),
      dialogTitle: context.appLocalizations.language,
      options: [null, ...AppLocalizations.delegate.supportedLocales],
      onChanged: (Locale? locale) {
        ref
            .read(appSettingProvider.notifier)
            .update((state) => state.copyWith(locale: locale?.toString()));
      },
      textBuilder: (locale) => _getLocaleString(context, locale),
      value: currentLocale,
    );
  }
}

class _ThemeItem extends StatelessWidget {
  const _ThemeItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.paintbrush),
      title: Text(context.appLocalizations.theme),
      subtitle: Text(context.appLocalizations.themeDesc),
      widget: const ThemeView(),
    );
  }
}

class _BackupItem extends StatelessWidget {
  const _BackupItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.cloudSync),
      title: Text(context.appLocalizations.backupAndRestore),
      subtitle: Text(context.appLocalizations.backupAndRestoreDesc),
      widget: const BackupAndRestore(),
    );
  }
}

class _HotkeyItem extends StatelessWidget {
  const _HotkeyItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.keyboard),
      title: Text(context.appLocalizations.hotkeyManagement),
      widget: const HotKeyView(),
    );
  }
}

class _AccessItem extends StatelessWidget {
  const _AccessItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.appsList),
      title: Text(context.appLocalizations.accessControl),
      subtitle: Text(context.appLocalizations.accessControlDesc),
      widget: const AccessView(),
    );
  }
}

class _GeneralItem extends StatelessWidget {
  const _GeneralItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.settings),
      title: Text(context.appLocalizations.general),
      widget: const GeneralView(),
    );
  }
}

class _AdvancedConfigItem extends StatelessWidget {
  const _AdvancedConfigItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.wrench),
      title: Text(context.appLocalizations.advancedConfig),
      subtitle: Text(context.appLocalizations.advancedConfigDesc),
      widget: const AdvancedConfigView(),
    );
  }
}

class _CustomResourcesItem extends StatelessWidget {
  const _CustomResourcesItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.customize),
      title: Text(context.appLocalizations.customProfileResources),
      subtitle: Text(context.appLocalizations.customProfileResourcesDesc),
      widget: const CustomResourcesView(),
    );
  }
}

class _DisclaimerItem extends StatelessWidget {
  const _DisclaimerItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.gavel),
      title: Text(context.appLocalizations.disclaimer),
      widget: const DisclaimerView(),
    );
  }
}

class _InfoItem extends StatelessWidget {
  const _InfoItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.info),
      title: Text(context.appLocalizations.about),
      widget: const AboutView(),
    );
  }
}

class _DeveloperItem extends StatelessWidget {
  const _DeveloperItem();

  @override
  Widget build(BuildContext context) {
    return ListItem.open(
      leading: const GlyphIcon(AppGlyphs.cpu),
      title: Text(context.appLocalizations.developerMode),
      widget: const DeveloperView(),
    );
  }
}
