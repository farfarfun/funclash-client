import 'package:funclash/common/common.dart';
import 'package:funclash/icons/icons.dart';
import 'package:funclash_controller/controller.dart';
import 'package:material_ui/material_ui.dart';

class ControllerView extends StatelessWidget {
  const ControllerView({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: l.close,
          icon: const GlyphIcon(AppGlyphs.close),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(l.remotePanel),
      ),
      body: EmbeddedController(
        unavailable: Center(child: Text(l.serviceUnavailable)),
      ),
    );
  }
}
