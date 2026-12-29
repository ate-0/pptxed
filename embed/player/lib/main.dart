import 'dart:js_interop';

import 'package:flutter/widgets.dart';
import 'package:pptxed/pptxed.dart';

/// Tells the page (`web/page.html`) that the player is there.
@JS('pptxedReady')
external void _ready(_Player player);

/// What the page's `pptxed` object calls.
extension type _Player._(JSObject _) implements JSObject {
  external factory _Player({
    JSFunction open,
    JSFunction next,
    JSFunction back,
    JSFunction goTo,
  });
}

@JS('pptxed.onEnd')
external JSFunction? get _onEnd;

final _show = ValueNotifier<SlidePlayer?>(null);
final _problem = ValueNotifier('');
final _view = GlobalKey<SlideShowViewState>();

void main() {
  runApp(const _Page());
  _ready(
    _Player(
      open: _open.toJS,
      next: (() => _view.currentState?.next()).toJS,
      back: (() => _view.currentState?.back()).toJS,
      goTo: ((int index) => _view.currentState?.goTo(index)).toJS,
    ),
  );
}

/// Shows the file; gives back the number of slides.
int _open(JSUint8Array file) {
  final Deck deck;
  try {
    deck = parsePptx(file.toDart);
  } on SlideFileException catch (e) {
    _problem.value = e.message;
    rethrow;
  }
  final before = _show.value;
  _problem.value = '';
  _show.value = SlidePlayer(deck);
  before?.dispose();
  return deck.slides.length;
}

class _Page extends StatelessWidget {
  const _Page();

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: ColoredBox(
      color: const Color(0xFF000000),
      child: ListenableBuilder(
        listenable: Listenable.merge([_show, _problem]),
        builder: (context, _) => switch ((_problem.value, _show.value)) {
          ('', final player?) => SlideShowView(
            key: _view,
            player: player,
            onEnd: () => _onEnd?.callAsFunction(),
          ),
          (final problem, _) => Center(
            child: Text(
              problem,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 20),
            ),
          ),
        },
      ),
    ),
  );
}
