import 'dart:math' as math;
import 'dart:ui';

/// The part of [area] that PowerPoint's [filter] (`wipe(left)`, `box(in)`,
/// `wheel(4)`...) shows after [share] of its time: used for shapes and for
/// whole slides. An unknown one shows from the left.
Path revealed(String filter, double share, Rect area) {
  final m = RegExp(r'^\s*(\w+)\s*(?:\(([^)]*)\))?').firstMatch(filter);
  final kind = m?[1]?.toLowerCase() ?? '';
  final way = m?[2]?.trim().toLowerCase() ?? '';
  if (share >= 1) return Path()..addRect(area);
  if (share <= 0) return Path();
  final w = area.width, h = area.height;
  final middle = area.center;
  Path rect(double l, double t, double r, double b) =>
      Path()..addRect(Rect.fromLTRB(l, t, r, b));

  /// What is left of [area] when [inside], growing smaller, is cut out.
  Path around(Path inside) =>
      Path.combine(PathOperation.difference, Path()..addRect(area), inside);

  /// [shape] of a size: growing from the middle, or closing in on it.
  Path inOrOut(Path Function(double size) shape) =>
      way.startsWith('in') ? around(shape(1 - share)) : shape(share);

  switch (kind) {
    case 'wipe':
      return switch (way) {
        'right' => rect(
          area.right - w * share,
          area.top,
          area.right,
          area.bottom,
        ),
        'up' => rect(area.left, area.top, area.right, area.top + h * share),
        'down' => rect(
          area.left,
          area.bottom - h * share,
          area.right,
          area.bottom,
        ),
        _ => rect(area.left, area.top, area.left + w * share, area.bottom),
      };
    case 'barn':
      // `inVertical`: two doors closing, moving sideways.
      final upright = way.endsWith('vertical');
      return inOrOut(
        (size) => Path()
          ..addRect(
            Rect.fromCenter(
              center: middle,
              width: upright ? w * size : w,
              height: upright ? h : h * size,
            ),
          ),
      );
    case 'box':
      return inOrOut(
        (size) => Path()
          ..addRect(
            Rect.fromCenter(center: middle, width: w * size, height: h * size),
          ),
      );
    case 'circle':
      return inOrOut(
        (size) => Path()
          ..addOval(
            Rect.fromCenter(
              center: middle,
              width: w * size * math.sqrt2,
              height: h * size * math.sqrt2,
            ),
          ),
      );
    case 'diamond':
      return inOrOut(
        (size) => Path()
          ..addPolygon([
            middle + Offset(0, -h * size),
            middle + Offset(w * size, 0),
            middle + Offset(0, h * size),
            middle + Offset(-w * size, 0),
          ], true),
      );
    case 'plus':
      return inOrOut(
        (size) => Path.combine(
          PathOperation.union,
          Path()..addRect(
            Rect.fromCenter(center: middle, width: w * size, height: h),
          ),
          Path()..addRect(
            Rect.fromCenter(center: middle, width: w, height: h * size),
          ),
        ),
      );
    case 'wheel':
      final spokes = (int.tryParse(way) ?? 1).clamp(1, 32);
      return _slices(area, [
        for (var i = 0; i < spokes; i++)
          (i * 2 * math.pi / spokes, share * 2 * math.pi / spokes),
      ]);
    case 'wheelreverse':
      return _slices(area, [(-share * 2 * math.pi, share * 2 * math.pi)]);
    case 'wedge':
      return _slices(area, [(-share * math.pi, share * 2 * math.pi)]);
    case 'blinds':
      const slats = 6;
      final out = Path();
      for (var i = 0; i < slats; i++) {
        out.addRect(
          way.startsWith('vert')
              ? Rect.fromLTWH(
                  area.left + w * i / slats,
                  area.top,
                  w / slats * share,
                  h,
                )
              : Rect.fromLTWH(
                  area.left,
                  area.top + h * i / slats,
                  w,
                  h / slats * share,
                ),
        );
      }
      return out;
    case 'checkerboard':
      const cells = 6;
      final out = Path();
      final cw = w / cells, ch = h / cells;
      for (var row = 0; row < cells; row++) {
        for (var col = -1; col < cells; col++) {
          final (x, y) = way.startsWith('down')
              ? (row.toDouble(), col + (row.isOdd ? 0.5 : 0.0))
              : (col + (row.isOdd ? 0.5 : 0.0), row.toDouble());
          final cell = way.startsWith('down')
              ? Rect.fromLTWH(x * cw, y * ch, cw, ch * share)
              : Rect.fromLTWH(x * cw, y * ch, cw * share, ch);
          final seen = cell.shift(area.topLeft).intersect(area);
          if (seen.width > 0 && seen.height > 0) out.addRect(seen);
        }
      }
      return out;
    case 'randombar':
      const bars = 48;
      final out = Path();
      for (final i in _shuffled(bars).take((bars * share).ceil())) {
        out.addRect(
          way.startsWith('vert')
              ? Rect.fromLTWH(area.left + w * i / bars, area.top, w / bars, h)
              : Rect.fromLTWH(area.left, area.top + h * i / bars, w, h / bars),
        );
      }
      return out;
    case 'dissolve':
      const across = 32, down = 18;
      final out = Path();
      final cw = w / across, ch = h / down;
      for (final i in _shuffled(
        across * down,
      ).take((across * down * share).ceil())) {
        out.addRect(
          Rect.fromLTWH(
            area.left + (i % across) * cw,
            area.top + (i ~/ across) * ch,
            cw,
            ch,
          ),
        );
      }
      return out;
    case 'strips':
      // Steps going from one corner to the other.
      const steps = 16;
      final right = way.endsWith('right'), down = way.startsWith('down');
      final edge = share * 2 * steps;
      final out = Path();
      for (var row = 0; row < steps; row++) {
        final n = (edge - (down ? row : steps - 1 - row)).clamp(
          0.0,
          steps.toDouble(),
        );
        if (n == 0) continue;
        final long = w * n / steps;
        out.addRect(
          Rect.fromLTWH(
            right ? area.left : area.right - long,
            area.top + h * row / steps,
            long,
            h / steps,
          ),
        );
      }
      return out;
    default:
      return rect(area.left, area.top, area.left + w * share, area.bottom);
  }
}

/// Slices of [area] seen from its middle: (from, how far round), clockwise
/// from the top.
Path _slices(Rect area, List<(double, double)> slices) {
  final round = Rect.fromCircle(
    center: area.center,
    radius: area.size.longestSide,
  );
  final out = Path();
  for (final (from, sweep) in slices) {
    out
      ..moveTo(area.center.dx, area.center.dy)
      ..arcTo(round, from - math.pi / 2, sweep, false)
      ..close();
  }
  return Path.combine(PathOperation.intersect, out, Path()..addRect(area));
}

final Map<int, List<int>> _orders = {};

/// 0 to [n] in an order that looks like chance, but is always the same.
List<int> _shuffled(int n) =>
    _orders[n] ??= [for (var i = 0; i < n; i++) i]..shuffle(math.Random(7));
