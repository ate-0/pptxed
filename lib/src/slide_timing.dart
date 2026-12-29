import 'dart:ui' show Color;

// A slide's animations as PowerPoint writes them: not "Fly In" or "Bounce",
// but the small changes those are made of (a place, a size, a turn, a wipe),
// each with a start and a duration. Playing those plays every effect. Times are
// in milliseconds. Plain, immutable values, like slide_model.dart.

/// What moves on a slide, and when.
class SlideTiming {
  const SlideTiming({this.steps = const [], this.triggered = const {}});

  /// One after the other, a click each (or by itself: [AnimationStep.auto]).
  final List<AnimationStep> steps;

  /// The steps that clicking a shape plays, by the shape's id.
  final Map<int, List<AnimationStep>> triggered;

  bool get isEmpty => steps.isEmpty && triggered.isEmpty;

  /// Every step, the main ones first.
  Iterable<AnimationStep> get all => [
    ...steps,
    for (final s in triggered.values) ...s,
  ];
}

/// What one click plays.
class AnimationStep {
  const AnimationStep(this.root, {this.auto = false});

  final TimeNode root;

  /// Starts by itself when the slide is shown.
  final bool auto;
}

/// When an extra part of an effect starts (a sound, dimming afterwards).
enum NodeStart { withParent, afterParent, nextClick }

/// A stretch of time: [children] inside it, or one [change].
class TimeNode {
  const TimeNode({
    this.delay = 0,
    this.duration,
    this.repeat = 1,
    this.untilNextClick = false,
    this.autoReverse = false,
    this.accelerate = 0,
    this.decelerate = 0,
    this.holds = true,
    this.start = NodeStart.withParent,
    this.children = const [],
    this.change,
  });

  /// From the start of what it is in (see [start]).
  final double delay;

  /// Once through; null: as long as its [children] last.
  final double? duration;

  /// How many times ([double.infinity]: until the slide is left).
  final double repeat;

  /// Stops at the next click, however often it repeats.
  final bool untilNextClick;

  /// Played backwards after each time.
  final bool autoReverse;

  /// The shares of the duration spent speeding up and slowing down.
  final double accelerate, decelerate;

  /// What it did stays when it is over.
  final bool holds;
  final NodeStart start;
  final List<TimeNode> children;
  final Change? change;

  /// How long one time through lasts.
  double get once =>
      duration ??
      children.fold(0.0, (most, c) {
        if (c.start == NodeStart.nextClick) return most;
        final end = c.delay + c.total;
        return end > most ? end : most;
      });

  /// How long it lasts in all (perhaps [double.infinity]).
  double get total {
    final one = once;
    return one == 0 ? 0 : one * repeat * (autoReverse ? 2 : 1);
  }
}

/// What an animation changes: a whole shape ([part] null), its paragraphs from
/// [part].$1 to [part].$2, or only the shape behind the text ([background]).
class AnimationTarget {
  const AnimationTarget(this.shape, {this.part, this.background = false});

  final int shape;
  final (int, int)? part;
  final bool background;
}

/// One small change, played over the time of its [TimeNode].
sealed class Change {
  const Change();

  AnimationTarget? get target => null;
}

sealed class ShapeChange extends Change {
  const ShapeChange(this.target);

  @override
  final AnimationTarget target;
}

/// Shows or hides, at once.
class VisibilityChange extends ShapeChange {
  const VisibilityChange(super.target, {required this.visible});
  final bool visible;
}

/// What a [ValueChange] sets: the middle of the shape and its size (shares of
/// the slide), its turn (degrees), how far it leans, how see-through it is.
enum AnimatedValue { x, y, width, height, turn, lean, opacity }

/// Sets [value] along [keys]: (share of the time, value, formula). A value is
/// a number or a formula with `#ppt_x`, `#ppt_w`...; the formula, if any, is
/// given the value as `$`.
class ValueChange extends ShapeChange {
  const ValueChange(
    super.target,
    this.value,
    this.keys, {
    this.jumps = false,
    this.adds = false,
  });

  final AnimatedValue value;
  final List<(double, String, String?)> keys;

  /// From key to key at once, nothing in between.
  final bool jumps;

  /// The keys are added to the value of the shape itself.
  final bool adds;
}

/// Shows (or hides) bit by bit: PowerPoint's [filter], like `wipe(left)`.
class FilterChange extends ShapeChange {
  const FilterChange(super.target, this.filter, {required this.shows});
  final String filter;
  final bool shows;
}

/// Moves along [path] (`M 0 0 L 0.25 0`, in shares of the slide).
class MotionChange extends ShapeChange {
  const MotionChange(super.target, this.path);
  final String path;
}

/// Turns [degrees] clockwise.
class TurnChange extends ShapeChange {
  const TurnChange(super.target, this.degrees);
  final double degrees;
}

/// Grows from [from] to [to] times its size (across, down).
class GrowChange extends ShapeChange {
  const GrowChange(super.target, {this.from = (1, 1), required this.to});
  final (double, double) from, to;
}

/// Which colour a [ColourChange] changes.
enum ColourOf { fill, line, text, all }

/// To another colour: [to], or the old one with this much more red, green and
/// blue ([rgb]) or hue (degrees), saturation and lightness ([hsl]).
class ColourChange extends ShapeChange {
  const ColourChange(super.target, this.what, {this.to, this.rgb, this.hsl});
  final ColourOf what;
  final Color? to;
  final (double, double, double)? rgb, hsl;
}

/// Bold, italic or underlined.
class TextStyleChange extends ShapeChange {
  const TextStyleChange(super.target, {this.bold, this.italic, this.underline});
  final bool? bold, italic, underline;
}

/// Plays a short sound ([sound] is its key in the deck's sounds).
class SoundChange extends Change {
  const SoundChange(this.sound, {this.volume = 1});
  final String sound;
  final double volume;
}

enum MediaCommand { play, toggle, pause, stop }

/// Starts or stops the sound or the video of a shape.
class MediaChange extends Change {
  const MediaChange(this.shape, this.command, {this.from = 0});
  final int shape;
  final MediaCommand command;

  /// Where in the sound to start, in milliseconds.
  final double from;
}

/// The sound a picture on a slide plays (music, a recorded voice), or the video
/// that plays in its place.
class SlideMedia {
  const SlideMedia(
    this.sound, {
    this.volume = 1,
    this.loops = false,
    this.hidden = false,
    this.slides = 1,
    this.video = false,
    this.start = 0,
    this.cut = 0,
    this.fills = false,
    this.rewinds = false,
  });

  /// Its key in the deck's sounds, or videos.
  final String sound;
  final double volume;
  final bool loops;

  /// The picture itself is not shown in a slide show.
  final bool hidden;

  /// How many slides it goes on for.
  final int slides;

  final bool video;

  /// Trimmed in PowerPoint: milliseconds left out at its start and at its end
  /// (the end only of a video).
  final double start, cut;

  /// The video fills the whole slide while it plays.
  final bool fills;

  /// When it is over, the video's picture comes back; else its last moment stays.
  final bool rewinds;
}

/// How a slide takes the place of the one before.
class SlideChange {
  const SlideChange(
    this.kind, {
    this.direction = '',
    this.option = '',
    this.duration = 700,
    this.sound,
    this.soundLoops = false,
    this.stopsSound = false,
  });

  /// PowerPoint's name for it (`fade`, `push`, `wipe`...); `cut` when there is
  /// only a sound.
  final String kind;

  /// `l`, `r`, `u`, `d`, `ld`..., `horz`, `vert`: which way it goes.
  final String direction;

  /// `in` or `out`, or a wheel's number of spokes.
  final String option;
  final double duration;

  /// A sound (its key in the deck's sounds), over and over until another one
  /// when [soundLoops].
  final String? sound;
  final bool soundLoops, stopsSound;
}
