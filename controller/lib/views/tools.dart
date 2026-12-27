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
import 'package:funclash_controller/widgets/tool_sections.dart';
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
  var _query = SearchQuery('');

  void _handleSearch(String value) {
    setState(() => _query = SearchQuery(value));
  }

  ToolEntry _navigation(NavigationItem item) {
    return _open(
      item.label.label,
      item.glyph,
      item.builder(context),
      forceFull: item.modes.contains(NavigationItemMode.moreFull),
    );
  }

  ToolEntry _theme() {
    final l = context.appLocalizations;
    final mode = ref.watch(themeSettingProvider.select((s) => s.themeMode));
    final label = switch (mode) {
      ThemeMode.system => l.auto,
      ThemeMode.light => l.light,
      ThemeMode.dark => l.dark,
    };
    return _open(
      l.theme,
      AppGlyphs.paintbrush,
      const ThemeView(),
      subtitle: '${l.themeMode} · $label',
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final navigationItems = ref
        .watch(moreToolsSelectorStateProvider)
        .navigationItems;
    final ready = ref.watch(initProvider);
    final sections = [
      ToolSection(l.devicesAndData, [
        _open(
          l.hostDevices,
          AppGlyphs.devices,
          const RemotePanelView(),
          subtitle: l.server,
        ),
        _open(
          l.backupAndRestore,
          AppGlyphs.cloudSync,
          const RemotePanelView(backups: true),
          subtitle: l.webDavSubscriptions,
        ),
      ]),
      ToolSection(l.settings, [
        if (!devices.embedded) ...[
          (title: l.language, subtitle: null, tile: const _LocaleItem()),
          _theme(),
        ],
        _open(
          l.general,
          AppGlyphs.settings,
          const GeneralView(),
          subtitle: [l.hideIp, if (ready) l.outboundMode].join(' · '),
        ),
      ]),
      ToolSection(
        l.networkDiagnostics,
        navigationItems.map(_navigation).toList(),
        secondary: true,
      ),
      ToolSection(l.other, [
        _open(l.disclaimer, AppGlyphs.gavel, const DisclaimerView()),
        _open(l.about, AppGlyphs.info, const AboutView()),
      ], secondary: true),
    ];
    return CommonScaffold(
      title: l.tools,
      searchState: AppBarSearchState(onSearch: _handleSearch),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final children = buildToolSections(
            sections: sections,
            query: _query,
            wide: constraints.maxWidth >= maxLaptopWidth,
            sectionBuilder: generateSectionV3,
          );
          final padding = EdgeInsets.fromLTRB(
            16,
            context.appBarInset,
            16,
            20 + BottomInsetScope.of(context),
          );
          if (children.isEmpty) {
            return Padding(
              padding: padding,
              child: NullStatus(
                label: l.noSearchResults,
                illustration: NullStatusIllustration.search,
              ),
            );
          }
          return ListView(
            key: _query.isEmpty ? toolsStoreKey : ObjectKey(_query),
            padding: padding,
            children: children,
          );
        },
      ),
    );
  }
}

ToolEntry _open(
  String title,
  Glyph glyph,
  Widget page, {
  String? subtitle,
  bool forceFull = true,
}) {
  return (
    title: title,
    subtitle: subtitle,
    tile: ListItem.open(
      leading: GlyphIcon(glyph),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: const GlyphIcon(AppGlyphs.chevronForward, size: 18),
      widget: page,
      forceFull: forceFull,
    ),
  );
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
