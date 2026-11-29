import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// Reading the acceptance targets as pixels.
///
/// The November handoff asks for the palette, the type and the spacing to
/// be measured again rather than taken on trust — "a prose design proposal
/// does not complete this assignment". This is the instrument. It decodes
/// a target panel and answers three questions about it: what colour a flat
/// patch is, how tall a run of ink is, and where an edge falls.
///
/// Everything it returns is in **logical pixels of the shipping screen**,
/// not source pixels, because that is the only unit a Flutter widget can
/// be held to. Each board was drawn at its own size, so each carries its
/// own scale — see [ReferencePanel.scale].
class ReferencePanel {
  ReferencePanel._(this._pixels, this.width, this.height, this.scale);

  /// Where the targets live, relative to the repository root.
  static const String dir = 'docs/design/ui-redesign-2026-11/targets';

  final ByteData _pixels;
  final int width;
  final int height;

  /// Source pixels per logical pixel.
  ///
  /// The handoff fixes this: an A board panel is 492px wide and depicts a
  /// 390pt phone, so one logical pixel is 492/390 source pixels. The C
  /// board was drawn a little larger and is scaled by its own width, which
  /// is why this is per-panel and not a constant.
  final double scale;

  /// Where the uncut A and B boards live, a level above the cut panels.
  static const String boardDir = 'docs/design/ui-redesign-2026-11';

  /// The phone the panels depict. Every A and C panel is this wide.
  static const double phoneWidth = 390;

  /// The window board B depicts.
  ///
  /// Not a guess: the desktop panes were derived from this board as shares
  /// of a 1280pt window, because the fixed 208/400 pair they replaced
  /// matched it at 1280 and nowhere else.
  static const double desktopWidth = 1280;

  static Future<ReferencePanel> load(
    String name, {
    double logicalWidth = phoneWidth,
  }) => _decode(
    File('$dir/$name'),
    logicalWidth,
    'No target at $dir/$name. The six panels ship in the repository; '
        'see $dir/README.md.',
  );

  /// The uncut desktop board the handoff calls B.
  ///
  /// Separate from [load] because it is not one of the cut panels: it sits
  /// a directory up, it is WebP rather than PNG, and it depicts a window
  /// instead of a phone. Everything measured from it is still in logical
  /// pixels, of [desktopWidth] rather than [phoneWidth].
  static Future<ReferencePanel> loadDesktopBoard() => _decode(
    File('$boardDir/desktop-recipes-detail.webp'),
    desktopWidth,
    'No desktop board at $boardDir/desktop-recipes-detail.webp. It ships '
        'in the repository; see $dir/README.md.',
  );

  static Future<ReferencePanel> _decode(
    File file,
    double logicalWidth,
    String missing,
  ) async {
    if (!file.existsSync()) throw StateError(missing);
    final Uint8List bytes = await file.readAsBytes();
    final ui.Image image = (await (await ui.instantiateImageCodec(
      bytes,
    )).getNextFrame()).image;
    final ByteData pixels = (await image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    ))!;
    return ReferencePanel._(
      pixels,
      image.width,
      image.height,
      image.width / logicalWidth,
    );
  }

  int _at(int x, int y, int channel) =>
      _pixels.getUint8((y * width + x) * 4 + channel);

  double _luminance(int x, int y) =>
      0.2126 * _at(x, y, 0) + 0.7152 * _at(x, y, 1) + 0.0722 * _at(x, y, 2);

  /// The median colour of a flat patch, in source pixels.
  ///
  /// Median rather than mean: these boards carry paper grain and a lit
  /// backdrop, and one dark speck drags a mean somewhere no pixel is.
  int patch(int x0, int y0, int x1, int y1) {
    final List<int> r = <int>[], g = <int>[], b = <int>[];
    for (int y = y0; y < y1; y++) {
      for (int x = x0; x < x1; x++) {
        r.add(_at(x, y, 0));
        g.add(_at(x, y, 1));
        b.add(_at(x, y, 2));
      }
    }
    r.sort();
    g.sort();
    b.sort();
    int mid(List<int> v) => v[v.length ~/ 2];
    return 0xFF000000 | (mid(r) << 16) | (mid(g) << 8) | mid(b);
  }

  /// The ink inside a window, as a box in logical pixels.
  ///
  /// [onDark] flips the test for the cocoa summary card, where the letters
  /// are the pale thing and the ground is the dark one. Measuring that card
  /// the usual way reports the card.
  InkBox ink(
    int x0,
    int y0,
    int x1,
    int y1, {
    bool onDark = false,
    double threshold = 150,
  }) {
    int top = -1, bottom = -1, left = -1, right = -1;
    for (int y = y0; y < y1; y++) {
      for (int x = x0; x < x1; x++) {
        final double l = _luminance(x, y);
        if (onDark ? l > threshold : l < threshold) {
          if (top < 0) top = y;
          bottom = y;
          if (left < 0 || x < left) left = x;
          if (x > right) right = x;
        }
      }
    }
    if (top < 0) throw StateError('No ink in ($x0,$y0)-($x1,$y1)');
    return InkBox(
      top: top / scale,
      bottom: (bottom + 1) / scale,
      left: left / scale,
      right: (right + 1) / scale,
    );
  }
}

/// A run of ink, in logical pixels of the shipping screen.
class InkBox {
  const InkBox({
    required this.top,
    required this.bottom,
    required this.left,
    required this.right,
  });

  final double top;
  final double bottom;
  final double left;
  final double right;

  double get height => bottom - top;
  double get width => right - left;

  /// The font size a run of ink of this height implies.
  ///
  /// A font size is not the height of its painted letters, and the handoff
  /// says so plainly. [span] is how much of an em the measured run covers:
  /// pass [capOnly] for a string with neither ascender below nor descender
  /// ("Hearth", "Nutrition"), and [capToDescender] for one with both
  /// ("Today", "Recipes"). The two Hearth faces differ enough to matter, so
  /// the ratios are per family.
  double fontSize(double span) => height / span;

  /// Fraunces: cap height, and cap height plus descender.
  static const double serifCapOnly = 0.70;
  static const double serifCapToDescender = 0.92;

  /// Source Sans 3: the same two, and ascender-to-baseline.
  static const double sansCapOnly = 0.70;
  static const double sansCapToDescender = 0.93;
  static const double sansAscender = 0.76;

  @override
  String toString() =>
      '${width.toStringAsFixed(1)}×${height.toStringAsFixed(1)}lp '
      '@(${left.toStringAsFixed(1)},${top.toStringAsFixed(1)})';
}

/// Pretty-print a colour the way the handoff writes them.
String hex(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// Channel-wise distance, which is the tolerance the handoff sets: "within
/// about 5 sRGB channel levels on averaged flat-color patches".
int channelDistance(int a, int b) {
  int d(int shift) => (((a >> shift) & 0xFF) - ((b >> shift) & 0xFF)).abs();
  return <int>[d(16), d(8), d(0)].reduce((int x, int y) => x > y ? x : y);
}

/// Write a measurement table beside the renders, for the pull request.
Future<void> writeTable(String name, List<String> lines) async {
  final String? out = Platform.environment['HEARTH_RENDER_DIR'];
  if (out == null) return;
  final Directory d = Directory(out)..createSync(recursive: true);
  File('${d.path}/$name').writeAsStringSync('${lines.join('\n')}\n');
}
