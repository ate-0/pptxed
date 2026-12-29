import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:xml/xml.dart';

import 'ooxml.dart';
import 'slide_change_3d.dart' show spaceChanges;
import 'slide_timing.dart';
import 'theme.dart';

/// A shape's sound or video, played as the slide's timing says.
typedef MediaOf = SlideMedia Function(
  String file, {
  bool video,
  double start,
  double cut,
});

/// Reads a slide's `p:timing`: its animations, and how its sounds play.
class TimingReader {
  TimingReader({required this.colours, required this.keepSound});

  final ColorContext colours;

  /// Keeps the sound [rel] of the slide; its key, or null.
  final String? Function(String? rel) keepSound;

  /// How each shape's sound or video plays, by the shape's id.
  final Map<int, MediaOf> media = {};

  SlideTiming? read(XmlElement? slide) {
    final timing = _either(slide, 'timing');
    final root = at(timing, ['tnLst', 'par', 'cTn', 'childTnLst']);
    if (root == null) return null;
    final steps = <AnimationStep>[];
    final triggered = <int, List<AnimationStep>>{};
    for (final e in root.childElements) {
      switch (e.name.local) {
        case 'seq' || 'excl':
          final own = child(e, 'cTn');
          if (attr(own, 'nodeType') == 'interactiveSeq') {
            final shape = _clicked(own);
            if (shape == null) continue;
            (triggered[shape] ??= []).addAll(_steps(own));
          } else {
            steps.addAll(_steps(own));
          }
        case 'audio' || 'video':
          final sound = _media(child(e, 'cMediaNode'));
          // A sound of the slide itself, not of a picture on it.
          if (sound != null) steps.insert(0, AnimationStep(sound, auto: true));
      }
    }
    final out = SlideTiming(steps: steps, triggered: triggered);
    return out.isEmpty ? null : out;
  }

  /// [name] below [e], also where a newer PowerPoint wrote it in two versions.
  static XmlElement? _either(XmlElement? e, String name) {
    final own = child(e, name);
    if (own != null) return own;
    for (final both in childrenNamed(e, 'AlternateContent')) {
      for (final version in ['Fallback', 'Choice']) {
        final found = at(both, [version, name]);
        if (found != null) return found;
      }
    }
    return null;
  }

  /// The shape whose click starts [cTn].
  int? _clicked(XmlElement? cTn) {
    for (final c in childrenNamed(child(cTn, 'stCondLst'), 'cond')) {
      final shape = at(c, ['tgtEl', 'spTgt']);
      if (shape != null) return int.tryParse(attr(shape, 'spid') ?? '');
    }
    return null;
  }

  List<AnimationStep> _steps(XmlElement? sequence) => [
    for (final e
        in child(sequence, 'childTnLst')?.childElements ?? const <XmlElement>[])
      if (_node(e) case final node?)
        AnimationStep(
          node,
          auto: childrenNamed(
            at(e, ['cTn', 'stCondLst']),
            'cond',
          ).any((c) => const {'onBegin', 'begin'}.contains(attr(c, 'evt'))),
        ),
  ];

  TimeNode? _node(XmlElement e) {
    final behaviour = child(e, 'cBhvr');
    final cTn = child(e, 'cTn') ?? child(behaviour, 'cTn');
    if (e.name.local == 'audio' || e.name.local == 'video') {
      return _media(child(e, 'cMediaNode'));
    }
    if (cTn == null) return null;
    final change = _change(e, behaviour);
    if (change is MediaChange) {
      return TimeNode(
        delay: _delay(child(cTn, 'stCondLst')),
        duration: 0,
        change: change,
      );
    }
    final children = <TimeNode>[
      for (final c
          in child(cTn, 'childTnLst')?.childElements ?? const <XmlElement>[])
        ?_node(c),
      for (final c
          in child(cTn, 'subTnLst')?.childElements ?? const <XmlElement>[])
        ?_node(c),
    ];
    if (change == null && children.isEmpty) return null;
    final repeat = attr(cTn, 'repeatCount');
    final duration = attr(cTn, 'dur');
    final conditions = child(cTn, 'stCondLst');
    // PowerPoint's clocks can run fast: `spd` is a share of the usual speed.
    final speed = intAttr(cTn, 'spd', 100000).abs() / 100000;
    return TimeNode(
      delay: _delay(conditions),
      duration: duration == 'indefinite'
          ? double.infinity
          : duration == null
          ? (change == null ? null : 0)
          : (double.tryParse(duration) ?? 0) / (speed == 0 ? 1 : speed),
      repeat: repeat == 'indefinite'
          ? double.infinity
          : math.max(0, (double.tryParse(repeat ?? '') ?? 1000) / 1000),
      untilNextClick: childrenNamed(
        child(cTn, 'endCondLst'),
        'cond',
      ).any((c) => attr(c, 'evt') == 'onNext'),
      autoReverse: boolAttr(cTn, 'autoRev', false),
      accelerate: intAttr(cTn, 'accel', 0) / 100000,
      decelerate: intAttr(cTn, 'decel', 0) / 100000,
      holds: switch (attr(cTn, 'fill')) {
        'hold' || 'freeze' || 'transition' => true,
        'remove' => false,
        _ => change == null,
      },
      start: attr(cTn, 'masterRel') == 'nextClick'
          ? NodeStart.nextClick
          : childrenNamed(
              conditions,
              'cond',
            ).any((c) => attr(c, 'evt') == 'end')
          ? NodeStart.afterParent
          : NodeStart.withParent,
      children: children,
      change: change,
    );
  }

  /// `indefinite` waits for a click, which is what starts the step.
  static double _delay(XmlElement? conditions) =>
      double.tryParse(attr(child(conditions, 'cond'), 'delay') ?? '') ?? 0;

  /// A `p:cMediaNode`: a sound of its own to play, or how a shape's plays.
  TimeNode? _media(XmlElement? e) {
    if (e == null) return null;
    final volume = intAttr(e, 'vol', 50000) / 100000;
    // PowerPoint's own full volume is written as 80 %.
    final loud = boolAttr(e, 'mute', false) ? 0.0 : math.min(1.0, volume / 0.8);
    final cTn = child(e, 'cTn');
    final target = child(e, 'tgtEl');
    final sound = keepSound(relAttr(child(target, 'sndTgt'), 'embed'));
    if (sound != null) {
      return TimeNode(
        delay: _delay(child(cTn, 'stCondLst')),
        duration: 0,
        change: SoundChange(sound, volume: loud),
      );
    }
    final shape = int.tryParse(attr(child(target, 'spTgt'), 'spid') ?? '');
    if (shape != null) {
      final loops = attr(cTn, 'repeatCount') == 'indefinite';
      final hidden = !boolAttr(e, 'showWhenStopped', true);
      final slides = intAttr(e, 'numSld', 1);
      final fills = boolAttr(e.parentElement, 'fullScrn', false);
      final rewinds = attr(cTn, 'fill') == 'remove';
      media[shape] = (file, {video = false, start = 0, cut = 0}) => SlideMedia(
        file,
        volume: loud,
        loops: loops,
        hidden: hidden,
        // A video is over when its slide leaves.
        slides: video ? 1 : slides,
        video: video,
        start: start,
        cut: cut,
        fills: fills,
        rewinds: rewinds,
      );
    }
    return null;
  }

  /// The first piece of each chart or diagram that is animated piece by piece.
  final Map<int, String> _firstPiece = {};

  AnimationTarget? _target(XmlElement? behaviour) {
    final shape = at(behaviour, ['tgtEl', 'spTgt']);
    final id = int.tryParse(attr(shape, 'spid') ?? '');
    if (id == null) return null;
    // shortcut: a chart or diagram comes whole, with its first piece; the steps
    // of its other pieces are left out, until pieces are drawn on their own.
    if (child(shape, 'graphicEl') case final piece?) {
      final name = piece.toXmlString();
      if ((_firstPiece[id] ??= name) != name) return null;
    }
    final part = at(shape, ['txEl', 'pRg']);
    return AnimationTarget(
      id,
      part: part == null
          ? null
          : (intAttr(part, 'st', 0), intAttr(part, 'end', 0)),
      background: child(shape, 'bg') != null,
    );
  }

  Change? _change(XmlElement e, XmlElement? behaviour) {
    final target = _target(behaviour);
    if (target == null) return null;
    final name = at(behaviour, [
      'attrNameLst',
      'attrName',
    ])?.innerText.trim().toLowerCase();
    switch (e.name.local) {
      case 'set':
        return _set(e, target, name);
      case 'anim':
        return _values(e, target, name);
      case 'animEffect':
        final filter = attr(e, 'filter') ?? '';
        if (filter == 'image') {
          final opacity = RegExp(r'opacity:\s*([\d.]+)')
              .firstMatch(attr(e, 'prLst') ?? '')?[1];
          return opacity == null
              ? null
              : ValueChange(target, AnimatedValue.opacity, [
                  (0, opacity, null),
                ]);
        }
        return attr(e, 'transition') == 'none'
            ? null
            : FilterChange(
                target,
                filter,
                shows: attr(e, 'transition') != 'out',
              );
      case 'animMotion':
        final path = attr(e, 'path');
        if (path != null) return MotionChange(target, path);
        final by = _point(child(e, 'by')) ?? _point(child(e, 'to'));
        return by == null
            ? null
            : MotionChange(target, 'M 0 0 L ${by.$1} ${by.$2}');
      case 'animRot':
        return TurnChange(target, intAttr(e, 'by', 0) / 60000);
      case 'animScale':
        final from = _point(child(e, 'from')) ?? (1.0, 1.0);
        final to = _point(child(e, 'to'));
        final by = _point(child(e, 'by'));
        if (to == null && by == null) return null;
        return GrowChange(
          target,
          from: from,
          to: to ?? (from.$1 * by!.$1, from.$2 * by.$2),
        );
      case 'animClr':
        final what = _colourOf(name);
        if (what == null) return null;
        final to = _colour(child(e, 'to'));
        final rgb = at(e, ['by', 'rgb']), hsl = at(e, ['by', 'hsl']);
        double share(XmlElement e, String a) => intAttr(e, a, 0) / 100000;
        return ColourChange(
          target,
          what,
          to: to,
          rgb: rgb == null
              ? null
              : (share(rgb, 'r'), share(rgb, 'g'), share(rgb, 'b')),
          hsl: hsl == null
              ? null
              : (
                  intAttr(hsl, 'h', 0) / 60000,
                  share(hsl, 's'),
                  share(hsl, 'l'),
                ),
        );
      case 'cmd':
        return _command(target.shape, attr(e, 'cmd') ?? '');
    }
    return null;
  }

  static (double, double)? _point(XmlElement? e) => e == null
      ? null
      : (intAttr(e, 'x', 0) / 100000, intAttr(e, 'y', 0) / 100000);

  static ColourOf? _colourOf(String? name) => switch (name) {
    'fillcolor' || 'fill.color' => ColourOf.fill,
    'stroke.color' => ColourOf.line,
    'style.color' => ColourOf.text,
    'ppt_c' => ColourOf.all,
    _ => null,
  };

  Color? _colour(XmlElement? e) => switch (colourChild(e)) {
    null => null,
    final c => resolveColor(c, colours),
  };

  static Change? _command(int shape, String command) {
    final play = RegExp(r'^playFrom\(([\d.]*)\)').firstMatch(command);
    if (play != null) {
      return MediaChange(
        shape,
        MediaCommand.play,
        from: (double.tryParse(play[1]!) ?? 0) * 1000,
      );
    }
    return switch (command) {
      'play' || 'resume' => MediaChange(shape, MediaCommand.play),
      'togglePause' => MediaChange(shape, MediaCommand.toggle),
      'pause' => MediaChange(shape, MediaCommand.pause),
      'stop' => MediaChange(shape, MediaCommand.stop),
      _ => null,
    };
  }

  /// The number, word or formula of a `p:val`, `p:to`...
  static String? _value(XmlElement? e) {
    for (final v in e?.childElements ?? const <XmlElement>[]) {
      final text = attr(v, 'val');
      if (text != null && v.name.local.endsWith('Val')) return text;
    }
    return null;
  }

  Change? _set(XmlElement e, AnimationTarget target, String? name) {
    final to = child(e, 'to');
    final value = _value(to)?.toLowerCase();
    final what = _colourOf(name);
    if (what != null) {
      final colour = _colour(child(to, 'clrVal') ?? to);
      return colour == null ? null : ColourChange(target, what, to: colour);
    }
    if (value == null) return null;
    final animated = _animated(name);
    if (animated != null) {
      return ValueChange(target, animated, [(0, value, null)]);
    }
    return switch (name) {
      'style.visibility' => VisibilityChange(
        target,
        visible: value != 'hidden',
      ),
      'style.fontweight' => TextStyleChange(target, bold: value == 'bold'),
      'style.fontstyle' => TextStyleChange(target, italic: value == 'italic'),
      'style.textdecorationunderline' => TextStyleChange(
        target,
        underline: value == 'true' || value == '1' || value == '-1',
      ),
      _ => null,
    };
  }

  static AnimatedValue? _animated(String? name) => switch (name) {
    'ppt_x' => AnimatedValue.x,
    'ppt_y' => AnimatedValue.y,
    'ppt_w' => AnimatedValue.width,
    'ppt_h' => AnimatedValue.height,
    'r' || 'ppt_r' || 'style.rotation' => AnimatedValue.turn,
    'xshear' => AnimatedValue.lean,
    'style.opacity' => AnimatedValue.opacity,
    _ => null,
  };

  Change? _values(XmlElement e, AnimationTarget target, String? name) {
    final value = _animated(name);
    if (value == null) return null;
    final keys = <(double, String, String?)>[
      for (final tav in childrenNamed(child(e, 'tavLst'), 'tav'))
        if (_value(child(tav, 'val')) case final v?)
          (
            (double.tryParse(attr(tav, 'tm') ?? '') ?? 0) / 100000,
            v,
            switch (attr(tav, 'fmla')) {
              '' => null,
              final formula => formula,
            },
          ),
    ];
    final by = attr(e, 'by');
    if (keys.isEmpty) {
      final to = attr(e, 'to') ?? by;
      if (to == null) return null;
      final own = by != null && attr(e, 'to') == null;
      keys
        ..add((0, attr(e, 'from') ?? (own ? '0' : _own(value)), null))
        ..add((1, to, null));
      return ValueChange(target, value, keys, adds: own);
    }
    return ValueChange(
      target,
      value,
      keys,
      jumps: attr(e, 'calcmode') == 'discrete',
    );
  }

  /// What [value] is while nothing changes it.
  static String _own(AnimatedValue value) => switch (value) {
    AnimatedValue.x => '#ppt_x',
    AnimatedValue.y => '#ppt_y',
    AnimatedValue.width => '#ppt_w',
    AnimatedValue.height => '#ppt_h',
    AnimatedValue.turn || AnimatedValue.lean => '0',
    AnimatedValue.opacity => '1',
  };

  /// PowerPoint's name for a slide change, in the file or in its menu.
  static String _kindOf(XmlElement effect) => switch (effect.name.local) {
    'prstTrans' => attr(effect, 'prst') ?? '',
    'prism' => switch ((
      boolAttr(effect, 'isContent', false),
      boolAttr(effect, 'isInverted', false),
    )) {
      (false, false) => 'cube',
      (false, true) => 'box',
      (true, false) => 'rotate',
      (true, true) => 'orbit',
    },
    final name => name,
  };

  /// The versions of a slide's `p:transition` that PowerPoint wrote.
  static List<XmlElement> _transitions(XmlElement? slide) => [
    ?child(slide, 'transition'),
    for (final both in childrenNamed(slide, 'AlternateContent'))
      for (final version in both.childElements) ?child(version, 'transition'),
  ];

  /// What brings the next slide: time (milliseconds), a click, both or none.
  ({double? after, bool onClick}) advance(XmlElement? slide) {
    final first = _transitions(slide).firstOrNull;
    return (
      after: double.tryParse(attr(first, 'advTm') ?? ''),
      onClick: boolAttr(first, 'advClick', true),
    );
  }

  /// A slide's `p:transition`: of the versions a newer PowerPoint wrote, the
  /// first that can be drawn, with the time of the newest.
  SlideChange? transition(XmlElement? slide) {
    final versions = _transitions(slide);
    if (versions.isEmpty) return null;
    double? duration;
    XmlElement? effect;
    for (final v in versions) {
      for (final a in v.attributes) {
        // p14:dur, in milliseconds.
        if (a.name.local == 'dur') duration ??= double.tryParse(a.value);
      }
      effect ??= v.childElements
          .where((e) => drawnTransitions.contains(_kindOf(e)))
          .firstOrNull;
    }
    final first = versions.first;
    final split = effect?.name.local == 'split';
    final play = at(first, ['sndAc', 'stSnd']);
    final sound = keepSound(relAttr(child(play, 'snd'), 'embed'));
    final stops = at(first, ['sndAc', 'endSnd']) != null;
    if (effect == null && sound == null && !stops) return null;
    return SlideChange(
      effect == null ? 'cut' : _kindOf(effect),
      direction:
          attr(effect, split ? 'orient' : 'dir') ??
          // Those of 2013 go to the left, or the other way round.
          (boolAttr(effect, 'invX', false) ? 'r' : ''),
      option:
          (split ? attr(effect, 'dir') : attr(effect, 'spokes')) ??
          attr(effect, 'pattern') ??
          (boolAttr(effect, 'thruBlk', false) ? 'black' : ''),
      duration:
          duration ??
          switch (attr(first, 'spd')) {
            'slow' => 1000,
            'med' => 750,
            _ => 500,
          },
      sound: sound,
      soundLoops: boolAttr(play, 'loop', false),
      stopsSound: stops,
    );
  }
}

/// The transitions that are drawn; others use the simpler one PowerPoint
/// writes beside them for older versions (a fade, most often).
const drawnTransitions = {
  'fade', 'cut', 'push', 'wipe', 'split', 'cover', 'pull', 'zoom', 'circle', //
  'diamond', 'plus', 'wedge', 'wheel', 'blinds', 'checker', 'comb', 'dissolve',
  'randomBar', 'strips', 'newsflash', 'random', 'pan', 'wheelReverse',
  'morph', ...spaceChanges,
};
