import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_win/video_player_win_plugin.dart';

import 'device_files.dart';
import 'slide_model.dart';
import 'slide_sounds.dart';
import 'slide_timing.dart';

/// Plays the videos of slides.
abstract interface class SlideVideos {
  /// Gets [media] of [deck] ready: its slide is in front.
  void prepare(Deck deck, SlideMedia media);

  /// Starts [media] of [deck], [from] this far in. [onShow] when there is a
  /// [SlideVideo.picture]; [onEnd] when it is over by itself, or cannot be
  /// played.
  SlideVideo start(
    Deck deck,
    SlideMedia media, {
    Duration from,
    VoidCallback? onShow,
    VoidCallback? onEnd,
  });

  Future<void> dispose();
}

/// A video that plays. When it was over, [resume] plays it again.
abstract interface class SlideVideo implements SlideSound {
  /// Its moving picture, which fills the room it gets; null when there is none
  /// yet.
  Widget? get picture;

  /// Its width by its height.
  double get aspectRatio;
}

/// The device's own player. A video it cannot play is left a picture, and so is
/// every video on Linux: `video_player` has nothing there unless the app adds it.
class DeviceVideos implements SlideVideos {
  DeviceVideos() {
    // An app would have to name this package itself for Flutter to find it.
    if (!kIsWeb && Platform.isWindows) WindowsVideoPlayer.registerWith();
  }

  final DeviceFiles _files = DeviceFiles();
  final Set<_DeviceVideo> _playing = {};

  Future<String> _file(Deck deck, String part) => _files.of(part, (to) async {
    if (deck.videos[part] case final bytes?) {
      await File(to).writeAsBytes(bytes);
    } else {
      await _takeOut(deck.path!, part, to);
    }
  });

  /// Piece by piece, away from the screen's thread: videos can be bigger than
  /// the memory.
  static Future<void> _takeOut(String path, String part, String to) =>
      Isolate.run(() {
        final zip = InputFileStream(path), out = OutputFileStream(to);
        try {
          ZipDecoder().decodeStream(zip).findFile(part)!.writeContent(out);
        } finally {
          out.closeSync();
          zip.closeSync();
        }
      });

  @override
  void prepare(Deck deck, SlideMedia media) {
    if (!kIsWeb) _file(deck, media.sound).ignore();
  }

  @override
  SlideVideo start(
    Deck deck,
    SlideMedia media, {
    Duration from = Duration.zero,
    VoidCallback? onShow,
    VoidCallback? onEnd,
  }) {
    Future<VideoPlayerController> open() async {
      final options = VideoPlayerOptions(mixWithOthers: true);
      if (!kIsWeb) {
        final file = File(await _file(deck, media.sound));
        return VideoPlayerController.file(file, videoPlayerOptions: options);
      }
      // shortcut: the whole video as an address, fine for some tens of
      // megabytes; an object URL when web apps show longer ones. The browser
      // looks for itself which kind of video it is.
      return VideoPlayerController.networkUrl(
        Uri.dataFromBytes(deck.videos[media.sound]!, mimeType: 'video/mp4'),
        videoPlayerOptions: options,
      );
    }

    late final _DeviceVideo video;
    video = _DeviceVideo(open, media, from, onShow, onEnd, () {
      _playing.remove(video);
    });
    _playing.add(video);
    return video;
  }

  @override
  Future<void> dispose() async {
    await Future.wait([for (final v in _playing.toList()) v._end()]);
    await _files.dispose();
  }
}

class _DeviceVideo implements SlideVideo {
  _DeviceVideo(
    Future<VideoPlayerController> Function() open,
    this._media,
    Duration from,
    this._onShow,
    this._onEnd,
    this._gone,
  ) {
    _last = () async {
      try {
        final player = await open();
        if (_stopped) return;
        _player = player;
        await player.initialize();
        if (_stopped) return;
        if (!player.value.isInitialized) throw StateError('no video in it');
        await player.setVolume(_media.volume);
        // One that was trimmed starts again from where it was cut.
        await player.setLooping(
          _media.loops && _media.start == 0 && _media.cut == 0,
        );
        if (from > Duration.zero) await player.seekTo(from);
        _from = player.value.position;
        player.addListener(_watch);
        if (_plays) await player.play();
      } catch (e) {
        _failed(e);
      }
    }();
  }

  final SlideMedia _media;
  final VoidCallback? _onShow, _onEnd;
  final VoidCallback _gone;

  VideoPlayerController? _player;
  late Future<void> _last;
  Duration _from = Duration.zero;
  bool _plays = true, _over = false, _stopped = false;

  @override
  Widget? picture;

  @override
  double get aspectRatio => _player?.value.aspectRatio ?? 1;

  void _failed(Object e) {
    if (_stopped) return;
    debugPrint('pptxed: a video could not be played ($e).');
    picture = null;
    _onEnd?.call();
  }

  void _watch() {
    final player = _player!;
    final now = player.value;
    if (_stopped || _over) return;
    if (now.hasError) return _failed(now.errorDescription!);
    // Not before it moves: until then some devices show black.
    if (picture == null && now.position > _from) {
      picture = VideoPlayer(player);
      _onShow?.call();
    }
    final end = now.duration - Duration(milliseconds: _media.cut.round());
    if (!now.isCompleted && (_media.cut == 0 || now.position < end)) return;
    _over = true;
    if (_media.loops) return resume();
    pause();
    _onEnd?.call();
  }

  /// Does [what] after everything asked before.
  void _do(Future<void> Function(VideoPlayerController) what) {
    _last = _last.then((_) async {
      final player = _player;
      if (_stopped || player == null) return;
      try {
        await what(player);
      } catch (e) {
        _failed(e);
      }
    });
  }

  @override
  void pause() {
    _plays = false;
    _do((p) => p.pause());
  }

  @override
  void resume() {
    _plays = true;
    _do((p) async {
      if (_over) {
        // At its end the player goes to its last moment by itself: after that.
        await p.pause();
        await p.seekTo(Duration(milliseconds: _media.start.round()));
        _over = false;
      }
      await p.play();
    });
  }

  @override
  void stop() => unawaited(_end());

  Future<void> _end() async {
    if (_stopped) return;
    _stopped = true;
    _gone();
    try {
      // Where there is no player at all, this would wait for one for ever.
      await _player?.dispose().timeout(const Duration(seconds: 2));
    } catch (e) {
      debugPrint('pptxed: a video could not be stopped ($e).');
    }
  }
}
