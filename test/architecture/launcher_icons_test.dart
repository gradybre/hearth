import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// The launcher icons, held against what each platform's own manifest claims.
///
/// An app icon has no widget test and never fails a build when it is merely
/// wrong: a file at the wrong size is scaled silently, and an iOS icon that
/// carries an alpha channel passes every local check and is rejected at App
/// Store review instead. So the manifests are the assertion — every size
/// `Contents.json` names must exist at exactly that many pixels — and the one
/// rule Apple will not bend, no transparency in an iOS icon, is pinned here
/// rather than discovered on submission.
///
/// The artwork itself is `assets/icon/hearth-mantel-h.svg`; every raster below
/// is generated from it (see the commit that introduced this file for the
/// commands).
void main() {
  final Directory repo = _repoRoot();

  group('iOS AppIcon.appiconset', () {
    final Directory set = Directory(
      '${repo.path}/ios/Runner/Assets.xcassets/AppIcon.appiconset',
    );

    test('every entry names a file that exists at its declared pixel size', () {
      final List<dynamic> images =
          (jsonDecode(File('${set.path}/Contents.json').readAsStringSync())
                  as Map<String, dynamic>)['images']
              as List<dynamic>;
      expect(images, isNotEmpty, reason: 'the manifest named no icons at all');

      for (final dynamic entry in images) {
        final Map<String, dynamic> image = entry as Map<String, dynamic>;
        final String name = image['filename'] as String;
        final double points = double.parse(
          (image['size'] as String).split('x').first,
        );
        final double scale = double.parse(
          (image['scale'] as String).replaceAll('x', ''),
        );
        final int expected = (points * scale).round();

        final File file = File('${set.path}/$name');
        expect(file.existsSync(), isTrue, reason: '$name is missing');

        final _Png png = _Png.read(file);
        expect(
          png.width,
          expected,
          reason: '$name is ${png.width}px where the manifest asks $expected',
        );
        expect(png.height, expected, reason: '$name is not square');
      }
    });

    test('no icon carries an alpha channel, which App Store review rejects', () {
      for (final File file in set.listSync().whereType<File>().where(
        (File f) => f.path.endsWith('.png'),
      )) {
        expect(
          _Png.read(file).hasAlpha,
          isFalse,
          reason:
              '${file.uri.pathSegments.last} has transparency; an iOS icon is '
              'opaque to the edge and the platform applies its own mask',
        );
      }
    });
  });

  group('macOS AppIcon.appiconset', () {
    final Directory set = Directory(
      '${repo.path}/macos/Runner/Assets.xcassets/AppIcon.appiconset',
    );

    test('every entry names a file that exists at its declared pixel size', () {
      final List<dynamic> images =
          (jsonDecode(File('${set.path}/Contents.json').readAsStringSync())
                  as Map<String, dynamic>)['images']
              as List<dynamic>;
      expect(images, isNotEmpty);

      for (final dynamic entry in images) {
        final Map<String, dynamic> image = entry as Map<String, dynamic>;
        final String name = image['filename'] as String;
        final double points = double.parse(
          (image['size'] as String).split('x').first,
        );
        final double scale = double.parse(
          (image['scale'] as String).replaceAll('x', ''),
        );
        final int expected = (points * scale).round();

        final File file = File('${set.path}/$name');
        expect(file.existsSync(), isTrue, reason: '$name is missing');
        expect(
          _Png.read(file).width,
          expected,
          reason: '$name does not match the size the manifest gives it',
        );
      }
    });

    test('the icons keep an alpha channel, because macOS masks nothing', () {
      // The rounded square is baked into the artwork here — macOS draws the
      // file as it finds it. Opaque corners would ship a hard-edged square
      // into a dock of rounded ones.
      final File largest = File('${set.path}/app_icon_1024.png');
      expect(_Png.read(largest).hasAlpha, isTrue);
    });
  });

  group('Windows app_icon.ico', () {
    final File ico = File('${repo.path}/windows/runner/resources/app_icon.ico');

    test('is a real icon group carrying the sizes Windows asks for', () {
      expect(ico.existsSync(), isTrue);
      final Uint8List bytes = ico.readAsBytesSync();
      final ByteData head = ByteData.sublistView(bytes);

      expect(head.getUint16(0, Endian.little), 0, reason: 'reserved field');
      expect(head.getUint16(2, Endian.little), 1, reason: 'type 1 is an icon');
      final int count = head.getUint16(4, Endian.little);
      expect(count, greaterThanOrEqualTo(4));

      final Set<int> sizes = <int>{};
      for (int i = 0; i < count; i++) {
        final int at = 6 + i * 16;
        // A zero width byte means 256: the field is one byte wide.
        final int width = bytes[at] == 0 ? 256 : bytes[at];
        final int length = head.getUint32(at + 8, Endian.little);
        final int offset = head.getUint32(at + 12, Endian.little);
        expect(
          offset + length,
          lessThanOrEqualTo(bytes.length),
          reason: 'the ${width}px frame points past the end of the file',
        );
        sizes.add(width);
      }
      expect(
        sizes,
        containsAll(<int>[16, 32, 48, 256]),
        reason: 'Explorer, the taskbar and the shell each pick a different one',
      );
    });

    test('the runner resource script still points at it', () {
      final String rc = File('${repo.path}/windows/runner/Runner.rc')
          .readAsStringSync();
      expect(
        rc.contains(
          r'IDI_APP_ICON            ICON                    "resources\\app_icon.ico"',
        ),
        isTrue,
        reason: 'Runner.rc no longer references resources\\app_icon.ico',
      );
    });
  });

  test('the artwork the rasters are generated from is committed', () {
    final File svg = File('${repo.path}/assets/icon/hearth-mantel-h.svg');
    expect(svg.existsSync(), isTrue);
    final String source = svg.readAsStringSync();
    expect(source, contains('<svg'));
    // The three colours the mark is made of. A silent palette change here
    // would leave every raster below disagreeing with its own source.
    for (final String colour in <String>['#3F2214', '#FBECDE', '#C15B27']) {
      expect(source, contains(colour), reason: '$colour left the artwork');
    }
  });
}

/// The few PNG header fields this file needs, read without a decoder.
class _Png {
  const _Png({
    required this.width,
    required this.height,
    required this.hasAlpha,
  });

  factory _Png.read(File file) {
    final Uint8List bytes = file.readAsBytesSync();
    const List<int> signature = <int>[137, 80, 78, 71, 13, 10, 26, 10];
    for (int i = 0; i < signature.length; i++) {
      if (bytes[i] != signature[i]) {
        throw StateError('${file.path} is not a PNG');
      }
    }
    final ByteData data = ByteData.sublistView(bytes);
    // IHDR is always first: 8 signature + 4 length + 4 type, then the fields.
    final int colourType = bytes[25];
    return _Png(
      width: data.getUint32(16),
      height: data.getUint32(20),
      // 4 is greyscale+alpha, 6 is truecolour+alpha; 3 is a palette, which may
      // carry a tRNS chunk instead.
      hasAlpha:
          colourType == 4 ||
          colourType == 6 ||
          (colourType == 3 && _hasTrns(bytes)),
    );
  }

  final int width;
  final int height;
  final bool hasAlpha;

  static bool _hasTrns(Uint8List bytes) {
    for (int i = 8; i + 8 <= bytes.length;) {
      final ByteData data = ByteData.sublistView(bytes, i, i + 8);
      final int length = data.getUint32(0);
      final String type = String.fromCharCodes(bytes.sublist(i + 4, i + 8));
      if (type == 'tRNS') return true;
      if (type == 'IDAT' || type == 'IEND') return false;
      i += 12 + length;
    }
    return false;
  }
}

Directory _repoRoot() {
  Directory dir = Directory.current;
  while (!File('${dir.path}/pubspec.yaml').existsSync()) {
    final Directory parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('could not find the repository root');
    }
    dir = parent;
  }
  return dir;
}
