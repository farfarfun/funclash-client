import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/features/form/form.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:funclash_controller/l10n/l10n.dart';
import 'package:funclash_controller/models/models.dart';
import 'package:funclash_controller/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'override_fields.dart';

class OverrideView<K extends OverrideKey, M> extends ConsumerWidget {
  const OverrideView({super.key, required this.spec, required this.onSave});

  final VoidCallback onSave;

  final OverrideSpec<K, M> spec;

  void _handleAdd(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final added = spec.target.read(ref).keys;
    final remaining = spec.values.where((key) => !added.contains(key));
    showSheet<void>(
      context: context,
      builder: (_) => SelectionSheet<K>(
        title: spec.target.addEntry(appLocalizations),
        sections: [
          for (final (label, keys) in spec.sectionsOf(
            appLocalizations,
            remaining,
          ))
            SelectionSection(
              label: label,
              items: keys,
              subtitleBuilder: (context, key) =>
                  spec.description(key)?.call(context.appLocalizations),
            ),
        ],
        labelBuilder: (key) => spec.label(key, appLocalizations),
        selectedOf: (_) => null,
        removeOnSelect: true,
        onSelected: (key) {
          if (!context.mounted) {
            return;
          }
          spec.target.update(
            ref,
            (state) => (
              model: spec.fieldOf(key).reset(state.model, spec.defaults),
              keys: {...state.keys, key},
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final spec = this.spec;
    final target = spec.target;
    final (:isEmpty, :canAdd) = ref.watch(
      target.select(
        (state) => (
          isEmpty: !spec.values.any(state.keys.contains),
          canAdd: spec.values.any((key) => !state.keys.contains(key)),
        ),
      ),
    );
    final addEntry = target.addEntry(appLocalizations);
    return CommonScaffold(
      title: spec.title(appLocalizations),
      iconActions: [
        if (!isEmpty)
          IconButtonData(
            glyph: AppGlyphs.addCircle,
            onPressed: canAdd ? () => _handleAdd(context, ref) : null,
            tooltip: addEntry,
          ),
        IconButtonData(
          glyph: AppGlyphs.check,
          onPressed: onSave,
          tooltip: appLocalizations.save,
        ),
      ],
      body: NullStatusSwitcher(
        isEmpty: isEmpty,
        nullStatus: NullStatus(
          label: appLocalizations.nullTip(target.entries(appLocalizations)),
          description: target.description(appLocalizations),
          illustration: spec.illustration,
          action: ElasticButton(
            child: FilledButton.tonalIcon(
              onPressed: () => _handleAdd(context, ref),
              icon: const GlyphIcon(AppGlyphs.addCircle, fill: 1),
              label: Text(addEntry),
            ),
          ),
        ),
        child: _OverrideList(spec: spec),
      ),
    );
  }
}
