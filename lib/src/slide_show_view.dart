import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import 'slide_links.dart';
import 'slide_model.dart';
import 'slide_player.dart';
import 'slide_video_layer.dart';

/// A slide show: as big as fits, in the middle. A tap, `→`, the space bar or a
/// clicker plays the next animation or turns the slide; `←` goes back. The
/// slide's own buttons and links work.
class SlideShowView extends StatefulWidget {
  const SlideShowView({
    super.key,
    required this.player,
    this.onEnd,
    this.openUrl,
  });

  /// The presentation. Whoever made it disposes of it.
  final SlidePlayer player;

  /// The show is over: on from the last slide, or a slide's "End show" button.
  final VoidCallback? onEnd;

  /// Opens a web link from a slide; the browser by default.
  final void Function(String url)? openUrl;

  @override
  State<SlideShowView> createState() => SlideShowViewState();
}

/// Reached with a `GlobalKey<SlideShowViewState>`, for buttons of your own.
class SlideShowViewState extends State<SlideShowView> {
  /// The slide shown before this one (PowerPoint's "last slide viewed").
  int? _lastViewed;

  SlidePlayer get _player => widget.player;

  /// Out of sight, there is silence, and the slides wait.
  late final AppLifecycleListener _outOfSight = AppLifecycleListener(
    onPause: () {
      _player
        ..stopSounds()
        ..onTimeUp = null;
    },
    onRestart: () => _player.onTimeUp = _timeUp,
  );

  void _timeUp() => goTo(_player.index + 1);

  @override
  void dispose() {
    _outOfSight.dispose();
    _player.onTimeUp = null;
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _outOfSight;
    if (_player.index < 0) _player.show(0);
    _player.onTimeUp = _timeUp;
  }

  @override
  void didUpdateWidget(SlideShowView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player == _player) return;
    oldWidget.player.onTimeUp = null;
    _lastViewed = null;
    if (_player.index < 0) _player.show(0);
    _player.onTimeUp = _timeUp;
  }

  /// Brings slide [index] (from 0) to the front; after the last one the show ends.
  void goTo(int index, {bool back = false}) {
    if (index >= _player.deck.slides.length) {
      if (!_player.deck.loops) return widget.onEnd?.call();
      index = 0;
    }
    final before = _player.index;
    _player.show(index, back: back);
    if (_player.index != before) _lastViewed = before;
  }

  /// The next animation, or the next slide.
  void next() {
    if (!_player.next()) goTo(_player.index + 1);
  }

  /// One animation or slide back.
  void back() {
    if (!_player.back()) goTo(_player.index - 1, back: true);
  }

  void _follow(SlideLink link) {
    switch (link) {
      case JumpLink(:final jump):
        switch (jump) {
          case SlideJump.next:
            goTo(_player.index + 1);
          case SlideJump.previous:
            goTo(_player.index - 1);
          case SlideJump.first:
            goTo(0);
          case SlideJump.last:
            goTo(_player.deck.slides.length - 1);
          case SlideJump.lastViewed:
            if (_lastViewed case final last?) goTo(last);
          case SlideJump.end:
            widget.onEnd?.call();
        }
      case SlideIndexLink(:final index):
        goTo(index);
      case WebLink(:final url):
        final open = widget.openUrl;
        final uri = Uri.tryParse(url);
        if (open != null) {
          open(url);
        } else if (uri != null) {
          launchUrl(uri, mode: LaunchMode.externalApplication).ignore();
        }
      case SoundLink():
        break; // played already
    }
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.pageDown ||
        key == LogicalKeyboardKey.space) {
      next();
    } else if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.pageUp) {
      back();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final size = _player.deck.size;
    return Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: Center(
        child: AspectRatio(
          aspectRatio: size.width / size.height,
          child: LayoutBuilder(
            builder: (context, box) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (tap) {
                final (:used, :link) = _player.tap(
                  pageToEmu(tap.localPosition, Offset.zero & box.biggest, size),
                  // About 8 screen pixels of room round each target.
                  slop: 8 * size.width / box.maxWidth,
                );
                if (link != null) _follow(link);
                if (used || _player.next()) return;
                if (_player.deck.slides[_player.index].onClick) {
                  goTo(_player.index + 1);
                }
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  SlideVideoLayer(player: _player),
                  RepaintBoundary(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _SlidePaint(
                        _player,
                        MediaQuery.devicePixelRatioOf(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SlidePaint extends CustomPainter {
  _SlidePaint(this.player, this.pixelRatio) : super(repaint: player);

  final SlidePlayer player;
  final double pixelRatio;

  @override
  void paint(Canvas canvas, Size size) =>
      player.paint(canvas, Offset.zero & size, size.width * pixelRatio);

  @override
  bool shouldRepaint(_SlidePaint old) =>
      old.player != player || old.pixelRatio != pixelRatio;
}
