import 'dart:typed_data';

/// [bytes] without the big parts of a PNG that are not its picture (what a
/// drawing program keeps in it for itself). Flutter's decoder collects such a
/// part in small steps and copies all of it at each step, on the app's main
/// thread: 95 MB of it froze the app. Anything but such a PNG is returned as
/// it is.
Uint8List lightPng(Uint8List bytes, {int limit = 1 << 20}) {
  const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  if (bytes.length < 8) return bytes;
  for (var i = 0; i < 8; i++) {
    if (bytes[i] != signature[i]) return bytes;
  }
  final data = ByteData.sublistView(bytes);
  final kept = BytesBuilder(copy: false);
  // From where on nothing was kept yet; each part is its length, its name,
  // that many bytes and a checksum.
  var from = 0, at = 8;
  while (at + 8 <= bytes.length) {
    final length = data.getUint32(at);
    final end = at + 12 + length;
    // A small first letter: not needed to show the picture. fdAT are the
    // later pictures of a moving one.
    final extra = bytes[at + 4] & 0x20 != 0;
    final name = String.fromCharCodes(bytes, at + 4, at + 8);
    if (extra && length > limit && name != 'fdAT') {
      kept.add(Uint8List.sublistView(bytes, from, at));
      from = end < bytes.length ? end : bytes.length;
    }
    at = end;
  }
  if (from == 0) return bytes;
  kept.add(Uint8List.sublistView(bytes, from));
  return kept.takeBytes();
}
