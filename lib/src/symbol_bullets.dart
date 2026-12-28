/// PowerPoint's bullets often come from symbol fonts, where the letter `§` is
/// drawn as a small square. Without those fonts (all of Android) the letters
/// themselves would show, so a bullet becomes the ordinary character that looks
/// like it: one the bundled fonts or the device's symbols have, and none that is
/// drawn as a coloured emoji.
library;

/// The character for [char] of [font], or null when [font] is no symbol font.
/// One that is not listed becomes `•`: still a bullet, never a letter.
String? symbolBullet(String? font, String char) {
  final table = _tables[font?.trim().toLowerCase()];
  if (table == null) return null;
  return table[_code(char)] ?? '•';
}

/// The place in the font, 0x20 to 0xFF. Files hold it as that character, as one
/// of the private characters U+F020 to U+F0FF, or as Windows-1252 has it.
int _code(String char) {
  final c = char.isEmpty ? 0 : char.runes.first;
  if (c >= 0xF000 && c <= 0xF0FF) return c - 0xF000;
  final windows = _windows1252.indexOf(String.fromCharCode(c));
  return windows < 0 ? c : 0x80 + windows;
}

/// 0x80 to 0x9F in Windows-1252; a space where there is none (never asked for:
/// a space is found first at 0x81, which no table has).
const _windows1252 = '€ ‚ƒ„…†‡ˆ‰Š‹Œ Ž  ‘’“”•–—˜™š›œ žŸ';

const _tables = <String, Map<int, String>>{
  'wingdings': {
    0x46: '☞',
    0x4A: '☺',
    0x6C: '●',
    0x6D: '○',
    0x6E: '■',
    0x6F: '□',
    0x70: '□',
    0x71: '❑',
    0x72: '❒',
    0x73: '◆',
    0x74: '◆',
    0x75: '◆',
    0x76: '❖',
    0x77: '◆',
    0xA0: '▪',
    0xA1: '○',
    0xA2: '○',
    0xA7: '▪',
    0xA8: '□',
    0xAB: '★',
    0xD8: '➢',
    0xE0: '→',
    0xE8: '➔',
    0xF0: '⇨',
    0xFB: '✗',
    0xFC: '✓',
    0xFD: '☒',
    0xFE: '☑',
  },
  'wingdings 2': {
    0x50: '✓',
    0x52: '☑',
    0x97: '●',
    0x98: '●',
    0x9F: '▪',
    0xA1: '■',
    0xA2: '■',
    0xA3: '□',
    0xAE: '◆',
  },
  'wingdings 3': {
    0x70: '▲',
    0x75: '►',
    0x77: '▷',
    0x7D: '►',
    0x84: '►',
    0x9A: '→',
  },
  'webdings': {
    0x34: '►',
    0x3C: '■',
    0x3D: '●',
    0x61: '✓',
    0x67: '■',
    0x6E: '●',
    0x72: '✗',
  },
  'symbol': {0xA8: '♦', 0xAE: '→', 0xDE: '⇒'},
};
