import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/rendering.dart' show Matrix4;

import 'slide_timing.dart';

// Slide changes with depth, close to PowerPoint's. The slide lies at z = 0,
// its middle at (0, 0); what comes nearer to the class has a greater z.

/// The slide changes that are drawn here.
const spaceChanges = {
  'cube', 'box', 'rotate', 'orbit', 'flip', 'switch', 'gallery', 'conveyor', //
  'ferris', 'doors', 'window', 'flythrough', 'warp', 'flash', 'reveal',
  'fallOver', 'pageCurlSingle', 'pageCurlDouble', 'peelOff', 'curtains',
  'drape', 'wind', 'airplane', 'origami', 'crush', 'fracture', 'shred',
  'vortex', 'honeycomb', 'glitter', 'ripple',
};

/// Changes that move only what lies on the slides: the backgrounds stay, and
/// one fades into the other.
const contentChanges = {
  'pan', 'ferris', 'conveyor', 'rotate', 'orbit', 'window', 'flythrough', //
};

/// Draws the slide change [by], one of [spaceChanges], after [t] (0..1) of its
/// time.
void paintInSpace(
  Canvas c,
  Rect area,
  SlideChange by,
  double t,
  Image from,
  Image to,
) {
  final s = _Space(c, area);
  final w = s.w, h = s.h;
  final way = by.direction;
  final e = _smooth(t), arc = math.sin(math.pi * t);
  // Which way things go: 1 is to the right, or down.
  final side = way.contains('r') || way.contains('d') ? 1.0 : -1.0;
  final upright = way.contains('u') || way.contains('d');

  void slide(Image image) => s.flat(image, Matrix4.identity());

  /// Two slides with places of their own, the farther one first.
  void both(Matrix4 a, Matrix4 b, {required bool fromInFront, double dim = 0}) {
    void old() => s.flat(from, a, light: 1 - dim * e);
    void next() => s.flat(to, b, light: 1 - dim * (1 - e));
    fromInFront ? next() : old();
    fromInFront ? old() : next();
  }

  /// [first] in the first half of the time, [second] in the other one: each
  /// is given how far apart its pieces are (0 whole .. 1 gone).
  void halves(void Function(Image, double) pieces) =>
      t < 0.5 ? pieces(from, t * 2) : pieces(to, 2 - t * 2);

  switch (by.kind) {
    case 'cube' || 'rotate' || 'box' || 'orbit':
      // Two sides of a cube, seen from outside or from inside.
      final inside = by.kind == 'box' || by.kind == 'orbit';
      final half = (upright ? h : w) / 2 * (inside ? 1 : -1);
      final sign = (upright ? -side : side) * (inside ? -1 : 1);
      Matrix4 turned(double quarters) {
        final m = _moved(0, 0, half - (inside ? 0 : w * 0.3 * arc));
        final angle = quarters * math.pi / 2;
        upright ? m.rotateX(angle) : m.rotateY(angle);
        return m..multiply(_moved(0, 0, -half));
      }
      both(
        turned(sign * e),
        turned(-sign * (1 - e)),
        fromInFront: e < 0.5,
        dim: 0.5,
      );
    case 'flip':
      final m = _moved(0, 0, -w * 0.25 * arc);
      final angle = math.pi * (e < 0.5 ? e : e - 1);
      upright ? m.rotateX(-side * angle) : m.rotateY(side * angle);
      s.flat(e < 0.5 ? from : to, m, light: 1 - 0.4 * arc);
    case 'switch':
      Matrix4 card(double behind, double to) =>
          _moved(to * w * 0.6 * arc, 0, -w * 0.8 * behind)
            ..rotateY(to * 0.6 * arc);
      both(card(e, side), card(1 - e, -side), fromInFront: e < 0.5, dim: 0.4);
    case 'gallery':
      Matrix4 hung(double at) =>
          _moved(at * w * 1.05, 0, -at.abs() * w * 0.5)
            ..rotateY(-at * math.pi / 3);
      both(hung(side * e), hung(-side * (1 - e)), fromInFront: e < 0.5);
    case 'conveyor':
      Matrix4 carried(double at) =>
          _moved(at * w * 1.1, 0, -w * 0.25 * arc)..rotateY(at * 0.35);
      both(carried(side * e), carried(-side * (1 - e)), fromInFront: e < 0.5);
    case 'ferris':
      Matrix4 hanging(double at) => _moved(0, w * 1.1, 0)
        ..rotateZ(at * 1.2)
        ..multiply(_moved(0, -w * 1.1, 0));
      both(hanging(side * e), hanging(-side * (1 - e)), fromInFront: true);
    case 'doors' || 'window':
      // Two halves turn round their outer edges: doors open towards the
      // class, a window away from it.
      s.flat(
        to,
        _moved(0, 0, -w * 0.7 * (1 - e)),
        light: 0.3 + 0.7 * e,
        opacity: by.kind == 'window' ? e : 1,
      );
      final lying = way.startsWith('horz');
      final open = (by.kind == 'doors' ? -1 : 1) * e * math.pi * 0.55;
      for (final edge in [-1.0, 1.0]) {
        final Matrix4 m;
        if (lying) {
          m = _moved(0, edge * h / 2, 0)..rotateX(edge * open);
          m.multiply(_moved(0, -edge * h / 2, 0));
        } else {
          m = _moved(edge * w / 2, 0, 0)..rotateY(-edge * open);
          m.multiply(_moved(-edge * w / 2, 0, 0));
        }
        final first = edge < 0 ? 0.0 : 0.5;
        s.flat(
          from,
          m,
          part: lying
              ? Rect.fromLTWH(0, first, 1, 0.5)
              : Rect.fromLTWH(first, 0, 0.5, 1),
          light: 1 - 0.4 * e,
          opacity: 1 - _smooth(_from(t, 0.6)),
        );
      }
    case 'flythrough' || 'warp':
      final out = way == 'out';
      final near = s.eye * 0.6, far = -s.eye * 1.5;
      s
        ..flat(from, _moved(0, 0, (out ? far : near) * e), opacity: 1 - e)
        ..flat(to, _moved(0, 0, (out ? near : far) * (1 - e)), opacity: e);
    case 'flash':
      final white = t < 0.2 ? t / 0.2 : 1 - _from(t, 0.2);
      slide(t < 0.2 ? from : to);
      c.drawRect(area, Paint()..color = Color.fromRGBO(255, 255, 255, white));
    case 'reveal':
      final shift = side * w * 0.05;
      final black = by.option == 'black';
      final gone = black ? _smooth(math.min(1, t * 2)) : e;
      final there = black ? _smooth(_from(t, 0.5)) : 1.0;
      s
        ..flat(to, _moved(-shift * (1 - e), 0, 0), opacity: there)
        ..flat(from, _moved(shift * e, 0, 0), opacity: 1 - gone);
    case 'fallOver':
      slide(to);
      final fall = t * t * t;
      final m = _moved(0, h / 2, 0)..rotateX(fall * math.pi / 2);
      m
        ..rotateZ(side * 0.1 * fall)
        ..multiply(_moved(0, -h / 2, 0));
      if (fall < 0.98) s.flat(from, m, light: 1 - 0.6 * fall);
    case 'pageCurlSingle' || 'peelOff':
      slide(to);
      final peeled = by.kind == 'peelOff';
      s.faces(
        from,
        s.grid(60, 34),
        (_, x, y) => s.curled(x, y, e, -side, peeled ? 0.6 : 0.25),
        back: peeled ? 0.75 : 0.85,
      );
    case 'pageCurlDouble':
      // A book: half of the old slide turns over and has the next one behind.
      s
        ..flat(to, Matrix4.identity(), part: _half(-side))
        ..flat(from, Matrix4.identity(), part: _half(side))
        ..faces(from, s.grid(30, 20, only: _half(-side)), (_, x, y) {
          final d = x.abs() / (w / 2);
          final angle =
              math.pi * e + 0.9 * math.sin(math.pi * e) * (0.5 - d) * d;
          return _P(
            -side * x.abs() * math.cos(angle),
            y,
            x.abs() * math.sin(angle),
          );
        }, behind: to);
    case 'curtains':
      slide(to);
      for (final edge in [-1.0, 1.0]) {
        s.faces(from, s.grid(45, 6, only: _half(edge)), (_, x, y) {
          final d = w / 2 - x.abs(); // from the outer edge
          final gathered = d * (1 - 0.8 * e) - w * 0.15 * e * e;
          final folds = math.sin(d / w * math.pi * 22);
          return _P(
            edge * (w / 2 - gathered),
            y,
            w * 0.035 * math.min(1, t * 5) * folds,
          );
        });
      }
    case 'drape':
      slide(to);
      s.faces(from, s.grid(48, 27), (_, x, y) {
        final p = (t * 1.6 - 0.6 * (y / h + 0.5)).clamp(0.0, 1.0);
        return _P(
          x + side * 1.3 * w * p * p,
          y - h * 0.1 * p,
          w * 0.05 * math.sin(math.pi * p) * math.sin(x / w * 20 + t * 9),
        );
      });
    case 'wind':
      slide(to);
      s.faces(from, s.grid(48, 27), (_, x, y) {
        final behind = 0.5 - side * x / w;
        final p = (t * 1.7 - 0.7 * behind).clamp(0.0, 1.0);
        final flutter = math.min(1, t * 5) * (0.3 + behind);
        return _P(
          x + side * 1.4 * w * p * p,
          y + h * 0.04 * flutter * math.sin(behind * 5 - t * 14),
          w * 0.05 * flutter * math.sin(behind * 8 - t * 16 + y / h * 2),
        );
      });
    case 'airplane' || 'origami':
      // Folded to a dart, or a bird with wings, that flies off.
      slide(to);
      final bird = by.kind == 'origami';
      final f = _smooth(math.min(1, t / 0.45)), fly = _from(t, 0.4);
      final small = 1 - 0.55 * f;
      s.faces(from, s.grid(40, 24), (_, x, y) {
        final along = side * x / w + 0.5; // 0 the tail .. 1 the nose
        final slim = bird ? (2 * along - 1).abs() : along;
        final px = x * small, py = y * (1 - 0.9 * f * slim) * small;
        final wing = bird
            ? x.abs() * 0.9 * math.sin(t * math.pi * 7)
            : y.abs() * 1.1;
        return _turned(px, py, wing * f * small, rz: -side * 0.35 * fly) +
            _P(
              side * w * 1.3 * fly * fly,
              -h * 0.6 * math.sin(fly * 2),
              -w * 0.4 * fly,
            );
      });
    case 'crush':
      slide(to);
      final p = _smooth(math.min(1, t / 0.65)), fall = _from(t, 0.65);
      final k = 1 - 0.8 * p;
      double fold(double a, double b) =>
          (math.sin(a * 9 + b * 4) * math.cos(b * 11 - a * 5)).abs() * 2 - 1;
      s.faces(from, s.grid(48, 30), (_, x, y) {
        final a = x / w * 2, b = y / h * 2;
        return _P(
          x * k + w * 0.05 * p * fold(b, a),
          y * k + w * 0.05 * p * fold(a + 1, b) + h * 1.1 * fall * fall,
          w * 0.09 * p * fold(a, b + 2),
        );
      });
    case 'fracture':
      slide(to);
      final shards = s.shards(12, 7);
      s.faces(from, shards, (i, x, y) {
        final at = _middle(shards[i]);
        final p = _from(t, 0.35 * at.distance / w + 0.1 * _dice(i, 1));
        final turn = p * p * 5;
        return _turned(
              x - at.dx,
              y - at.dy,
              0,
              rx: turn * (_dice(i, 2) - 0.5),
              ry: turn * (_dice(i, 3) - 0.5),
              rz: turn * (_dice(i, 4) - 0.5),
            ) +
            _P(
              at.dx * (1 + p * p),
              at.dy * (1 + 0.4 * p) + h * 1.3 * p * p,
              w * 0.4 * p * p * _dice(i, 5),
            );
      });
    case 'shred':
      final pieces = by.option == 'rectangle' ? s.grid(16, 9) : s.grid(28, 1);
      final towards = way == 'out' ? -1 : 1;
      halves(
        (image, apart) => s.faces(image, pieces, (i, x, y) {
          final at = _middle(pieces[i]), p = apart * apart;
          return _turned(
                x - at.dx,
                y - at.dy,
                0,
                ry: p * math.pi * (_dice(i, 1) * 2 - 1),
              ) +
              _P(
                at.dx * (1 + p),
                at.dy * (1 + p * 0.6),
                towards * w * 1.1 * p * (_dice(i, 2) - 0.2),
                1 - p * apart,
              );
        }),
      );
    case 'vortex':
      final pieces = s.grid(32, 18);
      halves(
        (image, apart) => s.faces(image, pieces, (i, x, y) {
          final at = _middle(pieces[i]);
          final late = 0.4 * (0.5 - side * (upright ? at.dy / h : at.dx / w));
          final p = _from(apart, late.clamp(0, 0.4));
          final angle = p * p * 5, spread = 1 + p * 0.5;
          final cos = math.cos(angle), sin = math.sin(angle);
          return _turned(x - at.dx, y - at.dy, 0, rx: p * 3, rz: angle) +
              _P(
                (at.dx * cos - at.dy * sin) * spread,
                (at.dx * sin + at.dy * cos) * spread,
                -w * 1.6 * p * p + w * 0.2 * p * _dice(i, 1),
                1 - p * p,
              );
        }),
      );
    case 'honeycomb':
      final pieces = s.hexagons(14);
      halves(
        (image, apart) => s.faces(image, pieces, (i, x, y) {
          final at = _middle(pieces[i]);
          final k = 1 - 0.35 * math.min(1, apart * 3);
          final near = 1 - 0.3 * _dice(i, 1);
          return _turned(
            at.dx + (x - at.dx) * k,
            at.dy + (y - at.dy) * k,
            s.eye * 0.75 * apart * apart * near,
            rz: (t < 0.5 ? 0.7 : -0.7) * apart * apart,
          ).faded(1 - apart * apart * apart);
        }),
      );
    case 'glitter':
      // Small tiles that turn over, one after the other.
      final pieces = by.option == 'hexagon' ? s.hexagons(24) : s.diamonds(24);
      final turned = [
        for (final (i, piece) in pieces.indexed)
          _from(
            t,
            0.65 *
                    (0.5 +
                            side *
                                (upright
                                    ? _middle(piece).dy / h
                                    : _middle(piece).dx / w))
                        .clamp(0.0, 1.0) +
                0.1 * _dice(i, 1),
            0.25,
          ),
      ];
      for (final (image, first) in [(from, true), (to, false)]) {
        final seen = [
          for (final (i, p) in turned.indexed)
            if ((p < 0.5) == first) i,
        ];
        s.faces(image, [for (final i in seen) pieces[i]], (k, x, y) {
          final i = seen[k], at = _middle(pieces[i]);
          final angle = math.pi * (first ? turned[i] : turned[i] - 1);
          return _turned(x - at.dx, y - at.dy, 0, ry: angle) +
              _P(at.dx, at.dy, 0);
        });
      }
    case 'ripple':
      final middle = Offset(
        way.contains('l')
            ? -w / 2
            : way.contains('r')
            ? w / 2
            : 0,
        way.contains('u')
            ? -h / 2
            : way.contains('d')
            ? h / 2
            : 0,
      );
      final reach = Offset(w / 2 + middle.dx.abs(), h / 2 + middle.dy.abs());
      final front = t * (reach.distance + w * 0.3);
      final waves = s.grid(64, 36);
      for (final image in [from, to]) {
        s.faces(image, waves, (_, x, y) {
          final behind = front - (Offset(x, y) - middle).distance;
          final wave =
              math.exp(-math.pow(behind / (w * 0.2), 2)) *
              math.sin(behind / (w * 0.025)) *
              arc;
          final there = image == from ? 1.0 : (behind / (w * 0.15));
          return _P(x, y, w * 0.012 * wave, there.clamp(0, 1));
        });
      }
  }
}

/// Slowly off, slowly there.
double _smooth(double t) => t * t * (3 - 2 * t);

/// How far (0..1) something is that starts at [start] and lasts [length]: the
/// rest of the time when it is not given.
double _from(double t, double start, [double? length]) =>
    ((t - start) / (length ?? (1 - start))).clamp(0.0, 1.0);

/// The left half of a slide ([side] -1) or the right one.
Rect _half(double side) => Rect.fromLTWH(side < 0 ? 0 : 0.5, 0, 0.5, 1);

/// The same "chance" (0..1) for piece [i] in every frame.
double _dice(int i, int which) {
  final x = math.sin(i * 12.9898 + which * 78.233) * 43758.5453;
  return x - x.floorToDouble();
}

Offset _middle(List<Offset> piece) =>
    piece.reduce((a, b) => a + b) / piece.length.toDouble();

Matrix4 _moved(double x, double y, double z) =>
    Matrix4.translationValues(x, y, z);

/// A point turned about the slide's middle: about x, then y, then z.
_P _turned(
  double x,
  double y,
  double z, {
  double rx = 0,
  double ry = 0,
  double rz = 0,
}) {
  (y, z) = (
    y * math.cos(rx) - z * math.sin(rx),
    y * math.sin(rx) + z * math.cos(rx),
  );
  (x, z) = (
    x * math.cos(ry) + z * math.sin(ry),
    z * math.cos(ry) - x * math.sin(ry),
  );
  return _P(
    x * math.cos(rz) - y * math.sin(rz),
    x * math.sin(rz) + y * math.cos(rz),
    z,
  );
}

/// A point in space, and how much of the slide is seen there (0..1).
class _P {
  const _P(this.x, this.y, this.z, [this.seen = 1]);
  final double x, y, z, seen;

  _P operator +(_P o) => _P(x + o.x, y + o.y, z + o.z, seen * o.seen);
  _P faded(double seen) => _P(x, y, z, seen);
}

class _Space {
  _Space(this.c, this.area);

  final Canvas c;
  final Rect area;
  double get w => area.width;
  double get h => area.height;

  /// How far away the eye is.
  double get eye => w * 1.5;

  /// The [part] (0..1) of a slide, stiff, brought to its place by [place].
  void flat(
    Image image,
    Matrix4 place, {
    Rect part = const Rect.fromLTWH(0, 0, 1, 1),
    double light = 1,
    double opacity = 1,
  }) {
    if (opacity <= 0) return;
    Rect of(double width, double height) => Rect.fromLTWH(
      part.left * width,
      part.top * height,
      part.width * width,
      part.height * height,
    );
    final grey = (light * 255).round().clamp(0, 255);
    c
      ..save()
      ..translate(area.center.dx, area.center.dy)
      ..transform(
        (Matrix4.identity()
              ..setEntry(3, 2, -1 / eye)
              ..multiply(place))
            .storage,
      )
      ..drawImageRect(
        image,
        of(image.width.toDouble(), image.height.toDouble()),
        of(w, h).translate(-w / 2, -h / 2),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, opacity)
          ..colorFilter = grey == 255
              ? null
              : ColorFilter.mode(
                  Color.fromARGB(255, grey, grey, grey),
                  BlendMode.modulate,
                ),
      )
      ..restore();
  }

  /// A slide cut in [pieces], each corner brought to its place by [place], lit
  /// from the front. Where its back is seen it is paper, [back] white (0..1),
  /// or the picture [behind].
  void faces(
    Image image,
    List<List<Offset>> pieces,
    _P Function(int piece, double x, double y) place, {
    double back = 0,
    Image? behind,
  }) {
    final all = <({double depth, bool away, double light, int at})>[];
    final corners = <List<_P>>[];
    for (final (i, piece) in pieces.indexed) {
      final p = [for (final o in piece) place(i, o.dx, o.dy)];
      corners.add(p);
      // Behind the eye, or nothing left to see.
      if (p.any((p) => p.z > eye * 0.95) || p.every((p) => p.seen <= 0)) {
        continue;
      }
      final a = p[1] + _P(-p[0].x, -p[0].y, -p[0].z);
      final b = p[2] + _P(-p[0].x, -p[0].y, -p[0].z);
      final nx = a.y * b.z - a.z * b.y;
      final ny = a.z * b.x - a.x * b.z;
      final nz = a.x * b.y - a.y * b.x;
      final length = math.sqrt(nx * nx + ny * ny + nz * nz);
      final facing = length == 0 ? 1.0 : nz / length;
      all.add((
        depth: p.fold(0.0, (sum, p) => sum + p.z) / p.length,
        away: facing < 0,
        light: 0.45 + 0.55 * facing.abs(),
        at: i,
      ));
    }
    all.sort((a, b) => a.depth.compareTo(b.depth));

    void draw(bool Function(bool away) which, Image? picture, double veil) {
      final spots = <double>[], uv = <double>[];
      final colours = <int>[], order = <int>[];
      for (final f in all) {
        if (!which(f.away)) continue;
        final first = spots.length ~/ 2;
        for (final (k, p) in corners[f.at].indexed) {
          final o = pieces[f.at][k];
          final size = eye / (eye - p.z);
          spots
            ..add(area.center.dx + p.x * size)
            ..add(area.center.dy + p.y * size);
          if (picture != null) {
            final x = picture == behind ? -o.dx : o.dx;
            uv
              ..add((x / w + 0.5) * picture.width)
              ..add((o.dy / h + 0.5) * picture.height);
          }
          final grey = (f.light * 255).round();
          final alpha = (p.seen * veil * 255).round().clamp(0, 255);
          colours.add(alpha << 24 | grey << 16 | grey << 8 | grey);
          if (k > 1) order.addAll([first, first + k - 1, first + k]);
        }
      }
      if (order.isEmpty) return;
      c.drawVertices(
        Vertices.raw(
          VertexMode.triangles,
          Float32List.fromList(spots),
          textureCoordinates: picture == null ? null : Float32List.fromList(uv),
          colors: Int32List.fromList(colours),
          indices: Uint16List.fromList(order),
        ),
        picture == null ? BlendMode.dst : BlendMode.modulate,
        picture == null
            ? Paint()
            : (Paint()
                ..shader = ImageShader(
                  picture,
                  TileMode.decal,
                  TileMode.decal,
                  _asItIs,
                  filterQuality: FilterQuality.medium,
                )),
      );
    }

    if (behind != null) {
      draw((away) => !away, image, 1);
      draw((away) => away, behind, 1);
    } else {
      draw((_) => true, image, 1);
      if (back > 0) draw((away) => away, null, back);
    }
  }

  static final _asItIs = Matrix4.identity().storage;

  /// A page that rolls up from the edge on the side of [first] (its corner at
  /// the bottom before the rest, the more so the greater [slant]) and leaves
  /// over the other edge.
  _P curled(double x, double y, double e, double first, double slant) {
    final cos = math.cos(slant), sin = math.sin(slant), r = w * 0.07;
    final along = first * x * cos + y * sin, across = y * cos - first * x * sin;
    final reach = w / 2 * cos + h / 2 * sin;
    final line = reach - e * (2 * reach + math.pi * r);
    final d = along - line;
    if (d <= 0) return _P(x, y, 0);
    final angle = math.min(math.pi, d / r);
    final now = line + r * math.sin(angle) - math.max(0, d - math.pi * r);
    return _P(
      first * (now * cos - across * sin),
      now * sin + across * cos,
      r * (1 - math.cos(angle)),
    );
  }

  /// The slide (or [only] a part of it, 0..1) in [cols] by [rows] pieces.
  List<List<Offset>> grid(
    int cols,
    int rows, {
    Rect only = const Rect.fromLTWH(0, 0, 1, 1),
  }) {
    Offset at(int x, int y) => Offset(
      (only.left + only.width * x / cols - 0.5) * w,
      (only.top + only.height * y / rows - 0.5) * h,
    );
    return [
      for (var y = 0; y < rows; y++)
        for (var x = 0; x < cols; x++)
          [at(x, y), at(x + 1, y), at(x + 1, y + 1), at(x, y + 1)],
    ];
  }

  /// Splinters: a grid with crooked corners, each field cut in two.
  List<List<Offset>> shards(int cols, int rows) {
    Offset at(int x, int y) {
      final i = y * (cols + 1) + x;
      final dx = x == 0 || x == cols ? 0 : _dice(i, 7) - 0.5;
      final dy = y == 0 || y == rows ? 0 : _dice(i, 8) - 0.5;
      return Offset(
        ((x + dx * 0.7) / cols - 0.5) * w,
        ((y + dy * 0.7) / rows - 0.5) * h,
      );
    }

    return [
      for (var y = 0; y < rows; y++)
        for (var x = 0; x < cols; x++) ...[
          [at(x, y), at(x + 1, y), at(x + 1, y + 1)],
          [at(x, y), at(x + 1, y + 1), at(x, y + 1)],
        ],
    ];
  }

  /// Hexagons, [across] of them side by side.
  List<List<Offset>> hexagons(int across) {
    final wide = w / across, r = wide / math.sqrt(3);
    return [
      for (var row = 0; row * r * 1.5 < h + r; row++)
        for (var i = 0; i <= across; i++)
          [
            for (var k = 0; k < 6; k++)
              Offset(
                -w / 2 +
                    (i + (row.isOdd ? 0.5 : 0)) * wide +
                    r * math.sin(k * math.pi / 3),
                -h / 2 + row * r * 1.5 - r * math.cos(k * math.pi / 3),
              ),
          ],
    ];
  }

  /// Squares on their corners, [across] of them side by side.
  List<List<Offset>> diamonds(int across) {
    final r = w / across / 2;
    return [
      for (var row = 0; row * r < h + r; row++)
        for (var i = 0; i <= across; i++)
          () {
            final at = Offset(
              -w / 2 + (i * 2 + (row.isOdd ? 1 : 0)) * r,
              -h / 2 + row * r,
            );
            return [
              at + Offset(0, -r),
              at + Offset(r, 0),
              at + Offset(0, r),
              at + Offset(-r, 0),
            ];
          }(),
    ];
  }
}
