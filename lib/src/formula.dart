import 'dart:math' as math;

/// What [formula] comes to (`#ppt_x+sin(2*pi*$)/3`), with [names] for
/// `ppt_x`, `ppt_y`, `ppt_w` and `ppt_h` and [value] for `$`; null when it is
/// not a formula.
double? evaluate(
  String formula,
  Map<String, double> names, {
  double value = 0,
}) {
  try {
    final reader = _Reader(formula.toLowerCase(), names, value);
    final out = reader.sum();
    return reader.done && out.isFinite ? out : null;
  } on FormatException {
    return null;
  }
}

class _Reader {
  _Reader(this.text, this.names, this.value);

  final String text;
  final Map<String, double> names;
  final double value;
  int at = 0;

  void _space() {
    while (at < text.length && text.codeUnitAt(at) <= 32) {
      at++;
    }
  }

  bool get done {
    _space();
    return at == text.length;
  }

  bool _take(String sign) {
    _space();
    if (!text.startsWith(sign, at)) return false;
    at += sign.length;
    return true;
  }

  double sum() {
    var out = _product();
    while (true) {
      if (_take('+')) {
        out += _product();
      } else if (_take('-')) {
        out -= _product();
      } else {
        return out;
      }
    }
  }

  double _product() {
    var out = _signed();
    while (true) {
      if (_take('*')) {
        out *= _signed();
      } else if (_take('/')) {
        out /= _signed();
      } else {
        return out;
      }
    }
  }

  double _signed() {
    if (_take('-')) return -_signed();
    if (_take('+')) return _signed();
    final base = _one();
    return _take('^') ? math.pow(base, _signed()).toDouble() : base;
  }

  static final _number = RegExp(r'(\d+\.?\d*|\.\d+)(e[-+]?\d+)?');
  static final _word = RegExp(r'[a-z_]+');

  double _one() {
    if (_take('(')) {
      final out = sum();
      if (!_take(')')) throw const FormatException();
      return out;
    }
    if (_take(r'$')) return value;
    _take('#');
    if (_number.matchAsPrefix(text, at) case final m?) {
      at = m.end;
      return double.parse(m[0]!);
    }
    final word = _word.matchAsPrefix(text, at);
    if (word == null) throw const FormatException();
    at = word.end;
    final name = word[0]!;
    if (names[name] case final known?) return known;
    if (name == 'pi') return math.pi;
    if (name == 'e') return math.e;
    if (!_take('(')) throw const FormatException();
    final a = sum();
    final b = _take(',') ? sum() : null;
    if (!_take(')')) throw const FormatException();
    return switch (name) {
      'abs' => a.abs(),
      'acos' => math.acos(a),
      'asin' => math.asin(a),
      'atan' => math.atan(a),
      'ceil' => a.ceilToDouble(),
      'cos' => math.cos(a),
      'cosh' => (math.exp(a) + math.exp(-a)) / 2,
      'deg' => a * 180 / math.pi,
      'exp' => math.exp(a),
      'floor' => a.floorToDouble(),
      'ln' => math.log(a),
      'max' => math.max(a, b ?? a),
      'min' => math.min(a, b ?? a),
      'rad' => a * math.pi / 180,
      'rand' => a * math.Random(at).nextDouble(),
      'sin' => math.sin(a),
      'sinh' => (math.exp(a) - math.exp(-a)) / 2,
      'sqrt' => math.sqrt(a),
      'tan' => math.tan(a),
      'tanh' => 1 - 2 / (math.exp(2 * a) + 1),
      _ => throw const FormatException(),
    };
  }
}
