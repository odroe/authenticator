// Regenerate the native icon catalogs with: flutter test tool/render_icons.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:authenticator/ui/mark.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Future<void> render(
  String path,
  int size, {
  double inset = 0,
  bool square = false,
}) async {
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder)..translate(size * inset, size * inset);
  MarkPainter(square: square)
      .paint(canvas, Size.square(size * (1 - 2 * inset)));
  final picture = recorder.endRecording();
  final image = await picture.toImage(size, size);
  final rgba = await image.toByteData(format: ImageByteFormat.rawStraightRgba);
  final raster = img.Image.fromBytes(
    width: size,
    height: size,
    bytes: rgba!.buffer,
    numChannels: 4,
  );
  await File(path).writeAsBytes(
    img.encodePng(square ? raster.convert(numChannels: 3) : raster),
  );
  image.dispose();
  picture.dispose();
}

void main() {
  test('render native launcher assets', () async {
    for (final os in ['ios', 'macos']) {
      final folder = '$os/Runner/Assets.xcassets/AppIcon.appiconset';
      final manifest = jsonDecode(
        await File('$folder/Contents.json').readAsString(),
      );
      final seen = <String>{};
      for (final icon in manifest['images']) {
        final path = '$folder/${icon['filename']}';
        if (!seen.add(path)) continue;
        final points = double.parse(icon['size'].split('x').first);
        final scale = int.parse(icon['scale'][0]);
        await render(
          path,
          (points * scale).round(),
          inset: os == 'macos' ? .1 : 0,
          square: os == 'ios',
        );
      }
    }
    for (final (name, size) in [
      ('mdpi', 48),
      ('hdpi', 72),
      ('xhdpi', 96),
      ('xxhdpi', 144),
      ('xxxhdpi', 192),
    ]) {
      await render(
        'android/app/src/main/res/mipmap-$name/ic_launcher.png',
        size,
      );
    }
    for (final scale in [1, 2, 3]) {
      final suffix = scale == 1 ? '' : '@${scale}x';
      await render(
        'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage$suffix.png',
        88 * scale,
      );
    }
  });
}
