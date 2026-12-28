import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pptxed/src/light_png.dart';
import 'package:flutter_test/flutter_test.dart';

/// A 3 x 2 red picture as a PNG.
Future<Uint8List> redPng() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const ui.Color(0xFFFF0000), ui.BlendMode.src);
  final image = await recorder.endRecording().toImage(3, 2);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

/// One part of a PNG: its length, [name], zeros and an empty checksum.
Uint8List part(String name, int length) {
  final out = Uint8List(12 + length);
  ByteData.sublistView(out).setUint32(0, length);
  out.setAll(4, name.codeUnits);
  return out;
}

/// [png] with [extra] right after its header.
Uint8List withPart(Uint8List png, Uint8List extra) =>
    Uint8List.fromList([...png.sublist(0, 33), ...extra, ...png.sublist(33)]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a big part that is not the picture is left out', () async {
    final png = await redPng();
    final light = lightPng(withPart(png, part('spAd', 2 << 20)));
    expect(light, png);
    final codec = await ui.instantiateImageCodec(light);
    final image = (await codec.getNextFrame()).image;
    expect((image.width, image.height), (3, 2));
  });

  test('everything else stays as it is', () async {
    final png = await redPng();
    for (final bytes in [
      png,
      withPart(png, part('tEXt', 500)), // small
      withPart(png, part('fdAT', 2 << 20)), // a moving picture
      withPart(png, part('IDAT', 2 << 20)), // the picture
      Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]), // a JPEG
      Uint8List(0),
    ]) {
      expect(lightPng(bytes), same(bytes));
    }
  });

  test('a cut-off file does not break it', () async {
    final whole = withPart(await redPng(), part('spAd', 2 << 20));
    expect(lightPng(whole.sublist(0, 1 << 20)).length, 33);
  });
}
