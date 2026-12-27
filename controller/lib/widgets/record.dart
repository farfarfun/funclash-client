import 'package:funclash_controller/common/common.dart';
import 'package:funclash_controller/enum/enum.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'chip.dart';
import 'list.dart';

class RecordTextStyles {
  final TextStyle? primary;
  final TextStyle? secondary;
  final TextStyle? muted;

  const RecordTextStyles._({this.primary, this.secondary, this.muted});

  factory RecordTextStyles.of(BuildContext context) {
    final colorScheme = context.colorScheme;
    final textTheme = context.textTheme;
    final secondary = textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    return RecordTextStyles._(
      primary: textTheme.bodyMedium?.copyWith(color: colorScheme.onSurface),
      secondary: secondary,
      muted: secondary?.copyWith(color: colorScheme.outline),
    );
  }
}

class RecordListItem extends StatelessWidget {
  final Widget header;
  final Widget body;
  final RecordTone tone;
  final VoidCallback? onTap;

  const RecordListItem({
    super.key,
    required this.header,
    required this.body,
    this.tone = RecordTone.neutral,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final item = ListItem(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      minVerticalPadding: 0,
      minTileHeight: 0,
      horizontalTitleGap: 12,
      tileTitleAlignment: ListTileTitleAlignment.top,
      color: tone.tintColor(context),
      onTap: onTap,
      title: header,
      subtitle: Padding(padding: const EdgeInsets.only(top: 6), child: body),
    );
    final accentColor = tone.accentColor(context);
    if (accentColor == null) {
      return item;
    }
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: accentColor, width: 3)),
      ),
      child: item,
    );
  }
}

class RecordHeader extends StatelessWidget {
  final List<Widget> children;
  final Widget? trailing;

  const RecordHeader({super.key, required this.children, this.trailing});

  @override
  Widget build(BuildContext context) {
    final trailing = this.trailing;
    return DefaultTextStyle.merge(
      style: context.textTheme.labelMedium?.copyWith(
        color: context.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w400,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: children,
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

class RecordFilter extends StatelessWidget {
  const RecordFilter({
    super.key,
    required this.label,
    required this.onPressed,
    required this.child,
  });

  final String label;
  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (onPressed == null) return child;
    return Semantics(
      container: true,
      button: true,
      excludeSemantics: true,
      label: '${context.appLocalizations.filter} · $label',
      onTap: onPressed,
      child: InkWell(
        customBorder: AppShape.sm,
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          child: Align(widthFactor: 1, heightFactor: 1, child: child),
        ),
      ),
    );
  }
}

class RecordLabel extends StatelessWidget {
  final String label;
  final RecordTone tone;
  final VoidCallback? onPressed;

  const RecordLabel({
    super.key,
    required this.label,
    this.tone = RecordTone.neutral,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return RecordFilter(
      label: label,
      onPressed: onPressed,
      child: TonalChip(
        label: label,
        color: tone.labelContainerColor(context),
        foregroundColor: tone.labelColor(context),
      ),
    );
  }
}

class RecordTimestamp extends StatelessWidget {
  final String dateTime;

  const RecordTimestamp(this.dateTime, {super.key});

  @override
  Widget build(BuildContext context) {
    final split = dateTime.lastIndexOf(' ');
    return Text.rich(
      TextSpan(
        children: [
          if (split > 0)
            TextSpan(
              text: dateTime.substring(0, split + 1),
              style: TextStyle(color: context.colorScheme.outline),
            ),
          TextSpan(text: split > 0 ? dateTime.substring(split + 1) : dateTime),
        ],
      ),
    );
  }
}

class RecordArrow extends StatelessWidget {
  const RecordArrow({super.key});

  @override
  Widget build(BuildContext context) {
    return Text(
      '→',
      style: RecordTextStyles.of(context).muted?.toJetBrainsMono,
    );
  }
}

class DetailRow extends StatelessWidget {
  final String title;
  final Widget? value;
  final String? copyText;
  final TextStyle? titleStyle;

  const DetailRow({
    super.key,
    required this.title,
    this.titleStyle,
    this.value,
    this.copyText,
  });

  DetailRow.text({super.key, required this.title, required String value})
    : value = Text(value),
      titleStyle = null,
      copyText = value;

  Future<void> _copy(BuildContext context, String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (context.mounted) {
        context.showNotifier(context.appLocalizations.copySuccess);
      }
    } catch (_) {
      if (context.mounted) {
        context.showNotifier(context.appLocalizations.clipboardWriteFailed);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    final copyText = this.copyText;
    final label = Text(title, style: titleStyle);
    final VoidCallback? copy = copyText == null
        ? null
        : () => _copy(context, copyText);
    final actionLabel = switch ((copyText, value)) {
      (null, _) => null,
      (_, null) => title,
      (_, Text(:final data?)) => '$title $data',
      _ => null,
    };
    return Semantics(
      container: actionLabel != null,
      excludeSemantics: actionLabel != null,
      label: actionLabel,
      hint: copy == null ? null : context.appLocalizations.copy,
      button: actionLabel == null ? null : true,
      onTap: actionLabel == null ? null : copy,
      child: DecorationListItem(
        onPressed: copy,
        trailing: value == null && copyText != null
            ? GlyphIcon(
                AppGlyphs.copy,
                size: 18,
                color: context.colorScheme.onSurfaceVariant,
              )
            : null,
        title: value == null
            ? SelectionArea(child: label)
            : LayoutBuilder(
                builder: (context, constraints) {
                  final scaled = MediaQuery.textScalerOf(context).scale(14);
                  final stacked =
                      scaled >= 18 || constraints.maxWidth < 320 * scaled / 14;
                  final detail = DefaultTextStyle.merge(
                    textAlign: stacked ? TextAlign.start : TextAlign.end,
                    style: context.textTheme.bodyMedium?.copyWith(
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                    child: SelectionArea(child: value),
                  );
                  if (stacked) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [label, detail],
                    );
                  }
                  return Row(
                    spacing: 16,
                    children: [
                      Expanded(child: label),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: detail,
                        ),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}
