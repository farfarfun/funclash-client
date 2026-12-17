import 'package:funclash/remote/panel_core_client.dart';

import 'package:funclash/common/common.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash/enum/enum.dart';
import 'package:funclash/state.dart';
import 'package:funclash/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

  Future<void> _toAdd() async {
    final l = context.appLocalizations;
    final source = await dialogs.showNamedUrlInput(
      title: l.importFromLink,
      urlValidator: (url) => url?.isUrl == true ? null : l.urlTip(l.link),
    );
    if (source == null || !context.mounted) return;
    final ok = await globalState.loadingRun(() async {
      await panelCoreClient.importSubscription(source.url, source.label);
      return true;
    }, tag: LoadingTag.profiles);
    if (ok == true && context.mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    return ListView(
      padding: EdgeInsets.only(top: context.contentTopPadding, bottom: 16),
      children: [
        ListItem(
          leading: const GlyphIcon(AppGlyphs.cloudDownload),
          title: Text(appLocalizations.link),
          subtitle: Text(appLocalizations.linkDesc),
          onTap: () => _toAdd(),
        ),
      ],
    );
  }
}
