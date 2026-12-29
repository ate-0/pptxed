import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Files for the device's own players, which do not all take bytes. Each is
/// made once, and they last until [dispose].
class DeviceFiles {
  static const _name = 'pptxed_media_';

  Future<Directory>? _folder;
  final Map<String, Future<String>> _files = {};

  /// The path of the file for [name], which [write] fills the first time.
  Future<String> of(String name, Future<void> Function(String path) write) =>
      _files[name] ??= () async {
        final folder = await (_folder ??= _make());
        final path = '${folder.path}/${_files.length}${kindOf(name)}';
        await write(path);
        return path;
      }();

  /// `.mp3` for `music.mp3`.
  static String kindOf(String name) {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot).toLowerCase();
  }

  static Future<Directory> _make() async {
    final all = await getTemporaryDirectory();
    // An app that was closed by the device left its files; videos are big.
    final old = DateTime.now().subtract(const Duration(days: 1));
    try {
      await for (final e in all.list()) {
        if (e is Directory &&
            e.uri.pathSegments.reversed.skip(1).first.startsWith(_name) &&
            (await e.stat()).modified.isBefore(old)) {
          await e.delete(recursive: true);
        }
      }
    } catch (e) {
      debugPrint('pptxed: could not delete old files ($e).');
    }
    return all.createTemp(_name);
  }

  Future<void> dispose() async {
    try {
      await Future.wait(_files.values).catchError((_) => const <String>[]);
      await (await _folder)?.delete(recursive: true);
    } catch (e) {
      debugPrint('pptxed: could not delete its files ($e).');
    }
  }
}
