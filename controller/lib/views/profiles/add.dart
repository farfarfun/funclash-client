import 'package:funclash_controller/remote/device.dart';

import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/state.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';

Future<void> showAddProfilePage() async {
  if (devices.active?.online != true && devices.supportsLocal) {
    if (devices.starting) return;
    await devices.startLocal();
    if (devices.active?.local != true || devices.active?.online != true) {
      dialogs.showNotifier(
        currentAppLocalizations.hostLocalError,
        level: MessageLevel.error,
      );
      return;
    }
  }
  final context = globalState.navigatorKey.currentState?.context;
  if (context == null || !context.mounted) return;
  await showExtend<void>(
    context,
    builder: (context) => CommonScaffold(
      title: context.appLocalizations.addProfile,
      body: const AddProfileView(),
    ),
  );
}

class AddProfileView extends StatelessWidget {
  const AddProfileView({super.key});

  Future<void> _toAdd(BuildContext context) async {
    final l = context.appLocalizations;
    final client = panelCoreClient;
    final sources = await dialogs.showNamedUrlsInput(
      title: l.importFromLink,
      urlLabel: l.link,
      batchTip: l.batchLinkInputTip,
      urlValidator: (url) =>
          url?.isSubscriptionUrl == true ? null : l.urlTip(l.link),
    );
    if (sources == null ||
        sources.isEmpty ||
        !context.mounted ||
        client != panelCoreClient) {
      return;
    }
    if (sources.length == 1) {
      final source = sources.single;
      final ok = await globalState.loadingRun(() async {
        await client.importSubscription(source.url, source.label);
        return true;
      }, tag: LoadingTag.profiles);
      if (ok != true) return;
    } else {
      await globalState.batchRun(
        sources,
        (source) => client.importSubscription(source.url, source.label),
        label: (source) =>
            source.label.isEmpty ? Uri.parse(source.url).host : source.label,
        concurrency: 1,
        tag: LoadingTag.profiles,
      );
    }
    if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return ListView(
      padding: EdgeInsets.only(top: context.contentTopPadding, bottom: 16),
      children: [
        ListItem(
          leading: const GlyphIcon(AppGlyphs.cloudDownload),
          title: Text(appLocalizations.link),
          subtitle: Text(appLocalizations.controllerLinkDesc),
          onTap: () => _toAdd(context),
        ),
      ],
    );
  }
}
