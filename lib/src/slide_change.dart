import 'dart:math' as math;
import 'dart:ui';

import 'slide_change_3d.dart';
import 'slide_reveal.dart';
import 'slide_timing.dart';

/// Draws the slide [next] taking the place of [old] (whole slides) in [area]
/// after [share] of the time of [transition]. Of [contentChanges], they are
/// what lies on the slides, without the backgrounds.
void paintTransition(
  Canvas c,
  Rect area,
  SlideChange transition,
  double share,
  Image old,
  Image next,
) {
  void whole(Canvas c, Image image) => c.drawImageRect(
    image,
    Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
    area,
    Paint()..filterQuality = FilterQuality.medium,
  );
  void from(Canvas c) => whole(c, old);
  void to(Canvas c) => whole(c, next);
  final kind = transition.kind, way = transition.direction;
  final w = area.width, h = area.height;

  /// Draws [what] moved by [by] slides, only inside [area].
  void moved(void Function(Canvas) what, Offset by) {
    c
      ..save()
      ..translate(by.dx * w, by.dy * h);
    what(c);
    c.restore();
  }

  void faded(void Function(Canvas) what, double opacity) {
    c.saveLayer(area, Paint()..color = Color.fromRGBO(0, 0, 0, opacity));
    what(c);
    c.restore();
  }

  void shown(String filter) {
    from(c);
    c
      ..save()
      ..clipPath(revealed(filter, share, area));
    to(c);
    c.restore();
  }

  final eased = share * share * (3 - 2 * share);
  // Which way things go: `l` is to the left.
  final going = Offset(
    way.contains('l')
        ? -1
        : way.contains('r')
        ? 1
        : 0,
    way.contains('u')
        ? -1
        : way.contains('d')
        ? 1
        : 0,
  );
  final go = going == Offset.zero ? const Offset(-1, 0) : going;
  final upright = way.startsWith('vert');
  c
    ..save()
    ..clipRect(area);
  switch (kind) {
    case _ when spaceChanges.contains(kind):
      if (!contentChanges.contains(kind)) {
        c.drawRect(area, Paint()..color = const Color(0xFF000000));
      }
      paintInSpace(c, area, transition, share, old, next);
    case 'cut' when transition.option == 'black':
      c.drawRect(area, Paint()..color = const Color(0xFF000000));
      if (share > 0.5) to(c);
    case 'cut':
      to(c);
    case 'fade' when transition.option == 'black':
      c.drawRect(area, Paint()..color = const Color(0xFF000000));
      share < 0.5 ? faded(from, 1 - share * 2) : faded(to, share * 2 - 1);
    case 'push' || 'pan':
      moved(from, go * eased);
      moved(to, -go * (1 - eased));
    case 'cover':
      from(c);
      moved(to, -go * (1 - eased));
    case 'pull':
      to(c);
      moved(from, go * eased);
    case 'wipe':
      shown(
        'wipe(${switch (way) {
          'r' => 'left',
          'u' => 'down',
          'd' => 'up',
          _ => 'right',
        }})',
      );
    case 'split':
      final option = transition.option == 'in' ? 'in' : 'out';
      shown('barn($option${upright ? 'Vertical' : 'Horizontal'})');
    case 'zoom':
      shown('box(${way == 'in' ? 'in' : 'out'})');
    case 'circle' || 'diamond' || 'plus':
      shown('$kind(out)');
    case 'wedge':
      shown('wedge');
    case 'wheel':
      shown('wheel(${transition.option.isEmpty ? 4 : transition.option})');
    case 'wheelReverse':
      shown('wheelreverse');
    case 'blinds':
      shown('blinds(${upright ? 'vertical' : 'horizontal'})');
    case 'checker':
      shown('checkerboard(${upright ? 'down' : 'across'})');
    case 'randomBar':
      shown('randombar(${upright ? 'vertical' : 'horizontal'})');
    case 'dissolve':
      shown('dissolve');
    case 'strips':
      shown(
        'strips(${way.contains('u') ? 'up' : 'down'}'
        '${way.contains('r') ? 'Right' : 'Left'})',
      );
    case 'comb':
      from(c);
      const teeth = 10;
      for (var i = 0; i < teeth; i++) {
        final side = (i.isEven ? 1 : -1) * (1 - eased);
        c
          ..save()
          ..clipRect(
            upright
                ? Rect.fromLTWH(
                    area.left + w * i / teeth,
                    area.top,
                    w / teeth,
                    h,
                  )
                : Rect.fromLTWH(
                    area.left,
                    area.top + h * i / teeth,
                    w,
                    h / teeth,
                  ),
          );
        moved(to, upright ? Offset(0, side) : Offset(side, 0));
        c.restore();
      }
    case 'newsflash':
      from(c);
      c
        ..save()
        ..translate(area.center.dx, area.center.dy)
        ..rotate((1 - eased) * 4 * math.pi)
        ..scale(math.max(0.001, eased))
        ..translate(-area.center.dx, -area.center.dy);
      to(c);
      c.restore();
    default:
      from(c);
      faded(to, share);
  }
  c.restore();
}
