import 'dart:math' as math;

import 'slide_timing.dart';

/// A [Change] and how far it has come (0..1).
typedef Applied = (Change, double);

/// Which of a slide's steps were started, and when. It has no clock of its own:
/// [now], in milliseconds, is given to it.
class SlideTimeline {
  /// With [finished], every step has been played already.
  SlideTimeline(this.timing, {bool finished = false}) {
    if (finished) {
      for (final step in timing.steps) {
        _started.add(_Started(step, 0)..end(0));
      }
      _next = timing.steps.length;
      _started.lastOrNull?.passed = false;
    }
  }

  final SlideTiming timing;
  final List<_Started> _started = [];

  /// The main step that comes next.
  int _next = 0;

  /// For each shape that starts something: its step that comes next.
  final Map<int, int> _nextOf = {};

  /// Whether a click has something left to play.
  bool get hasNext => _next < timing.steps.length;

  /// How many clicks have something to play.
  int get clicksLeft => timing.steps.length - _next;

  /// How long what was started still moves (loops: once through).
  double busy(double now) => _started.fold(
    0,
    (longest, s) => math.max(longest, s.start + s.settled - now),
  );

  /// Whether a step was played by a click, which [back] takes away.
  bool get hasBack => _next > 0 && !timing.steps[_next - 1].auto;

  /// The slide is shown: plays the steps that start by themselves.
  void begin(double now) {
    while (hasNext && timing.steps[_next].auto) {
      _started.add(_Started(timing.steps[_next++], now));
    }
  }

  /// A click: what still moves is finished, and the next step starts. False
  /// when there was nothing to do either way.
  bool next(double now) {
    final wasMoving = _finish(now);
    if (!hasNext) return wasMoving;
    _started.add(_Started(timing.steps[_next++], now));
    return true;
  }

  /// Takes the last step away. False when there was none.
  bool back(double now) {
    if (!hasBack) return false;
    final step = timing.steps[--_next];
    _started.removeWhere((s) => s.step == step);
    for (final s in _started) {
      s.end(now);
    }
    // What the step taken away had ended is the last one again.
    _started.lastOrNull?.passed = false;
    return true;
  }

  /// A click on [shape]: plays the next of the steps it starts; from the first
  /// again when all were played. False when it starts none.
  bool trigger(int shape, double now) {
    final steps = timing.triggered[shape];
    if (steps == null || steps.isEmpty) return false;
    var next = _nextOf[shape] ?? 0;
    if (next >= steps.length) {
      _started.removeWhere((s) => steps.contains(s.step));
      next = 0;
    } else {
      for (final s in _started) {
        if (steps.contains(s.step)) s.end(now);
      }
    }
    _started.add(_Started(steps[next], now));
    _nextOf[shape] = next + 1;
    return true;
  }

  /// Everything started comes to its end. True when something still moved.
  bool _finish(double now) {
    var moved = false;
    for (final s in _started) {
      if (!s.passed && s.start + s.settled > now) moved = true;
      s.end(now);
    }
    return moved;
  }

  /// Whether time still changes something.
  bool moving(double now) =>
      _started.any((s) => s.start + s.settled > now || (s.loops && !s.stopped));

  /// What the steps started so far have changed at [now], oldest first.
  List<Applied> at(double now) {
    final out = <Applied>[];
    for (final s in _started) {
      _play(s.step.root, now - s.start, s.passed, out);
    }
    return out;
  }

  /// The sounds to start (or stop) since the last time this was asked.
  List<Change> sounds(double now) {
    final out = <Change>[];
    for (final s in _started) {
      while (s.heard < s.sounds.length) {
        final (at, change) = s.sounds[s.heard];
        if (s.start + at > now) break;
        s.heard++;
        // A click went past it: music still starts, a "whoosh" does not.
        if (s.late(at) && change is SoundChange) continue;
        out.add(change);
      }
    }
    return out;
  }
}

class _Started {
  _Started(this.step, this.start);

  final AnimationStep step;
  double start;

  /// A later click went on from here.
  bool passed = false;

  /// How many of [sounds] were heard, and how far time had come by itself.
  int heard = 0;
  double _own = double.infinity;

  late final double settled = _settled(step.root);
  late final bool loops = _loops(step.root);
  late final List<(double, Change)> sounds = _soundsOf(step.root)
    ..sort((a, b) => a.$1.compareTo(b.$1));

  bool get stopped => passed && _untilClick(step.root);

  bool late(double at) => at > _own;

  /// Brings it to its end at [now].
  void end(double now) {
    if (start + settled > now) {
      _own = math.min(_own, now - start);
      start = now - settled;
    }
    passed = true;
  }
}

/// When the last movement of [n] is over (loops: once through).
double _settled(TimeNode n) {
  double own;
  if (n.children.isEmpty) {
    own = n.duration == double.infinity || n.repeat == 0
        ? 0
        : n.repeat == double.infinity
        ? n.once
        : n.total;
  } else {
    own = n.repeat == double.infinity
        ? n.once
        : n.repeat == 1 && !n.autoReverse
        ? _childrenEnd(n, _settled)
        : n.total;
    if (!own.isFinite) own = 0;
  }
  return n.delay + own;
}

/// When the last of [n]'s children ends, each lasting [length].
double _childrenEnd(TimeNode n, double Function(TimeNode) length) {
  var end = 0.0;
  for (final c in n.children) {
    if (c.start == NodeStart.withParent) end = math.max(end, length(c));
  }
  var out = end;
  for (final c in n.children) {
    if (c.start == NodeStart.afterParent) out = math.max(out, end + length(c));
  }
  return out;
}

/// Where [n]'s children that start afterwards start.
double _bodyEnd(TimeNode n) {
  var end = 0.0;
  for (final c in n.children) {
    if (c.start != NodeStart.withParent) continue;
    final total = c.total;
    if (total.isFinite) end = math.max(end, c.delay + total);
  }
  return n.duration ?? end;
}

bool _loops(TimeNode n) =>
    (n.repeat == double.infinity && n.once > 0 && n.once.isFinite) ||
    n.children.any(_loops);

bool _untilClick(TimeNode n) => n.untilNextClick || n.children.any(_untilClick);

List<(double, Change)> _soundsOf(TimeNode n, [double from = 0]) {
  final start = from + n.delay;
  return [
    if (n.change case final c? when c is SoundChange || c is MediaChange)
      (start, c),
    for (final c in n.children)
      if (c.start != NodeStart.nextClick)
        ..._soundsOf(
          c,
          c.start == NodeStart.afterParent ? start + _bodyEnd(n) : start,
        ),
  ];
}

/// Adds what [n] does [t] milliseconds after what it is in started.
void _play(TimeNode n, double t, bool passed, List<Applied> out) {
  final local = t - n.delay;
  if (local < 0) return;
  final once = n.once;
  final stopped = passed && n.untilNextClick;
  var share = 1.0;
  if (once == double.infinity) {
    if (stopped) return;
    share = n.change == null ? 1 : 0;
  } else if (once > 0) {
    final turn = n.autoReverse ? once * 2 : once;
    if (stopped || local >= n.repeat * turn) {
      if (!n.holds) return;
      final part = n.repeat.isFinite ? n.repeat - n.repeat.floor() : 0.0;
      share = n.autoReverse
          ? 0
          : part > 0
          ? part
          : 1;
    } else {
      final into = local % turn;
      share = (into <= once ? into : turn - into) / once;
    }
    share = _eased(share, n.accelerate, n.decelerate);
  }
  final change = n.change;
  if (change is ShapeChange) out.add((change, share));
  if (n.children.isEmpty) return;
  final inside = once == double.infinity ? local : share * once;
  final body = _bodyEnd(n);
  for (final c in n.children) {
    switch (c.start) {
      case NodeStart.withParent:
        _play(c, inside, passed, out);
      case NodeStart.afterParent:
        // It lies past the end of a parent that has a length of its own.
        _play(
          c,
          n.duration == null ? inside - body : local - body,
          passed,
          out,
        );
      case NodeStart.nextClick:
        if (passed) _play(c, double.maxFinite, passed, out);
    }
  }
}

/// [share] of the time as the share of the way, speeding up for the first
/// [accelerate] of the time and slowing down for the last [decelerate].
double _eased(double share, double accelerate, double decelerate) {
  final a = accelerate, d = math.min(decelerate, 1 - accelerate);
  if (a <= 0 && d <= 0) return share;
  final speed = 1 / (1 - a / 2 - d / 2);
  if (share < a) return speed * share * share / (2 * a);
  if (share <= 1 - d) return speed * (share - a / 2);
  final left = 1 - share;
  return 1 - speed * left * left / (2 * d);
}
