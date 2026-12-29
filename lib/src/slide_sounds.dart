import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Plays the sounds of slides.
abstract interface class SlideSounds {
  /// Starts [bytes], a sound file whose name is [name] (it says which kind),
  /// [from] this far in; [onEnd] when it is over by itself.
  SlideSound start(
    String name,
    Uint8List bytes, {
    double volume,
    bool loops,
    Duration from,
    VoidCallback? onEnd,
  });

  Future<void> dispose();
}

/// A sound that plays.
abstract interface class SlideSound {
  void pause();
  void resume();
  void stop();
}

/// The device's own player. A sound it cannot play is left out.
class DeviceSounds implements SlideSounds {
  Future<Directory>? _folder;
  final Map<String, Future<String>> _files = {};
  final Set<_DeviceSound> _playing = {};

  /// `.mp3` for `music.mp3`.
  static String _kindOf(String name) {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot).toLowerCase();
  }

  /// A browser wants to be told.
  static const _mimeTypes = {
    '.wav': 'audio/wav',
    '.mp3': 'audio/mpeg',
    '.m4a': 'audio/mp4',
    '.mp4': 'audio/mp4',
    '.aac': 'audio/aac',
    '.ogg': 'audio/ogg',
    '.wma': 'audio/x-ms-wma',
  };

  /// Every device plays files, but not every one plays bytes.
  Future<String> _file(String name, Uint8List bytes) =>
      _files[name] ??= () async {
        final folder = await (_folder ??= getTemporaryDirectory().then(
          (d) => d.createTemp('pptxed'),
        ));
        final file = File('${folder.path}/${_files.length}${_kindOf(name)}');
        await file.writeAsBytes(bytes);
        return file.path;
      }();

  @override
  SlideSound start(
    String name,
    Uint8List bytes, {
    double volume = 1,
    bool loops = false,
    Duration from = Duration.zero,
    VoidCallback? onEnd,
  }) {
    late final _DeviceSound sound;
    sound = _DeviceSound(() {
      if (_playing.remove(sound)) onEnd?.call();
    });
    _playing.add(sound);
    sound._do((player) async {
      // Two sounds at once: neither takes the speaker from the other.
      await player.setAudioContext(
        AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers)
            .build(),
      );
      await player.setReleaseMode(loops ? ReleaseMode.loop : ReleaseMode.stop);
      await player.play(
        kIsWeb
            ? BytesSource(bytes, mimeType: _mimeTypes[_kindOf(name)])
            : DeviceFileSource(await _file(name, bytes)),
        volume: volume,
        position: from == Duration.zero ? null : from,
      );
    });
    return sound;
  }

  @override
  Future<void> dispose() async {
    for (final sound in _playing.toList()) {
      sound.stop();
    }
    try {
      await (await _folder)?.delete(recursive: true);
    } catch (e) {
      debugPrint('pptxed: could not delete the sound files ($e).');
    }
  }
}

class _DeviceSound implements SlideSound {
  _DeviceSound(this._over);

  final VoidCallback _over;
  final AudioPlayer _player = AudioPlayer();
  late final StreamSubscription<void> _end = _player.onPlayerComplete.listen(
    (_) => stop(),
    onError: (Object _) => stop(),
  );
  Future<void> _last = Future.value();
  bool _stopped = false;

  /// Does [what] after everything asked before.
  void _do(Future<void> Function(AudioPlayer) what) {
    _end;
    _last = _last.then((_) async {
      if (_stopped) return;
      try {
        await what(_player);
      } catch (e) {
        debugPrint('pptxed: a sound could not be played ($e).');
        stop();
      }
    });
  }

  @override
  void pause() => _do((p) => p.pause());

  @override
  void resume() => _do((p) => p.resume());

  @override
  void stop() {
    if (_stopped) return;
    _stopped = true;
    _over();
    _last = _last.then((_) async {
      try {
        await _end.cancel();
        await _player.dispose();
      } catch (e) {
        debugPrint('pptxed: a sound could not be stopped ($e).');
      }
    });
  }
}
