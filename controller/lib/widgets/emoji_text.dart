import 'package:emoji_regex/emoji_regex.dart';
import 'package:funclash_controller/icons/icons.dart';
import 'package:material_ui/material_ui.dart';

class EmojiText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  const EmojiText(
    this.text, {
    super.key,
    this.maxLines,
    this.overflow,
    this.style,
  });

  static final _emoji = emojiRegex();

  List<TextSpan> _buildTextSpans(Iterable<RegExpMatch> matches) {
    final List<TextSpan> spans = [];

    int lastMatchEnd = 0;
    for (final match in matches) {
      if (match.start > lastMatchEnd) {
        spans.add(
          TextSpan(
            text: text.substring(lastMatchEnd, match.start),
            style: style,
          ),
        );
      }
      spans.add(
        TextSpan(
          text: match.group(0),
          style: (style ?? const TextStyle()).copyWith(
            fontFamily: 'Twemoji',
          ),
        ),
      );
      lastMatchEnd = match.end;
    }
    if (lastMatchEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastMatchEnd), style: style));
    }

    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final matches = _emoji.allMatches(text);
    if (matches.isEmpty) {
      return Text(
        text,
        style: style,
        maxLines: maxLines,
        overflow: overflow ?? TextOverflow.clip,
      );
    }
    return Text.rich(
      TextSpan(children: _buildTextSpans(matches)),
      maxLines: maxLines,
      overflow: overflow ?? TextOverflow.clip,
    );
  }
}

class NameText extends StatelessWidget {
  const NameText(this.name, {super.key, this.style, this.maxLines = 1});

  final String name;
  final TextStyle? style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final measure = TextPainter(
          text: TextSpan(text: name, style: DefaultTextStyle.of(context).style.merge(style)),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: maxLines,
          ellipsis: '…',
        )..layout(maxWidth: constraints.maxWidth);
        final overflow = measure.didExceedMaxLines;
        measure.dispose();
        if (!overflow) return EmojiText(name, style: style, maxLines: maxLines);
        final twoLines = maxLines == 2 && constraints.hasBoundedHeight;
        final suffixLength = constraints.maxWidth < 96 ? 2 : 4;
        final tail = name.characters
            .takeLast(twoLines ? suffixLength + 1 : suffixLength)
            .toString();
        return Row(
          children: [
            Expanded(
              child: Semantics(
                label: name,
                excludeSemantics: true,
                child: Flex(
                  direction: twoLines ? Axis.vertical : Axis.horizontal,
                  crossAxisAlignment: twoLines
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: EmojiText(
                        name.substring(0, name.length - tail.length),
                        style: style,
                        maxLines: twoLines ? 1 : maxLines,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: EmojiText(tail, style: style),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (constraints.maxWidth >= 48)
              SizedBox.square(
                dimension: 24,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  tooltip: name,
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      scrollable: true,
                      content: SelectableText(name),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
                        ),
                      ],
                    ),
                  ),
                  icon: const GlyphIcon(AppGlyphs.info, size: 16),
                ),
              ),
          ],
        );
      },
    );
  }
}
