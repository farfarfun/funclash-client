import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:funclash_controller/widgets/emoji_text.dart';

void main() {
  testWidgets('node labels keep their text, scale and emoji font', (tester) async {
    for (final brightness in Brightness.values) {
      for (final scale in [1.0, 2.0]) {
        for (final label in ['Tokyo', '東京', '东京', 'Токио']) {
          await tester.pumpWidget(
            Theme(
              data: ThemeData(brightness: brightness),
              child: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Column(
                    children: [
                      EmojiText(label),
                      EmojiText('🇯🇵 $label', maxLines: 1),
                    ],
                  ),
                ),
              ),
            ),
          );
          expect(find.text(label), findsOneWidget);
          final rich = tester.widgetList<RichText>(find.byType(RichText)).last;
          expect(rich.text.toPlainText(), '🇯🇵 $label');
          expect(rich.textScaler.scale(12), 12 * scale);
          final text = tester.widgetList<Text>(find.byType(Text)).last;
          final spans = (text.textSpan! as TextSpan).children!;
          expect(spans.first.style?.fontFamily, 'Twemoji');
          expect(rich.maxLines, 1);
        }
      }
    }
  });
}
