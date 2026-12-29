// Draws moments of animations and slide changes as strips of pictures:
//   PPTX=file.pptx SLIDE=1 OUT=strip.png flutter test tool/frames_test.dart
// Each row is a step: at its start, and then after shares of its time.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pptxed/pptxed.dart';
import 'package:pptxed/src/slide_change.dart';
import 'package:pptxed/src/slide_morph.dart';
import 'package:pptxed/src/slide_stage.dart';
import 'package:pptxed/src/slide_timeline.dart';

Future<void> fonts() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final MapEntry(key: family, value: files) in {
    'Carlito': ['Carlito'],
    'Liberation Sans': ['LiberationSans'],
    'Liberation Serif': ['LiberationSerif'],
    'Noto Sans Arabic': ['NotoSansArabic'],
  }.entries) {
    final loader = FontLoader('packages/pptxed/$family');
    for (final f in files) {
      for (final w in ['Regular', 'Bold']) {
        loader.addFont(
          File('lib/fonts/$f-$w.ttf').readAsBytes().then(ByteData.sublistView),
        );
      }
    }
    await loader.load();
  }
}

void main() {
  test('strips', () async {
    await fonts();
    final env = Platform.environment;
    final jobs = (env['JOBS'] ?? '').split(';').where((j) => j.isNotEmpty);
    for (final job in jobs) {
      final [file, slide, out] = job.split('|');
      final deck = parsePptx(File(file).readAsBytesSync());
      final index = int.parse(slide) - 1;
      const width = 300.0;
      final px = width / deck.size.width;
      final high = deck.size.height * px;
      final images = SlideImages();
      await images.prepare(deck, index, px);
      if (index > 0) await images.prepare(deck, index - 1, px);
      final stage = SlideStage(deck, index, images, const FontChoice());
      final slideOf = deck.slides[index];
      final rows = <List<void Function(ui.Canvas)>>[];
      const shares = [0.0, 0.2, 0.4, 0.6, 0.8, 1.0];
      if (slideOf.transition case final t?) {
        stdout.writeln(
          '${file.split('/').last} $slide: ${t.kind} ${t.direction} '
          '${t.option} ${t.duration} ${t.sound}',
        );
        final from = index > 0
            ? SlideStage(deck, index - 1, images, const FontChoice())
            : null;
        ui.Image drawn(void Function(ui.Canvas) draw) {
          final recorder = ui.PictureRecorder();
          draw(ui.Canvas(recorder));
          return recorder.endRecording().toImageSync(
            width.round(),
            high.round(),
          );
        }

        final old = drawn(
          (c) => from == null
              ? c.drawColor(const ui.Color(0xFF305080), ui.BlendMode.src)
              : from.paint(c, px, const []),
        );
        final next = drawn((c) => stage.paint(c, px, const []));
        final morph = t.kind != 'morph' || from == null
            ? null
            : SlideMorph(
                deck,
                from: index - 1,
                to: index,
                seen: from.seen(const []),
                next: stage.seen(const []),
                images: images,
                fonts: const FontChoice(),
                px: px,
              );
        rows.add([
          for (final s in shares)
            if (morph != null)
              (c) => morph.paint(c, px, s)
            else
              (c) => paintTransition(
                c,
                ui.Rect.fromLTWH(0, 0, width, high),
                t,
                s,
                old,
                next,
              ),
        ]);
      }
      if (slideOf.timing case final timing?) {
        final line = SlideTimeline(timing);
        var now = 0.0;
        void add(String what) {
          var end = now;
          while (line.moving(end) && end < now + 20000) {
            end += 50;
          }
          final sounds = line.sounds(end).map((s) => s.runtimeType);
          stdout.writeln('  $what ${(end - now).round()} ms $sounds');
          final row = <void Function(ui.Canvas)>[];
          for (final s in shares) {
            final applied = line.at(now + (end - now) * s);
            row.add((c) => stage.paint(c, px, applied));
          }
          rows.add(row);
          now = end + 100;
        }

        line.begin(0);
        add('start');
        while (line.hasNext && rows.length < 9) {
          line.next(now);
          add('step');
        }
        for (final shape in timing.triggered.keys.take(3)) {
          line.trigger(shape, now);
          add('trigger $shape');
        }
      }
      final recorder = ui.PictureRecorder();
      final c = ui.Canvas(recorder)
        ..drawColor(const ui.Color(0xFF888888), ui.BlendMode.src);
      for (final (y, row) in rows.indexed) {
        for (final (x, draw) in row.indexed) {
          c
            ..save()
            ..translate(x * (width + 6), y * (high + 6));
          draw(c);
          c.restore();
        }
      }
      if (rows.isEmpty) continue;
      final image = await recorder.endRecording().toImage(
        (shares.length * (width + 6)).round(),
        (rows.length * (high + 6)).round(),
      );
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File(out).writeAsBytesSync(png!.buffer.asUint8List());
    }
  });
}
