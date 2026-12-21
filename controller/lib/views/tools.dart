import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:funclash_controller/l10n/l10n.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/providers/providers.dart';
import 'package:funclash_controller/remote/device.dart';
import 'package:funclash_controller/views/about.dart';
import 'package:funclash_controller/views/remote_panel.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config/general.dart';
import 'disclaimer.dart';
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

  Widget _getOtherList() {
    return generateSectionV3(
      title: context.appLocalizations.other,
      items: [const _DisclaimerItem(), const _InfoItem()],
    );
  }

  Widget _getDevices() {
    return generateSectionV3(
      title: context.appLocalizations.devicesAndData,
      items: [
        ListItem.open(
          leading: const GlyphIcon(AppGlyphs.devices),
          title: Text(context.appLocalizations.hostDevices),
          subtitle: Text(context.appLocalizations.server),
          widget: const RemotePanelView(),
          forceFull: true,
        ),
        const _BackupItem(),
      ],
    );
  }

  Widget _getSettingList() {
    return generateSectionV3(
      title: context.appLocalizations.settings,
      items: [
        if (!devices.embedded) const _LocaleItem(),
        if (!devices.embedded) const _ThemeItem(),
        ListItem.open(
          leading: const GlyphIcon(AppGlyphs.settings),
          title: Text(context.appLocalizations.general),
          widget: const GeneralView(),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final navigationItems = ref
        .watch(moreToolsSelectorStateProvider)
        .navigationItems;
    final more = navigationItems.isEmpty
        ? null
        : generateSectionV3(
            title: context.appLocalizations.networkDiagnostics,
            items: navigationItems.map(_buildNavigationMenuItem).toList(),
          );
    final settings = _getSettingList();
    final connections = _getDevices();
    final other = _getOtherList();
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
                          child: Column(children: [?more, other]),
                        ),
                      ],
                    ),
                  ]
                : [connections, settings, ?more, other],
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
      subtitle: Text(context.appLocalizations.webDavSubscriptions),
      widget: const RemotePanelView(backups: true),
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
