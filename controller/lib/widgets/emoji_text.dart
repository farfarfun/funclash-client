import 'package:emoji_regex/emoji_regex.dart';
import 'package:flutter/widgets.dart';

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
