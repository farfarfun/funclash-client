import 'dart:async';
import 'dart:convert';

import 'package:funclash/models/profile.dart';
import 'package:funclash/pages/editor.dart';
import 'package:flutter/foundation.dart' show compute;

import 'package:funclash/common/common.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/pages/scan.dart';
import 'package:funclash/providers/providers.dart';
import 'package:funclash/state.dart';
import 'package:funclash/views/profiles/custom/custom.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _customOpenPause = Duration(milliseconds: 150);

void showAddProfilePage(BuildContext origin) {
  final context = globalState.navigatorKey.currentState!.context;
  showExtend(
    context,
    builder: (context) => CommonScaffold(
      title: context.appLocalizations.addProfile,
      body: AddProfileView(context: context, origin: origin),
    ),
  );
}

class AddProfileView extends ConsumerWidget {
  final BuildContext context;

  /// Where a page the add page leads to opens: the desktop sheet is on the root.
  final BuildContext origin;

  const AddProfileView({
    super.key,
    required this.context,
    required this.origin,
  });

  Future<void> _handleAddProfileFormFile(WidgetRef ref) async {
    unawaited(ref.read(profilesActionProvider.notifier).addProfileFormFile());
  }

  Future<void> _template(WidgetRef ref) async {
    final file = await globalState.safeRun(picker.pickerFile);
    if (file == null || !context.mounted) return;
    final actions = ref.read(profilesActionProvider.notifier);
    final core = ref.read(coreHandlerProvider);
    final saved = await BaseNavigator.push<Profile>(
      context,
      EditorPage(
        title: file.name,
        titleEditable: true,
        load: () async => compute(utf8.decode, await file.readBytes()),
        onSave: (editor, title, text) async {
          final result = await globalState.safeRun(
            () async => Profile.normal(label: title.trim()).saveFile(
              await compute(utf8.encode, text),
              validate: core.validateProfile,
            ),
            silence: false,
          );
          if (editor.mounted && result != null) Navigator.of(editor).pop(result);
        },
        onPop: (editor, _, _) async => await dialogs.showMessage(
          context: editor,
          title: editor.appLocalizations.profileTemplate,
          message: TextSpan(text: editor.appLocalizations.discardChanges),
        ) == true,
      ),
    );
    if (saved == null || !context.mounted) return;
    await actions.putProfile(saved);
    if (context.mounted) Navigator.of(context).pop();
  }

  Future<void> _toScan(WidgetRef ref) async {
    final profilesAction = ref.read(profilesActionProvider.notifier);
    if (system.isDesktop) {
      unawaited(profilesAction.addProfileFormQrCode());
      return;
    }
    final url = await BaseNavigator.push(context, const ScanPage());
    if (url != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(profilesAction.addProfileFromLink(url));
      });
    }
  }

  Future<void> _toAdd(WidgetRef ref) async {
    final profilesAction = ref.read(profilesActionProvider.notifier);
    final appLocalizations = context.appLocalizations;
    final res = await dialogs.showNamedUrlsInput(
      title: appLocalizations.importFromLink,
      urlLabel: appLocalizations.link,
      batchTip: appLocalizations.batchLinkInputTip,
      urlValidator: (value) {
        if (value == null || value.isEmpty) {
          return appLocalizations.emptyTip(appLocalizations.link);
        }
        if (!value.isUrl && !value.isShareLink) {
          return appLocalizations.invalidLinkTip;
        }
        return null;
      },
      existingUrls: {
        for (final profile in ref.read(profilesProvider))
          if (profile.url.isNotEmpty) profile.url,
      },
      withAgeSecretKey: true,
    );
    switch (res) {
      case null:
        return;
      case [final single]:
        unawaited(
          profilesAction.addProfileFromLink(
            single.url,
            label: single.label,
            ageSecretKey: single.ageSecretKey,
          ),
        );
      default:
        unawaited(
          profilesAction.addProfilesFromLinks([
            for (final item in res) item.url,
          ]),
        );
    }
  }

  Future<void> _toAddCustom(BuildContext context, WidgetRef ref) async {
    final profilesAction = ref.read(profilesActionProvider.notifier);
    final label = context.appLocalizations.unnamed;
    final profile = await globalState.safeRun(
      () => profilesAction.createCustomProfile(label),
    );
    if (profile == null ||
        !context.mounted ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final editor = CustomProfileView(profileId: profile.id, isNew: true);
    final navigator = Navigator.of(context);
    if (!origin.mounted || Navigator.of(origin) == navigator) {
      await profilesAction.putProfile(profile);
      if (!context.mounted) return;
      unawaited(BaseNavigator.pushReplacement(context, editor));
      return;
    }
    // The sheet sits above origin's navigator: a page opened there before the
    // sheet has gone fades in beneath it.
    navigator.pop();
    await whenRouteSettled(context);
    await Future<void>.delayed(_customOpenPause);
    if (origin.mounted) {
      await profilesAction.putProfile(profile);
      if (!origin.mounted) return;
      unawaited(BaseNavigator.push(origin, editor));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    return ListView(
      padding: EdgeInsets.only(top: context.contentTopPadding, bottom: 16),
      children: [
        ListItem(
          leading: const GlyphIcon(AppGlyphs.qrCode),
          title: Text(appLocalizations.qrcode),
          subtitle: Text(appLocalizations.qrcodeDesc),
          onTap: () => _toScan(ref),
        ),
        ListItem(
          leading: const GlyphIcon(AppGlyphs.importFile),
          title: Text(appLocalizations.file),
          subtitle: Text(appLocalizations.fileDesc),
          onTap: () => _handleAddProfileFormFile(ref),
        ),
        ListItem(
          leading: const GlyphIcon(AppGlyphs.edit),
          title: Text(appLocalizations.profileTemplate),
          subtitle: Text(appLocalizations.profileTemplateHint),
          onTap: () => _template(ref),
        ),
        ListItem(
          leading: const GlyphIcon(AppGlyphs.cloudDownload),
          title: Text(appLocalizations.link),
          subtitle: Text(appLocalizations.linkDesc),
          onTap: () => _toAdd(ref),
        ),
        ListItem(
          leading: const GlyphIcon(AppGlyphs.customize),
          title: Text(appLocalizations.customProfile),
          subtitle: Text(appLocalizations.customProfileDesc),
          onTap: () => _toAddCustom(context, ref),
        ),
      ],
    );
  }
}
