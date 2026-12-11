import 'package:flutter/material.dart';

/// A line that mixes a figure with words — "2,100 kcal left", "12 left to buy"
/// — with tabular figures on the digits and nothing else.
///
/// Tabular figures exist so a live readout does not jitter sideways as its
/// digits change: "1,900 left" and "2,100 left" have to occupy the same
/// width, or the whole line twitches every time something is logged. That is
/// a property of the *numbers*.
///
/// Applying it to the whole string is not the same thing, and the serif says
/// so out loud. Lora's `tnum` includes the space glyph — fonts do that so a
/// column of "1 234" aligns with "12 345" — so a mixed line set entirely in
/// tabular figures came out as "2,100  kcal  left", with a seven-point hole
/// after every word. Inter's does not, which is exactly why this was invisible
/// until the app changed typeface and only the serif headlines went wrong.
///
/// So: digits (and the separators inside a number) get the feature, words do
/// not. The anti-jitter promise is kept where it means something.
class FigureText extends StatelessWidget {
  const FigureText(this.text, {required this.style, this.textAlign, super.key});

  final String text;
  final TextStyle style;
  final TextAlign? textAlign;

  /// A run of digits with the separators that belong inside one: "2,100",
  /// "3.53", "1,134". A comma or stop only counts when a digit follows it, so
  /// the full stop ending a sentence stays a word.
  static final RegExp _figure = RegExp(r'\d+(?:[.,]\d+)*');

  static const List<FontFeature> _tabular = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  @override
  Widget build(BuildContext context) {
    final List<InlineSpan> spans = <InlineSpan>[];
    int at = 0;
    for (final RegExpMatch match in _figure.allMatches(text)) {
      if (match.start > at) {
        spans.add(TextSpan(text: text.substring(at, match.start)));
      }
      spans.add(
        TextSpan(
          text: match[0],
          style: const TextStyle(fontFeatures: _tabular),
        ),
      );
      at = match.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));

    return Text.rich(
      TextSpan(style: style, children: spans),
      textAlign: textAlign,
    );
  }
}
