import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pptxed/pptxed.dart';
import 'package:pptxed/src/slide_change.dart';
import 'package:pptxed/src/slide_change_3d.dart';
import 'package:pptxed/src/slide_morph.dart';
import 'package:pptxed/src/theme.dart';
import 'package:pptxed/src/timing_parser.dart';
import 'package:xml/xml.dart';

const _red = Color(0xFFFF0000), _blue = Color(0xFF0000FF);
const _slide = Rect.fromLTWH(20, 20, 160, 90);

SlideChange? _read(String effect) =>
    TimingReader(
      colours: const ColorContext(scheme: {}, map: {}),
      keepSound: (_) => null,
    ).transition(
      XmlDocument.parse(
        '<p:sld xmlns:p="p" xmlns:p14="p14" xmlns:p15="p15" xmlns:p159="p159">'
        '<p:transition spd="slow">$effect</p:transition></p:sld>',
      ).rootElement,
    );

Future<Image> _drawn(int w, int h, void Function(Canvas) draw) {
  final recorder = PictureRecorder();
  draw(Canvas(recorder));
  return recorder.endRecording().toImage(w, h);
}

/// Reads the colours of [image].
Future<Color Function(double x, double y)> _colours(Image image) async {
  final bytes = (await image.toByteData())!;
  return (x, y) {
    final at = (y.floor() * image.width + x.floor()) * 4;
    int part(int i) => bytes.getUint8(at + i);
    return Color.fromARGB(part(3), part(0), part(1), part(2));
  };
}

SlideElement _shape(
  String name, {
  int id = 1,
  Rect box = const Rect.fromLTWH(0, 0, 10, 10),
  double rotation = 0,
  String text = '',
  Color fill = _blue,
}) => ShapeElement(
  id: id,
  name: name,
  box: box,
  rotation: rotation,
  geometry: const PresetGeometry('rect'),
  fill: SolidFill(fill),
  text: TextBody(
    paragraphs: [
      TextParagraph(runs: [TextRun(text: text)]),
    ],
  ),
);

void main() {
  test('slide changes of 2010 and later are known by their names', () {
    String? kind(String effect) => _read(effect)?.kind;
    expect(kind('<p14:prism/>'), 'cube');
    expect(kind('<p14:prism isInverted="1"/>'), 'box');
    expect(kind('<p14:prism isContent="1"/>'), 'rotate');
    expect(kind('<p14:prism isContent="1" isInverted="1"/>'), 'orbit');
    expect(kind('<p159:morph option="byObject"/>'), 'morph');
    final curl = _read('<p15:prstTrans prst="pageCurlDouble" invX="1"/>')!;
    expect((curl.kind, curl.direction), ('pageCurlDouble', 'r'));
    final shred = _read('<p14:shred pattern="rectangle" dir="out"/>')!;
    expect((shred.option, shred.direction), ('rectangle', 'out'));
  });

  test('each one in space goes from the old slide to the new one', () async {
    final slides = [
      for (final colour in [_red, _blue])
        await _drawn(160, 90, (c) => c.drawColor(colour, BlendMode.src)),
    ];
    for (final kind in spaceChanges) {
      for (final way in ['', 'l', 'r', 'u', 'd', 'in', 'out', 'horz', 'vert']) {
        final by = SlideChange(kind, direction: way, duration: 1000);
        for (final (share, whole) in [(0.0, _red), (0.5, null), (1.0, _blue)]) {
          final image = await _drawn(200, 130, (c) {
            // As the player does for those that move only the content.
            if (contentChanges.contains(kind)) {
              c.drawRect(_slide, Paint()..color = share < 0.5 ? _red : _blue);
            }
            paintTransition(c, _slide, by, share, slides[0], slides[1]);
          });
          final colour = await _colours(image);
          final what = '$kind $way at $share';
          for (final (x, y) in [(10.0, 60.0), (190.0, 60.0), (90.0, 120.0)]) {
            expect(colour(x, y).a, 0, reason: '$what: beside the slide');
          }
          for (final (x, y) in [(41.0, 37.0), (103.0, 67.0), (161.0, 93.0)]) {
            final seen = colour(x, y);
            expect(seen.a, greaterThan(0.99), reason: '$what: a hole');
            if (whole == null) continue;
            expect(seen.r, closeTo(whole.r, 0.02), reason: what);
            expect(seen.b, closeTo(whole.b, 0.02), reason: what);
          }
          image.dispose();
        }
      }
    }
  });

  test('Morph: which shape is which on the next slide', () {
    final title = _shape('Title 1', id: 2, text: 'Water');
    final sun = _shape('!!sun', id: 3), box = _shape('Box', id: 4);
    final said = _shape('Text 7', id: 7, text: 'Rain');
    final gone = _shape('Gone', id: 9);
    final title2 = _shape('Title 1', id: 2, text: 'Ice');
    final sun2 = _shape('!!sun', id: 30), box2 = _shape('Box', id: 40);
    final said2 = _shape('Other', id: 70, text: 'Rain');
    final fresh = _shape('Fresh', id: 90);
    expect(
      SlideMorph.pairs(
        [title, sun, box, said, gone],
        [fresh, said2, box2, sun2, title2],
      ),
      [
        (gone, null),
        (null, fresh),
        (said, said2),
        (box, box2),
        (sun, sun2),
        (title, title2),
      ],
    );
    // A name with !! only fits the same one.
    expect(SlideMorph.pairs([sun], [_shape('sun', id: 3)]), hasLength(2));
  });

  test('Morph: half way in place, size and turn, as solid as before', () async {
    final from = _shape(
      'A',
      box: const Rect.fromLTWH(0, 0, 200000, 200000),
      rotation: 350,
    );
    final to = _shape(
      'A',
      box: const Rect.fromLTWH(1000000, 400000, 400000, 200000),
      rotation: 10,
    );
    final deck = Deck(
      size: const Size(1600000, 900000),
      images: const {},
      slides: [
        for (final e in [from, to])
          SlideModel(background: const SolidFill(_red), elements: [e]),
      ],
    );
    final images = SlideImages();
    final morph = SlideMorph(
      deck,
      from: 0,
      to: 1,
      seen: [from],
      next: [to],
      images: images,
      fonts: const FontChoice(),
      px: 1e-4,
    );
    // Now from 500000 to 800000 across and 200000 to 400000 down, not turned.
    final colour = await _colours(
      await _drawn(160, 90, (c) => morph.paint(c, 1e-4, 0.5)),
    );
    for (final (x, y) in [(52.0, 22.0), (78.0, 22.0), (52.0, 38.0)]) {
      expect(colour(x, y).b, greaterThan(0.98), reason: '$x, $y');
      expect(colour(x, y).r, lessThan(0.02), reason: '$x, $y');
    }
    for (final (x, y) in [(47.0, 30.0), (83.0, 30.0), (65.0, 17.0)]) {
      expect(colour(x, y), _red, reason: '$x, $y');
    }
    morph.dispose();
  });
}
