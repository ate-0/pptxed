import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/rendering.dart' show Matrix4, MatrixUtils;

import 'slide_images.dart';
import 'slide_model.dart';
import 'slide_painter.dart';
import 'slide_stage.dart';
import 'slide_text.dart';

/// PowerPoint's Morph: what is on both slides goes from its old place, size and
/// turn to the new one, while its old look fades into the new one; the rest
/// fades out or in.
class SlideMorph {
  /// From what is [seen] on slide [from] to what is [next] on slide [to].
  SlideMorph(
    this.deck, {
    required int from,
    required int to,
    required Iterable<SlideElement> seen,
    required Iterable<SlideElement> next,
    required SlideImages images,
    required FontChoice fonts,
    required double px,
  }) : _old = _record((c) => paintBackdrop(c, deck, from, images)),
       _new = _record((c) => paintBackdrop(c, deck, to, images)) {
    _Look? look(SlideElement? e) => e == null
        ? null
        : _Look(
            e,
            areaOf(e, fonts),
            _record((c) => ElementPainter(c, images, fonts).element(e, px)),
          );
    for (final (a, b) in pairs(seen, next)) {
      _things.add((look(a), look(b)));
    }
  }

  final Deck deck;
  final Picture _old, _new;
  final List<(_Look?, _Look?)> _things = [];

  /// Which of [before] is which of [after]: first by a name that starts with
  /// "!!" (PowerPoint's way to say so), then the same object of a copied slide,
  /// the same text or picture, and last the same name. Those that go come
  /// first, then the new slide's from back to front.
  static List<(SlideElement?, SlideElement?)> pairs(
    Iterable<SlideElement> before,
    Iterable<SlideElement> after,
  ) {
    final left = [...before], to = [...after];
    final found = <SlideElement, SlideElement>{};
    bool marked(SlideElement e) => e.name.startsWith('!!');
    bool alike(SlideElement a, SlideElement b) =>
        a.runtimeType == b.runtimeType && !marked(a) && !marked(b);
    for (final same in <bool Function(SlideElement, SlideElement)>[
      (a, b) => marked(a) && a.name == b.name,
      (a, b) =>
          alike(a, b) && a.id == b.id && a.name == b.name && a.name.isNotEmpty,
      (a, b) => alike(a, b) && _says(a) != null && _says(a) == _says(b),
      (a, b) => alike(a, b) && a.name == b.name && a.name.isNotEmpty,
    ]) {
      for (final b in to) {
        if (found.containsKey(b)) continue;
        final i = left.indexWhere((a) => same(a, b));
        if (i >= 0) found[b] = left.removeAt(i);
      }
    }
    return [for (final a in left) (a, null), for (final b in to) (found[b], b)];
  }

  /// The text or the picture by which [e] is known.
  static String? _says(SlideElement e) => switch (e) {
    PictureElement(:final image) => image,
    ShapeElement(:final text?) => switch ([
      for (final p in text.paragraphs) p.runs.map((r) => r.text).join(),
    ].join('\n').trim()) {
      '' => null,
      final words => words,
    },
    _ => null,
  };

  /// Draws it [px] device pixels per EMU, after [share] of its time.
  void paint(Canvas c, double px, double share) {
    final t = share * share * (3 - 2 * share);
    c
      ..save()
      ..scale(px)
      ..clipRect(Offset.zero & deck.size)
      ..drawPicture(_old);
    _faded(c, Offset.zero & deck.size, t, _new);
    for (final (a, b) in _things) {
      if (a == null || b == null) {
        final one = (a ?? b)!;
        final there = a == null ? share * 2 - 1 : 1 - share * 2;
        _faded(c, one.area, there, one.picture);
        continue;
      }
      final from = a.element, to = b.element;
      final box = Rect.lerp(from.box, to.box, t)!;
      // The shorter way round.
      final turn = (to.rotation - from.rotation + 540) % 360 - 180;
      final rotation = from.rotation + turn * t;
      final before = _placing(from, box, rotation);
      final after = _placing(to, box, rotation);
      c.saveLayer(
        MatrixUtils.transformRect(
          before,
          a.area,
        ).expandToInclude(MatrixUtils.transformRect(after, b.area)),
        Paint(),
      );
      for (final (look, place, there) in [(a, before, 1 - t), (b, after, t)]) {
        c
          ..save()
          ..transform(place.storage);
        // Added up, what is the same in both stays as it is.
        _faded(c, look.area, there, look.picture, BlendMode.plus);
        c.restore();
      }
      c.restore();
    }
    c.restore();
  }

  /// Brings the drawing of [e] into [box], turned by [rotation] degrees.
  static Matrix4 _placing(SlideElement e, Rect box, double rotation) {
    double by(double now, double own) => own < 1 ? 1 : now / own;
    Matrix4 at(Offset p) => Matrix4.translationValues(p.dx, p.dy, 0);
    return at(box.center)
      ..rotateZ(rotation * math.pi / 180)
      ..multiply(
        Matrix4.diagonal3Values(
          by(box.width, e.box.width),
          by(box.height, e.box.height),
          1,
        ),
      )
      ..rotateZ(-e.rotation * math.pi / 180)
      ..multiply(at(-e.box.center));
  }

  static void _faded(
    Canvas c,
    Rect area,
    double there,
    Picture picture, [
    BlendMode blend = BlendMode.srcOver,
  ]) {
    if (there <= 0) return;
    c
      ..saveLayer(
        area,
        Paint()
          ..blendMode = blend
          ..color = Color.fromRGBO(0, 0, 0, math.min(1, there)),
      )
      ..drawPicture(picture)
      ..restore();
  }

  static Picture _record(void Function(Canvas) draw) {
    final recorder = PictureRecorder();
    draw(Canvas(recorder));
    return recorder.endRecording();
  }

  void dispose() {
    _old.dispose();
    _new.dispose();
    for (final (a, b) in _things) {
      a?.picture.dispose();
      b?.picture.dispose();
    }
  }
}

class _Look {
  _Look(this.element, this.area, this.picture);
  final SlideElement element;

  /// All that is drawn of it (EMU).
  final Rect area;
  final Picture picture;
}
