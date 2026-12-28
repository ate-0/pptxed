// Which fonts draw a PowerPoint's text: its own font where the device has it,
// else a bundled font made to its widths, else Carlito (Calibri's widths).
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:pptxed/src/slide_model.dart';
import 'package:pptxed/src/slide_text.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

const _sample = 'The quick brown fox jumps over the lazy dog, 0123456789.';
const _link = WebLink('https://example.com');

Future<void> _load(String family, List<String> files) async {
  final loader = FontLoader('${FontChoice.fontPackage}$family');
  for (final f in files) {
    loader.addFont(
      File('lib/fonts/$f').readAsBytes().then((b) => ByteData.view(b.buffer)),
    );
  }
  await loader.load();
}

/// How wide [_sample] is in [font] (slide units), laid out as a slide does.
double _width(String font, FontChoice fonts, {bool bold = false}) {
  final body = TextBody(
    props: const BodyProps(wrap: false),
    paragraphs: [
      TextParagraph(
        runs: [
          TextRun(
            text: _sample,
            sizePt: 24,
            bold: bold,
            font: font,
            link: _link,
          ),
        ],
      ),
    ],
  );
  final boxes = linkBoxes(body, const Rect.fromLTWH(0, 0, 9e6, 9e5), fonts);
  expect(boxes, isNotEmpty);
  return boxes.map((b) => b.$1.right).reduce((a, b) => a > b ? a : b) -
      boxes.map((b) => b.$1.left).reduce((a, b) => a < b ? a : b);
}

void main() {
  group('look-alikes', () {
    test('each PowerPoint font gets the bundled font made to its widths', () {
      expect(FontChoice.lookAlike('Calibri'), 'Carlito');
      expect(FontChoice.lookAlike('Calibri Light'), 'Carlito');
      expect(FontChoice.lookAlike('Arial'), 'Liberation Sans');
      expect(FontChoice.lookAlike('Helvetica'), 'Liberation Sans');
      expect(FontChoice.lookAlike('Times New Roman'), 'Liberation Serif');
      expect(FontChoice.lookAlike('Times'), 'Liberation Serif');
      expect(FontChoice.lookAlike('Courier New'), 'Liberation Mono');
      expect(FontChoice.lookAlike('Cambria'), 'Caladea');
    });

    test('names are matched whatever their case and spacing', () {
      expect(FontChoice.lookAlike(' TIMES  new roman '), 'Liberation Serif');
      expect(FontChoice.lookAlike('arial'), 'Liberation Sans');
    });

    test('a font without a look-alike gets Carlito', () {
      for (final f in ['Aptos', 'Segoe UI', 'Verdana', 'Wingdings', '']) {
        expect(FontChoice.lookAlike(f), 'Carlito', reason: f);
      }
    });
  });

  group('order of fonts', () {
    test('where device fonts are used: the deck\'s own font first', () {
      const fonts = FontChoice(deviceFonts: true);
      expect(fonts.family('Arial'), 'Arial');
      expect(fonts.fallback('Arial', 'Times New Roman'), [
        'packages/pptxed/Liberation Sans',
        'Times New Roman',
        'packages/pptxed/Carlito',
        'packages/pptxed/Noto Sans Arabic',
      ]);
      // Calibri's look-alike is Carlito: listed once.
      expect(fonts.fallback('Calibri'), [
        'packages/pptxed/Carlito',
        'packages/pptxed/Noto Sans Arabic',
      ]);
    });

    test('on Android (and in tests): straight to the look-alike', () {
      const fonts = FontChoice(deviceFonts: false);
      expect(fonts.family('Arial'), 'packages/pptxed/Liberation Sans');
      expect(fonts.fallback('Arial', 'Times New Roman'), [
        'packages/pptxed/Carlito',
        'packages/pptxed/Noto Sans Arabic',
      ]);
      expect(
        const FontChoice().family('Arial'),
        'packages/pptxed/Liberation Sans',
      );
    });
  });

  group('widths', () {
    setUpAll(() async {
      await _load('Carlito', ['Carlito-Regular.ttf', 'Carlito-Bold.ttf']);
      await _load('Liberation Sans', [
        'LiberationSans-Regular.ttf',
        'LiberationSans-Bold.ttf',
      ]);
      await _load('Liberation Serif', [
        'LiberationSerif-Regular.ttf',
        'LiberationSerif-Bold.ttf',
      ]);
      await _load('Liberation Mono', [
        'LiberationMono-Regular.ttf',
        'LiberationMono-Bold.ttf',
      ]);
      await _load('Caladea', ['Caladea-Regular.ttf', 'Caladea-Bold.ttf']);
    });

    const fonts = FontChoice(deviceFonts: false);

    test('Arial text takes the room of Liberation Sans', () {
      final arial = _width('Arial', fonts);
      expect(arial, closeTo(_width('Liberation Sans', fonts), 1));
    });

    test('each look-alike really is a different font', () {
      final widths = {
        for (final f in [
          'Calibri',
          'Arial',
          'Times New Roman',
          'Courier New',
          'Cambria',
        ])
          f: _width(f, fonts),
      };
      expect(widths.values.toSet(), hasLength(5), reason: '$widths');
    });

    test('bold uses the bundled bold face (wider than regular)', () {
      for (final f in ['Arial', 'Times New Roman', 'Calibri', 'Cambria']) {
        expect(
          _width(f, fonts, bold: true),
          greaterThan(_width(f, fonts)),
          reason: f,
        );
      }
    });

    test('a font with no look-alike takes Calibri\'s room', () {
      expect(_width('Aptos', fonts), closeTo(_width('Calibri', fonts), 1));
    });
  });
}
