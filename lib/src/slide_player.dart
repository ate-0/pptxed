import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import 'slide_change.dart';
import 'slide_change_3d.dart' show contentChanges;
import 'slide_deck.dart';
import 'slide_images.dart';
import 'slide_links.dart';
import 'slide_model.dart';
import 'slide_morph.dart';
import 'slide_sounds.dart';
import 'slide_stage.dart';
import 'slide_text.dart';
import 'slide_timeline.dart';
import 'slide_timing.dart';
import 'slide_videos.dart';

/// Runs a slide show: animations, the change from slide to slide, sounds,
/// videos, and what a tap on the slide does. Tells its listeners when it looks different.
///
/// The app says which slide is in front ([show]), and passes on clicks ([next],
/// [back], [tap]).
class SlidePlayer extends ChangeNotifier {
  SlidePlayer(
    this.deck, {
    this.fonts = const FontChoice(),
    this.onlyMoving = false,
    SlideSounds? sounds,
    SlideVideos? videos,
    SlideImages? images,
  }) : _sounds = sounds ?? DeviceSounds(),
       _videos = videos ?? DeviceVideos(),
       _images = images ?? SlideImages();

  /// Reads the PowerPoint at [path], away from the screen's thread. Throws a
  /// `SlideFileException` when it cannot be shown.
  static Future<SlidePlayer> open(String path) async =>
      SlidePlayer((await SlideDeck.open(path)).deck);

  final Deck deck;
  final FontChoice fonts;

  /// Slides where nothing moves are left for the app to draw ([performs] is
  /// false for them).
  final bool onlyMoving;
  final SlideSounds _sounds;
  final SlideVideos _videos;
  final SlideImages _images;

  int _index = -1;

  /// What is on the screen, and how far its animations are.
  SlideStage? _stage;
  SlideTimeline? _timeline;

  /// The slide change that is going on, and when it began.
  _Changing? _change;

  /// How wide the slide is drawn, in device pixels: as wide as the screen, until
  /// it is drawn for the first time.
  double _width =
      ui.PlatformDispatcher.instance.views.firstOrNull?.physicalSize.width ??
      1280;

  /// A drawing of the slide while nothing moves, so writing on it stays fast.
  ui.Image? _still;

  late final Ticker _ticker = Ticker(_tick);
  double _now = 0, _tickedFrom = 0;
  bool _disposed = false;

  /// The slide in front (-1: none yet).
  int get index => _index;

  /// Whether slide [i] is drawn by this player: every one, or with [onlyMoving]
  /// those that have animations or videos or come in with a slide change.
  bool performs(int i) {
    if (i < 0 || i >= deck.slides.length) return false;
    final slide = deck.slides[i];
    return !onlyMoving ||
        slide.timing != null ||
        slide.transition != null ||
        slide.media.values.any((m) => m.hidden || m.video);
  }

  /// The videos on the slide in front that can be seen, back to front, for the
  /// [SlideVideoLayer]; one that [fills] the slide lies over all of it.
  List<({SlideElement element, bool fills, SlideVideo video})> get videos => [
    if (_playing.isNotEmpty)
      for (final e in deck.slides[_index].elements)
        if (_playing[e.id]
            case _Playing(sound: final SlideVideo video, :final media)
            when video.picture != null)
          (element: e, fills: media.fills, video: video),
  ];

  /// Whether a click has something left to play on this slide, and whether
  /// going back takes an animation away before it leaves the slide.
  ValueListenable<({bool next, bool back})> get steps => _steps;
  final ValueNotifier<({bool next, bool back})> _steps = ValueNotifier((
    next: false,
    back: false,
  ));

  /// Called when the slide in front was there for its time ([SlideModel.after])
  /// and nothing moves any more: time for the next one. While this is null,
  /// slides wait for a click; set again, the slide's time starts again.
  VoidCallback? get onTimeUp => _onTimeUp;
  VoidCallback? _onTimeUp;
  set onTimeUp(VoidCallback? value) {
    _onTimeUp = value;
    _startClock();
  }

  Timer? _clock;

  /// The slide's time, shared out evenly over the clicks that nobody makes.
  double _share = 0;

  void _startClock() {
    _clock?.cancel();
    if (_onTimeUp == null || _index < 0 || _waiting || _change != null) return;
    final after = deck.slides[_index].after;
    if (after == null) return;
    _share = after / ((_timeline?.clicksLeft ?? 0) + 1);
    _wait(_share);
  }

  void _wait(double milliseconds) => _clock = Timer(
    Duration(microseconds: (milliseconds * 1000).ceil()),
    _timeUp,
  );

  void _timeUp() {
    final busy = _timeline?.busy(_now) ?? 0;
    if (busy > 0) return _wait(busy);
    if (!(_timeline?.hasNext ?? false)) return _onTimeUp?.call();
    next();
    _wait(_share);
  }

  double get _px => _width / deck.size.width;

  /// Brings slide [index] to the front. Coming [back] to it, it is as it was
  /// left: everything played, no slide change.
  void show(int index, {bool back = false}) {
    if (index == _index || index < 0 || index >= deck.slides.length) return;
    final before = _index;
    _index = index;
    _endMedia(index - before);
    if (!performs(index)) {
      _clear();
      _enter(back: back);
      _startClock();
      _prefetch();
      return;
    }
    final change = back || before < 0 ? null : deck.slides[index].transition;
    // The slide before is held as it was left, until this one is ready.
    final held = _stage == null ? null : _pictureOf(before);
    final left = _applied;
    _clear();
    _still = held;
    final from = change != null && change.kind != 'cut' ? before : null;
    void enter() {
      _stage = SlideStage(deck, index, _images, fonts);
      _enter(back: back);
      if (from != null) _change = _changing(change!, from, left);
      if (change != null) _transitionSound(change);
      if (_change == null) _begin();
      _go();
      _prefetch();
    }

    if (_images.missing(deck, index, _px).isEmpty &&
        (from == null || _images.missing(deck, from, _px).isEmpty)) {
      return enter();
    }
    unawaited(() async {
      if (from != null) await _images.prepare(deck, from, _px);
      await _images.prepare(deck, index, _px);
      if (!_disposed && _index == index) enter();
    }());
    notifyListeners();
  }

  /// Whether the slide in front waits for its pictures.
  bool get _waiting => _stage == null && performs(_index);

  void _enter({required bool back}) {
    for (final media in deck.slides[_index].media.values) {
      if (media.video) _videos.prepare(deck, media);
    }
    final timing = deck.slides[_index].timing;
    _timeline = timing == null ? null : SlideTimeline(timing, finished: back);
    if (back) _timeline?.sounds(double.infinity); // heard already
    _changed();
  }

  /// The change [by] from slide [from], as its animations had [left] it.
  _Changing _changing(SlideChange by, int from, List<Applied> left) {
    final old = SlideStage(deck, from, _images, fonts), next = _stage!;
    if (by.kind == 'morph') {
      final morph = SlideMorph(
        deck,
        from: from,
        to: next.index,
        seen: old.seen(left),
        next: next.seen(const []),
        images: _images,
        fonts: fonts,
        px: _px,
      );
      return (
        by: by,
        since: _now,
        paint: (c, whole, share) => morph.paint(c, _px, share),
        dispose: morph.dispose,
      );
    }
    // Each slide as one picture: cut in many drawings, their edges would show.
    final apart = contentChanges.contains(by.kind);
    final pictures = [
      _draw((c) => old.paint(c, _px, left, backdrop: !apart)),
      _draw((c) => next.paint(c, _px, const [], backdrop: !apart)),
      if (apart)
        for (final stage in [old, next])
          _draw((c) => stage.paint(c, _px, const [], content: false)),
    ];
    old.forget();
    return (
      by: by,
      since: _now,
      paint: (c, whole, share) {
        if (apart) {
          _image(c, pictures[2], whole);
          _image(c, pictures[3], whole, share);
        }
        paintTransition(c, whole, by, share, pictures[0], pictures[1]);
      },
      dispose: () {
        for (final picture in pictures) {
          picture.dispose();
        }
      },
    );
  }

  /// Slide [i] as it is now, as a picture.
  ui.Image _pictureOf(int i) {
    final own = _stage?.index == i ? _stage : null;
    final stage = own ?? SlideStage(deck, i, _images, fonts);
    final picture = _draw(
      (c) => stage.paint(c, _px, own == null ? const [] : _applied),
    );
    if (own == null) stage.forget();
    return picture;
  }

  ui.Image _draw(void Function(ui.Canvas) paint) {
    final recorder = ui.PictureRecorder();
    paint(ui.Canvas(recorder));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      math.max(1, _width.round()),
      math.max(1, (_px * deck.size.height).round()),
    );
    picture.dispose();
    return image;
  }

  List<Applied> get _applied => _timeline?.at(_now) ?? const [];

  /// Gets the pictures of the next slide ready, and lets go of old ones.
  void _prefetch() {
    final next = _index + 1;
    final needed = [
      if (performs(_index) || (performs(next) && _changes(next))) _index,
      if (performs(next)) next,
    ];
    _images.keepOnly({for (final i in needed) ...picturesOf(deck.slides[i])});
    unawaited(() async {
      for (final i in needed) {
        if (_disposed || _index != next - 1) return;
        await _images.prepare(deck, i, _px);
      }
    }());
  }

  bool _changes(int i) => (deck.slides[i].transition?.kind ?? 'cut') != 'cut';

  /// A click for "on": the next animation. False when there is none left: time
  /// for the next slide.
  bool next() {
    if (_waiting) return true;
    if (_change != null) {
      _endChange();
      _go();
      return true;
    }
    if (!(_timeline?.next(_now) ?? false)) return false;
    _go();
    return true;
  }

  /// A click for "back": takes the last animation away. False when there is
  /// none: time for the slide before.
  bool back() {
    if (_change != null || !(_timeline?.back(_now) ?? false)) return false;
    _go();
    return true;
  }

  /// A tap at [at] (EMU), [slop] wide: plays the sound or the animations of
  /// what lies there. [used] is whether anything did; a [link] is left for the
  /// app to follow.
  ({bool used, SlideLink? link}) tap(ui.Offset at, {double slop = 0}) {
    const nothing = (used: false, link: null);
    if (_index < 0 || _change != null || _waiting) return nothing;
    final slide = deck.slides[_index];
    if (videos.where((v) => v.fills).lastOrNull case final video?) {
      _command(MediaChange(video.element.id!, MediaCommand.toggle));
      return (used: true, link: null);
    }
    final applied = _applied;
    bool shown(SlideElement e) => _stage?.shows(e, applied) ?? true;
    final link = linkAt(slide, at, slop: slop, fonts: fonts, shown: shown);
    if (link?.sound case final sound?) _effect(sound, 1);
    for (final e in slide.elements.reversed) {
      final id = e.id;
      if (id == null || !shown(e) || !isOn(e, at, slop)) continue;
      if (_timeline?.trigger(id, _now) ?? false) {
        _go();
        return (used: true, link: link);
      }
      if (slide.media.containsKey(id) && link == null) {
        _command(MediaChange(id, MediaCommand.toggle));
        return (used: true, link: null);
      }
    }
    return link == null ? nothing : (used: true, link: link);
  }

  /// Whether a tap at [at] would do anything.
  bool answers(ui.Offset at, {double slop = 0}) {
    if (_index < 0 || _waiting) return false;
    if (videos.any((v) => v.fills)) return true;
    final slide = deck.slides[_index];
    final applied = _applied;
    bool shown(SlideElement e) => _stage?.shows(e, applied) ?? true;
    return slide.elements.any(
          (e) =>
              (slide.media.containsKey(e.id) ||
                  (slide.timing?.triggered.containsKey(e.id) ?? false)) &&
              shown(e) &&
              isOn(e, at, slop),
        ) ||
        linkAt(slide, at, slop: slop, fonts: fonts, shown: shown) != null;
  }

  /// Draws the slide in [into], [width] device pixels wide.
  void paint(ui.Canvas canvas, ui.Rect into, double width) {
    if ((width - _width).abs() > 0.5) {
      _width = width;
      if (_change != null) _endChange();
      if (_stage != null) _forgetStill();
      _sharpen();
    }
    final stage = _stage;
    final showing = videos;
    if (showing.any((v) => v.fills)) return;
    final canvasRect = ui.Offset.zero & into.size;
    canvas
      ..save()
      ..translate(into.left, into.top);
    if (stage == null) {
      _still == null
          ? canvas.drawRect(
              canvasRect,
              ui.Paint()..color = const ui.Color(0xFFFFFFFF),
            )
          : _image(canvas, _still!, canvasRect);
      canvas.restore();
      return;
    }
    if (!_moving && _change == null) {
      _still ??= _draw((c) => stage.paint(c, _px, _applied));
      _image(canvas, _still!, canvasRect);
    } else {
      final scale = into.width / _width;
      final whole = ui.Offset.zero & deck.size * _px;
      // Open in the slide, not in what is under it.
      if (showing.isNotEmpty) canvas.saveLayer(canvasRect, ui.Paint());
      canvas.scale(scale);
      if (_change case final change?) {
        change.paint(
          canvas,
          whole,
          ((_now - change.since) / change.by.duration).clamp(0.0, 1.0),
        );
      } else {
        stage.paint(canvas, _px, _applied);
      }
      if (showing.isNotEmpty) canvas.restore();
    }
    canvas.restore();
  }

  static void _image(
    ui.Canvas c,
    ui.Image image,
    ui.Rect into, [
    double opacity = 1,
  ]) => c.drawImageRect(
    image,
    ui.Offset.zero & ui.Size(image.width.toDouble(), image.height.toDouble()),
    into,
    ui.Paint()
      ..color = ui.Color.fromRGBO(0, 0, 0, opacity)
      ..filterQuality = ui.FilterQuality.medium,
  );

  /// The pictures again, for the size the slide has now.
  void _sharpen() {
    final index = _index;
    if (_images.missing(deck, index, _px).isEmpty) return;
    unawaited(() async {
      await _images.prepare(deck, index, _px);
      if (_disposed || _index != index) return;
      _stage?.forget();
      _changed();
    }());
  }

  bool get _moving => _timeline?.moving(_now) ?? false;

  void _go() {
    _changed();
    _hear();
    if (_ticker.isActive || !(_moving || _change != null)) return;
    _tickedFrom = _now;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    _now = _tickedFrom + elapsed.inMicroseconds / 1000;
    if (_change case final change?
        when _now - change.since >= change.by.duration) {
      _endChange();
    }
    _hear();
    if (!_moving && _change == null) _ticker.stop();
    _changed();
  }

  /// The slide change is over: what starts by itself does.
  void _endChange() {
    _dropChange();
    _begin();
  }

  void _begin() {
    _timeline?.begin(_now);
    _startClock();
  }

  void _dropChange() {
    _change?.dispose();
    _change = null;
  }

  void _changed() {
    _forgetStill();
    _stage?.videos = {for (final v in videos) v.element.id!};
    _steps.value = (
      next: _timeline?.hasNext ?? false,
      back: _timeline?.hasBack ?? false,
    );
    notifyListeners();
  }

  void _forgetStill() {
    _still?.dispose();
    _still = null;
  }

  void _clear() {
    _clock?.cancel();
    _ticker.stop();
    _dropChange();
    _stage?.forget();
    _stage = null;
    _timeline = null;
    _forgetStill();
  }

  // Sounds: one of an effect, a button or a slide change at a time (a new one
  // ends the one before, as in PowerPoint), and those of pictures and videos
  // beside it.

  SlideSound? _effectSound;
  final Map<int, _Playing> _playing = {};

  void _hear() {
    for (final change in _timeline?.sounds(_now) ?? const <Change>[]) {
      switch (change) {
        case SoundChange(:final sound, :final volume):
          _effect(sound, volume);
        case MediaChange():
          _command(change);
        default:
      }
    }
  }

  void _transitionSound(SlideChange t) {
    if (t.stopsSound) {
      _effectSound?.stop();
      _effectSound = null;
    }
    if (t.sound case final sound?) _effect(sound, 1, loops: t.soundLoops);
  }

  void _effect(String key, double volume, {bool loops = false}) {
    final bytes = deck.sounds[key];
    if (bytes == null) return;
    _effectSound?.stop();
    _effectSound = _sounds.start(key, bytes, volume: volume, loops: loops);
  }

  void _command(MediaChange change) {
    final id = change.shape;
    final now = _playing[id];
    switch (change.command) {
      case MediaCommand.toggle when now != null:
        now.paused ? now.sound.resume() : now.sound.pause();
        now.paused = !now.paused;
      case MediaCommand.play when now != null && now.paused:
        now.sound.resume();
        now.paused = false;
      case MediaCommand.play || MediaCommand.toggle:
        final media = deck.slides[_index].media[id];
        if (media == null) return;
        final from = Duration(
          milliseconds: (media.start + change.from).round(),
        );
        if (media.video) {
          now?.sound.stop();
          _startVideo(id, media, from);
          return;
        }
        final bytes = deck.sounds[media.sound];
        if (bytes == null) return;
        now?.sound.stop();
        late final _Playing playing;
        playing = _Playing(
          _sounds.start(
            media.sound,
            bytes,
            volume: media.volume,
            loops: media.loops,
            from: from,
            onEnd: () {
              if (_playing[id] == playing) _playing.remove(id);
            },
          ),
          media,
        );
        _playing[id] = playing;
      case MediaCommand.pause:
        if (now == null || now.paused) return;
        now.sound.pause();
        now.paused = true;
      case MediaCommand.stop:
        _playing.remove(id)?.sound.stop();
    }
  }

  void _startVideo(int id, SlideMedia media, Duration from) {
    late final SlideVideo video;
    late final _Playing playing;
    video = _videos.start(
      deck,
      media,
      from: from,
      onShow: () {
        if (_playing[id] == playing) _changed();
      },
      onEnd: () {
        if (_playing[id] != playing) return;
        playing.paused = true;
        if (media.rewinds || media.fills || video.picture == null) {
          _playing.remove(id);
          video.stop();
        }
        _changed();
      },
    );
    playing = _playing[id] = _Playing(video, media);
  }

  /// [by] slides on: ends the sounds that do not go on that far.
  void _endMedia(int by) => _end((playing) {
    playing.slides -= by.abs();
    return playing.slides <= 0;
  });

  /// Silence, and no videos: the show is over, or out of sight.
  void stopSounds() {
    _effectSound?.stop();
    _effectSound = null;
    _end((_) => true);
  }

  void _end(bool Function(_Playing) over) {
    var seen = false;
    for (final id in _playing.keys.toList()) {
      if (!over(_playing[id]!)) continue;
      final sound = _playing.remove(id)!.sound..stop();
      seen |= sound is SlideVideo;
    }
    if (seen) _changed();
  }

  @override
  void dispose() {
    _disposed = true;
    stopSounds();
    unawaited(_sounds.dispose());
    unawaited(_videos.dispose());
    _clear();
    _ticker.dispose();
    _images.dispose();
    _steps.dispose();
    super.dispose();
  }
}

/// A slide change as it is played: how it is drawn after a share of its time.
typedef _Changing = ({
  SlideChange by,
  double since,
  void Function(ui.Canvas c, ui.Rect whole, double share) paint,
  void Function() dispose,
});

class _Playing {
  _Playing(this.sound, this.media);
  final SlideSound sound;
  final SlideMedia media;

  /// How many slides, this one included, it goes on for.
  late int slides = media.slides;
  bool paused = false;
}
