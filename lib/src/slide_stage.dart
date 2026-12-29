import 'dart:math' as math;
import 'dart:ui';

import 'slide_images.dart';
import 'slide_model.dart';
import 'slide_motion.dart';
import 'slide_painter.dart';
import 'slide_text.dart';
import 'slide_timeline.dart';
import 'slide_timing.dart';

/// A slide in parts, so that those with an animation can move while the rest
/// stays: what lies still between two moving shapes is one picture.
class SlideStage {
  SlideStage(this.deck, this.index, this.images, this.fonts) {
    final slide = deck.slides[index];
    final targets = <int, List<AnimationTarget>>{};
    for (final step in _steps) {
      _walk(step.root, (change) {
        final target = change.target;
        if (target != null) (targets[target.shape] ??= []).add(target);
      });
    }
    var still = <SlideElement>[];
    void rest() {
      if (still.isNotEmpty) _layers.add(_Still(still));
      still = [];
    }

    for (final e in slide.elements) {
      final media = slide.media[e.id];
      final video = media?.video ?? false;
      if (!video && (media?.hidden ?? false)) continue;
      final own = targets[e.id];
      if (own == null && !video) {
        still.add(e);
      } else {
        rest();
        final moving = _Moving(e, own ?? const [], fonts);
        _layers.add(moving);
        _moving[e.id!] = moving;
      }
    }
    rest();
    _hideWhatComesLater();
  }

  final Deck deck;
  final int index;
  final SlideImages images;
  final FontChoice fonts;

  /// The shapes whose video plays: [paint] leaves their place open.
  Set<int> videos = const {};
  final List<_Layer> _layers = [];
  final Map<int, _Moving> _moving = {};

  /// The backdrop, drawn at [_px].
  Picture? _backdrop;
  double _px = 0;

  Iterable<AnimationStep> get _steps =>
      deck.slides[index].timing?.all ?? const [];

  static void _walk(TimeNode n, void Function(Change) found) {
    if (n.change case final change?) found(change);
    for (final c in n.children) {
      _walk(c, found);
    }
  }

  /// What an animation brings in is not there before.
  void _hideWhatComesLater() {
    final seen = <_Part>{};
    for (final step in _steps) {
      _walk(step.root, (change) {
        if (change is! VisibilityChange) return;
        for (final part in _moving[change.target.shape]?.meant(change) ?? []) {
          if (seen.add(part as _Part)) part.atFirst = !change.visible;
        }
      });
    }
  }

  /// Whether [e] can be seen once [applied] was done.
  bool shows(SlideElement e, List<Applied> applied) {
    if (_isAway(e)) return false;
    final moving = _moving[e.id];
    if (moving == null) return true;
    var visible = moving.whole.atFirst;
    for (final (change, _) in applied) {
      if (change is VisibilityChange &&
          moving.meant(change).contains(moving.whole)) {
        visible = change.visible;
      }
    }
    return visible;
  }

  /// What can be seen once [applied] was done, back to front.
  Iterable<SlideElement> seen(List<Applied> applied) =>
      deck.slides[index].elements.where((e) => shows(e, applied));

  /// Whether [e] is only there while it plays, and does not.
  bool _isAway(SlideElement e) =>
      (deck.slides[index].media[e.id]?.hidden ?? false) &&
      !videos.contains(e.id);

  /// Draws the slide [px] device pixels per EMU, [applied] done to it: all of
  /// it, or only its [backdrop] or its [content].
  void paint(
    Canvas c,
    double px,
    List<Applied> applied, {
    bool backdrop = true,
    bool content = true,
  }) {
    if (px != _px) {
      forget();
      _px = px;
    }
    final whole = Offset.zero & deck.size;
    c
      ..save()
      ..scale(px)
      ..clipRect(whole);
    if (backdrop) {
      c.drawPicture(
        _backdrop ??= _record((c) => paintBackdrop(c, deck, index, images)),
      );
    }
    for (final layer in content ? _layers : const <_Layer>[]) {
      switch (layer) {
        case _Still():
          c.drawPicture(
            layer.picture ??= _record((c) {
              final painter = ElementPainter(c, images, fonts);
              for (final e in layer.elements) {
                painter.element(e, px);
              }
            }),
          );
        case _Moving():
          _paintMoving(c, layer, px, applied);
      }
    }
    c.restore();
  }

  static Picture _record(void Function(Canvas) draw) {
    final recorder = PictureRecorder();
    draw(Canvas(recorder));
    return recorder.endRecording();
  }

  void _paintMoving(Canvas c, _Moving layer, double px, List<Applied> applied) {
    final e = layer.element;
    if (_isAway(e)) return;
    final motions = {
      for (final part in [layer.whole, ...layer.parts])
        part: Motion(part.box, deck.size, visible: part.atFirst),
    };
    for (final a in applied) {
      final change = a.$1;
      if (change.target?.shape != e.id) continue;
      for (final part in layer.meant(change as ShapeChange)) {
        motions[part]!.apply(a);
      }
    }
    final whole = motions[layer.whole]!;
    if (!whole.visible) return;
    // shortcut: a video that an animation moves or fades is a picture until it
    // lies in its own place again, until the player's picture moves with it.
    if (videos.contains(e.id) && whole.home) {
      return ElementPainter(c, images, fonts, open: true).element(e, px);
    }
    _placed(c, whole, layer.whole.area, e.rotation, () {
      for (final part in layer.parts.isEmpty ? [layer.whole] : layer.parts) {
        final m = motions[part]!;
        if (!m.visible) continue;
        void draw() {
          if (whole.restyled || m.restyled) {
            var now = _restyled(e, whole);
            if (!identical(m, whole)) now = _restyled(now, m);
            part.paint(ElementPainter(c, images, fonts), now, px);
          } else {
            c.drawPicture(
              part.picture ??= _record(
                (c) => part.paint(ElementPainter(c, images, fonts), e, px),
              ),
            );
          }
        }

        identical(m, whole)
            ? draw()
            : _placed(c, m, part.area, e.rotation, draw);
      }
    });
  }

  /// Draws with [draw], moved and cut as [m] says.
  static void _placed(
    Canvas c,
    Motion m,
    Rect area,
    double turned,
    void Function() draw,
  ) {
    if (m.still) return draw();
    c.save();
    m.place(c, turned);
    final opacity = clipReveals(c, m, area);
    if (opacity > 0) {
      if (opacity < 1) {
        c.saveLayer(area, Paint()..color = Color.fromRGBO(0, 0, 0, opacity));
      }
      draw();
      if (opacity < 1) c.restore();
    }
    c.restore();
  }

  /// Lets go of every picture drawn so far.
  void forget() {
    _backdrop?.dispose();
    _backdrop = null;
    for (final layer in _layers) {
      switch (layer) {
        case _Still():
          layer.picture?.dispose();
          layer.picture = null;
        case _Moving(:final whole, :final parts):
          for (final part in [whole, ...parts]) {
            part.picture?.dispose();
            part.picture = null;
          }
      }
    }
  }
}

sealed class _Layer {}

class _Still extends _Layer {
  _Still(this.elements);
  final List<SlideElement> elements;
  Picture? picture;
}

/// A shape with animations: of all of it, or also of its paragraphs (then
/// [parts] has the shape without text first, and then its text in pieces).
class _Moving extends _Layer {
  _Moving(this.element, List<AnimationTarget> targets, FontChoice fonts)
    : whole = _Part(element.box, areaOf(element, fonts)) {
    final split = targets.any((t) => t.part != null || t.background);
    final e = element;
    if (!split || e is! ShapeElement) return;
    parts.add(_Part(e.box, whole.area, shape: true));
    final body = e.text;
    if (body == null) return;
    final boxes = [
      for (final b in paragraphBoxes(body, Offset.zero & e.box.size, fonts))
        b.shift(e.box.topLeft),
    ];
    // The pieces the animations speak of; paragraph by paragraph when those
    // overlap, and what none of them speaks of as one more.
    var ranges = {for (final t in targets) ?t.part}.toList()
      ..sort((a, b) => a.$1.compareTo(b.$1));
    for (var i = 1; i < ranges.length; i++) {
      if (ranges[i].$1 <= ranges[i - 1].$2) {
        ranges = [for (var p = 0; p < boxes.length; p++) (p, p)];
        break;
      }
    }
    bool animated(int p) => ranges.any((r) => p >= r.$1 && p <= r.$2);
    void add(List<int> paragraphs) {
      if (paragraphs.isEmpty) return;
      final box = paragraphs
          .map((p) => boxes[p])
          .reduce((a, b) => a.expandToInclude(b));
      parts.add(
        _Part(
          box,
          // Room for letters that reach out of their line.
          box.inflate(box.height / paragraphs.length * 0.15),
          paragraphs: paragraphs.toSet(),
        ),
      );
    }

    for (final (from, to) in ranges) {
      add([
        for (var p = math.max(0, from); p <= to && p < boxes.length; p++) p,
      ]);
    }
    add([
      for (var p = 0; p < boxes.length; p++)
        if (!animated(p)) p,
    ]);
  }

  final SlideElement element;
  final _Part whole;
  final List<_Part> parts = [];

  /// The parts that [change] is about.
  List<_Part> meant(ShapeChange change) {
    final target = change.target;
    if (parts.isEmpty) return [whole];
    if (target.background) return [parts.first];
    final range = target.part;
    if (range == null) return [whole];
    return [
      for (final part in parts)
        if (part.paragraphs?.any((p) => p >= range.$1 && p <= range.$2) ??
            false)
          part,
    ];
  }
}

/// All that is drawn of [e], with its turn, its outline and text that does
/// not fit in it.
Rect areaOf(SlideElement e, FontChoice fonts) {
  var own = Offset.zero & e.box.size;
  var edge = 0.0;
  if (e is ShapeElement) {
    edge = (e.outline?.widthEmu ?? 0) * 3;
    if (e.text case final text?) {
      for (final b in paragraphBoxes(text, own, fonts)) {
        own = own.expandToInclude(b);
      }
    }
  }
  final a = e.rotation * math.pi / 180;
  final cos = math.cos(a), sin = math.sin(a);
  final half = e.box.size.center(Offset.zero);
  Rect? out;
  for (final corner in [
    own.topLeft,
    own.topRight,
    own.bottomLeft,
    own.bottomRight,
  ]) {
    final p = corner - half;
    final at =
        e.box.center + Offset(p.dx * cos - p.dy * sin, p.dx * sin + p.dy * cos);
    final dot = Rect.fromPoints(at, at);
    out = out?.expandToInclude(dot) ?? dot;
  }
  return out!.inflate(edge);
}

class _Part {
  _Part(this.box, this.area, {this.shape = false, this.paragraphs});

  /// Where it lies, and all that is drawn of it (EMU).
  final Rect box, area;

  /// The shape without its text, or only these paragraphs; neither: all of it.
  final bool shape;
  final Set<int>? paragraphs;

  /// Whether it is there when the slide is shown.
  bool atFirst = true;
  Picture? picture;

  void paint(ElementPainter painter, SlideElement e, double px) =>
      painter.element(
        e,
        px,
        shape: paragraphs == null,
        text: !shape,
        only: paragraphs?.contains,
      );
}

/// [e] in the colours and letters that [m] gives it.
SlideElement _restyled(SlideElement e, Motion m) {
  if (e is! ShapeElement || !m.restyled) return e;
  Fill filled(Fill f, ColourOf part) => switch (f) {
    SolidFill(:final color) => SolidFill(m.recolour(color, part)),
    GradientFill() => GradientFill(
      [for (final (at, c) in f.stops) (at, m.recolour(c, part))],
      angle: f.angle,
      radial: f.radial,
    ),
    _ => f,
  };
  final line = e.outline;
  final text = e.text;
  return ShapeElement(
    id: e.id,
    name: e.name,
    box: e.box,
    rotation: e.rotation,
    flipH: e.flipH,
    flipV: e.flipV,
    link: e.link,
    geometry: e.geometry,
    fill: filled(e.fill, ColourOf.fill),
    outline: line?.copyWith(fill: filled(line.fill, ColourOf.line)),
    text: text == null
        ? null
        : TextBody(
            props: text.props,
            paragraphs: [
              for (final p in text.paragraphs)
                p.withRuns([
                  for (final r in p.runs)
                    r.restyled(
                      color: m.recolour(r.color, ColourOf.text),
                      bold: m.bold,
                      italic: m.italic,
                      underline: m.underline,
                    ),
                ]),
            ],
          ),
  );
}
