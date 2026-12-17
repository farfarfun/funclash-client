import 'package:flutter/material.dart';

import '../core/local.dart';
import '../remote/device.dart';
import '../remote/protocol.dart';
import 'chrome.dart';
import 'forms.dart';
import 'sharing.dart';

class ToolsPage extends StatelessWidget {
  const ToolsPage({
    super.key,
    required this.device,
    required this.host,
    required this.mode,
    required this.locale,
    required this.changeMode,
    required this.changeLocale,
    required this.go,
    required this.setup,
    required this.restore,
  });
  final Device? device;
  final LocalHost host;
  final ThemeMode mode;
  final Locale? locale;
  final ValueChanged<ThemeMode> changeMode;
  final ValueChanged<Locale?> changeLocale;
  final void Function(Section, [String]) go;
  final VoidCallback setup;
  final VoidCallback restore;

  @override
  Widget build(BuildContext context) {
    final l = Strings.of(context)!;
    final c = Theme.of(context).colorScheme;
    final d = device;
    final state = d?.status;
    final modes = {
      ThemeMode.system: l.system,
      ThemeMode.dark: l.dark,
      ThemeMode.light: l.light,
    };
    final languages = {
      '': l.system,
      'en': 'English',
      'zh': '简体中文',
      'ja': '日本語',
      'ru': 'Русский',
    };
    Widget item(
      AppGlyphs icon,
      String title,
      VoidCallback tap, [
      String? subtitle,
    ]) => ListTile(
      shape: AppShape.card,
      leading: GlyphIcon(icon),
      onTap: tap,
      title: Text(title),
      subtitle: subtitle == null
          ? null
          : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    Widget group(String label, List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Text(
            label,
            style: TextStyle(
              color: c.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Material(
          color: c.surfaceContainer,
          shape: AppShape.surface,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (index, row) in children.indexed) ...[
                if (index > 0) const Divider(height: 1, indent: 56),
                row,
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
      ],
    );
    final settings = group(l.settings, [
      item(AppGlyphs.language, l.language, () async {
        final option = await choose(context, l.language, languages);
        if (option != null && context.mounted)
          changeLocale(option.isEmpty ? null : Locale(option));
      }, languages[locale?.languageCode ?? '']),
      item(AppGlyphs.theme, l.theme, () async {
        final option = await choose(context, l.theme, modes);
        if (option != null && context.mounted) changeMode(option);
      }, modes[mode]),
      if (d != null && state?.davAvailable == true)
        item(
          AppGlyphs.webdav,
          l.backups,
          () => showDialog<void>(
            context: context,
            builder: (ctx) => ListenableBuilder(
              listenable: d,
              builder: (_, child) {
                final current = d.status;
                Future<void> confirmAction(
                  String title,
                  Command command, [
                  String? warning,
                ]) async {
                  if (await confirm(ctx, title, [
                        d.local ? l.local : d.endpoint.name,
                      ], warning: warning) &&
                      ctx.mounted)
                    await d.run(command);
                }

                return AlertDialog(
                  shape: AppShape.surface,
                  title: Text(l.backups),
                  scrollable: true,
                  content: current == null
                      ? Text(l.offline)
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (current.syncFailed) Text(l.syncError),
                            if (current.synced case final time?)
                              Text(
                                '${l.synced}  ${time.toLocal().toString().split('.').first}',
                              ),
                            if (current.configured)
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(l.autoSync),
                                value: current.automatic,
                                onChanged: d.busy
                                    ? null
                                    : (v) => d.run(Command.automatic(v)),
                              ),
                            TextButton(
                              onPressed: d.busy
                                  ? null
                                  : () {
                                      Navigator.pop(ctx);
                                      setup();
                                    },
                              child: Text(l.setup),
                            ),
                            if (current.configured) ...[
                              TextButton(
                                onPressed: d.busy
                                    ? null
                                    : () {
                                        Navigator.pop(ctx);
                                        restore();
                                      },
                                child: Text(l.restore),
                              ),
                              TextButton(
                                onPressed: d.busy || current.profiles.isEmpty
                                    ? null
                                    : () => confirmAction(
                                        l.backup,
                                        Command.backup,
                                        l.overwrite,
                                      ),
                                child: Text(l.backup),
                              ),
                              TextButton(
                                onPressed: d.busy
                                    ? null
                                    : () => confirmAction(
                                        l.forget,
                                        Command.forget,
                                      ),
                                child: Text(l.forget),
                              ),
                            ],
                            if (d.busy) const LinearProgressIndicator(),
                            if (d.outcome == Outcome.failed) Text(l.failed),
                          ],
                        ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(l.done),
                    ),
                  ],
                );
              },
            ),
          ),
          l.setup,
        ),
      item(
        AppGlyphs.devices,
        l.devices,
        () => go(Section.devices),
        d == null
            ? l.add
            : d.local
            ? l.local
            : d.endpoint.name,
      ),
      if (state != null && d != null) ...[
        if (d.owner && !d.local)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Pairing(device: d, address: d.endpoint),
          ),
        if (d.local && host.desktop)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Sharing(host: host, device: d),
          ),
        if (d.local && host.desktop)
          ListTile(
            leading: const GlyphIcon(AppGlyphs.ip),
            title: Text(l.systemProxy),
            subtitle: const SelectableText('127.0.0.1:7890'),
          ),
        if (state.active != null)
          item(
            AppGlyphs.refresh,
            l.reload,
            () => d.run(Command.restart),
            l.service,
          ),
      ],
    ]);
    final more = Column(
      children: [
        if (state != null)
          group(l.more, [
            item(
              AppGlyphs.connections,
              l.connections,
              () => go(Section.connections),
            ),
            item(
              AppGlyphs.clock,
              l.requests,
              () => go(Section.connections, 'requests'),
            ),
            item(AppGlyphs.dns, l.dns, () => go(Section.connections, 'dns')),
          ]),
        group(l.about, [
          item(
            AppGlyphs.about,
            l.about,
            () => showAboutDialog(
              context: context,
              applicationName: 'FunClash',
              applicationVersion: '2.2.0',
              applicationIcon: Image.asset(
                'web/icons/Icon-192.png',
                width: 52,
                height: 52,
              ),
            ),
            'FunClash',
          ),
        ]),
      ],
    );
    return PanelPage(
      title: l.tools,
      child: LayoutBuilder(
        builder: (_, size) => SingleChildScrollView(
          child: size.maxWidth >= 730
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: settings),
                    const SizedBox(width: 20),
                    Expanded(flex: 2, child: more),
                  ],
                )
              : Column(children: [settings, more]),
        ),
      ),
    );
  }
}
