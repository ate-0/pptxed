import 'dart:math' as math;
import 'dart:ui';

import 'formula.dart';
import 'slide_reveal.dart';
import 'slide_timeline.dart';
import 'slide_timing.dart';
import 'theme.dart';

/// How a shape (or a part of its text) looks at one moment, compared with how
/// it lies on the slide.
class Motion {
  /// For something lying in [box] on a slide of [slide] (both EMU).
  Motion(this.box, this.slide, {this.visible = true});

  final Rect box;
  final Size slide;

  bool visible;
  double opacity = 1;

  /// Its middle and its size where an animation set them, in shares of the
  /// slide.
  double? x, y, width, height;

  /// Degrees clockwise, and how far the top leans over (a share of the height).
  double turn = 0, lean = 0;

  /// Along a motion path, in shares of the slide.
  Offset moved = Offset.zero;
  double growX = 1, growY = 1;

  /// Wipes and the like, each with how far it is and whether it shows.
  final List<(String filter, double share, bool shows)> reveals = [];
  final List<(ColourChange, double)> colours = [];
  bool? bold, italic, underline;

  late final Map<String, double> _own = {
    'ppt_x': box.center.dx / slide.width,
    'ppt_y': box.center.dy / slide.height,
    'ppt_w': box.width / slide.width,
    'ppt_h': box.height / slide.height,
  };

  /// Whether it is drawn as it lies on the slide, only perhaps recoloured.
  bool get still =>
      opacity == 1 &&
      x == null &&
      y == null &&
      width == null &&
      height == null &&
      turn == 0 &&
      lean == 0 &&
      moved == Offset.zero &&
      growX == 1 &&
      growY == 1 &&
      reveals.isEmpty;

  /// Whether it lies where it lies on the slide, all of it to be seen: also
  /// after an animation that brought it there.
  bool get home {
    bool near(double? now, double own) =>
        now == null || (now - own).abs() < 1e-4;
    return opacity == 1 &&
        reveals.isEmpty &&
        near(x, _own['ppt_x']!) &&
        near(y, _own['ppt_y']!) &&
        near(width, _own['ppt_w']!) &&
        near(height, _own['ppt_h']!) &&
        near(turn % 360, 0) &&
        near(lean, 0) &&
        near(moved.distance, 0) &&
        near(growX, 1) &&
        near(growY, 1);
  }

  /// Whether its colours or its letters differ.
  bool get restyled =>
      colours.isNotEmpty || bold != null || italic != null || underline != null;

  void apply(Applied applied) {
    final (change, share) = applied;
    switch (change) {
      case VisibilityChange(visible: final v):
        visible = v;
      case ValueChange():
        _value(change, share);
      case FilterChange(:final filter, :final shows):
        if (share < 1 || !shows) reveals.add((filter, share, shows));
      case MotionChange(:final path):
        moved += pointOn(path, share);
      case TurnChange(:final degrees):
        turn += degrees * share;
      case GrowChange(:final from, :final to):
        growX *= from.$1 + (to.$1 - from.$1) * share;
        growY *= from.$2 + (to.$2 - from.$2) * share;
      case ColourChange():
        colours.add((change, share));
      case TextStyleChange():
        bold = change.bold ?? bold;
        italic = change.italic ?? italic;
        underline = change.underline ?? underline;
      case SoundChange() || MediaChange():
        break;
    }
  }

  void _value(ValueChange c, double share) {
    var i = 0;
    while (i + 1 < c.keys.length && c.keys[i + 1].$1 <= share) {
      i++;
    }
    final (at, text, formula) = c.keys[i];
    var value = evaluate(text, _own);
    if (value == null) return;
    if (!c.jumps && i + 1 < c.keys.length && share > at) {
      final (end, next, _) = c.keys[i + 1];
      final to = evaluate(next, _own);
      if (to != null) value += (to - value) * (share - at) / (end - at);
    }
    // The formula of a stretch is written at its start.
    final using = i > 0 && i == c.keys.length - 1
        ? c.keys[i - 1].$3 ?? formula
        : formula;
    if (using != null) value = evaluate(using, _own, value: value) ?? value;
    switch (c.value) {
      case AnimatedValue.x:
        x = c.adds ? (x ?? _own['ppt_x']!) + value : value;
      case AnimatedValue.y:
        y = c.adds ? (y ?? _own['ppt_y']!) + value : value;
      case AnimatedValue.width:
        width = c.adds ? (width ?? _own['ppt_w']!) + value : value;
      case AnimatedValue.height:
        height = c.adds ? (height ?? _own['ppt_h']!) + value : value;
      case AnimatedValue.turn:
        turn = c.adds ? turn + value : value;
      case AnimatedValue.lean:
        lean = c.adds ? lean + value : value;
      case AnimatedValue.opacity:
        opacity = value.clamp(0.0, 1.0);
    }
  }

  /// Moves [c] so that what is drawn at [box] lands where it is now; [turned]
  /// is the turn the shape itself has, as it grows along its own sides.
  void place(Canvas c, double turned) {
    final own = box.center;
    c.translate(
      (x == null ? own.dx : x! * slide.width) + moved.dx * slide.width,
      (y == null ? own.dy : y! * slide.height) + moved.dy * slide.height,
    );
    final around = turned * math.pi / 180;
    c.rotate(turn * math.pi / 180 + around);
    if (lean != 0) c.skew(lean, 0);
    double grown(double? now, double size, double whole) =>
        now == null || size == 0 ? 1 : now * whole / size;
    c
      ..scale(
        grown(width, box.width, slide.width) * growX,
        grown(height, box.height, slide.height) * growY,
      )
      ..rotate(-around)
      ..translate(-own.dx, -own.dy);
  }

  /// [colour] of its [part] as the animations leave it.
  Color recolour(Color colour, ColourOf part) {
    var out = colour;
    for (final (c, share) in colours) {
      if (c.what != part && c.what != ColourOf.all) continue;
      final Color to;
      if (c.to case final set?) {
        to = set;
      } else if (c.hsl case (final h, final s, final l)) {
        out = shiftHsl(out, h / 360 * share, s * share, l * share);
        continue;
      } else if (c.rgb case (final r, final g, final b)) {
        to = Color.from(
          alpha: out.a,
          red: (out.r + r).clamp(0.0, 1.0),
          green: (out.g + g).clamp(0.0, 1.0),
          blue: (out.b + b).clamp(0.0, 1.0),
        );
      } else {
        continue;
      }
      out = Color.lerp(out, to, share)!;
    }
    return out;
  }
}

final Map<String, PathMetric?> _paths = {};

/// Where [share] of the way along a motion path is, in shares of the slide.
Offset pointOn(String path, double share) {
  // Drawn 1000 times as big: a path of 0..1 is too small to measure well.
  final way = _paths[path] ??= motionPath(path, 1000)
      .computeMetrics()
      .fold<PathMetric?>(null, (longest, m) {
        return longest == null || m.length > longest.length ? m : longest;
      });
  if (way == null) return Offset.zero;
  return (way.getTangentForOffset(way.length * share)?.position ??
          Offset.zero) /
      1000;
}

/// PowerPoint's motion path as a path [size] times as big: `M`, `L`, `C` and
/// `Z`; small letters are measured from the last point.
Path motionPath(String text, double size) {
  final out = Path();
  final words = RegExp(r'[A-Za-z]|[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?')
      .allMatches(text)
      .map((m) => m[0]!)
      .toList();
  var at = Offset.zero, i = 0;
  var command = 'M';
  Offset? point() {
    if (i + 1 >= words.length) return null;
    final x = double.tryParse(words[i]), y = double.tryParse(words[i + 1]);
    if (x == null || y == null) return null;
    i += 2;
    final p = Offset(x, y) * size;
    return command == command.toLowerCase() ? at + p : p;
  }

  while (i < words.length) {
    if (RegExp(r'^[A-Za-z]$').hasMatch(words[i])) command = words[i++];
    switch (command.toUpperCase()) {
      case 'M' || 'L':
        final p = point();
        if (p == null) return out;
        command.toUpperCase() == 'M'
            ? out.moveTo(p.dx, p.dy)
            : out.lineTo(p.dx, p.dy);
        at = p;
        if (command == 'M') command = 'L';
        if (command == 'm') command = 'l';
      case 'C':
        final a = point(), b = point(), p = point();
        if (a == null || b == null || p == null) return out;
        out.cubicTo(a.dx, a.dy, b.dx, b.dy, p.dx, p.dy);
        at = p;
      case 'Z':
        out.close();
        // A number after it belongs to nothing.
        while (i < words.length && double.tryParse(words[i]) != null) {
          i++;
        }
      default:
        return out; // E: the end
    }
  }
  return out;
}

/// Clips [c] to what the reveals of [m] show of [area], and moves what slides
/// in. Returns how see-through the fades among them make it.
double clipReveals(Canvas c, Motion m, Rect area) {
  var opacity = m.opacity;
  for (final (filter, share, shows) in m.reveals) {
    if (filter.isEmpty || filter.startsWith('fade')) {
      opacity *= shows ? share : 1 - share;
      continue;
    }
    if (filter.startsWith('slide')) {
      final away = _from(filter) * (shows ? 1 - share : share);
      c
        ..clipRect(area)
        ..translate(away.dx * area.width, away.dy * area.height);
      continue;
    }
    final part = revealed(filter, share, area);
    c.clipPath(
      shows
          ? part
          : Path.combine(PathOperation.difference, Path()..addRect(area), part),
    );
  }
  return opacity;
}

Offset _from(String filter) {
  final f = filter.toLowerCase();
  return Offset(
    f.contains('left')
        ? -1
        : f.contains('right')
        ? 1
        : 0,
    f.contains('top')
        ? -1
        : f.contains('bottom')
        ? 1
        : 0,
  );
}
