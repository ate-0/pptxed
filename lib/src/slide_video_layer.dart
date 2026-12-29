import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'slide_model.dart';
import 'slide_player.dart';

/// The videos that play on the slide in front, each in its place. It goes right
/// under what [SlidePlayer.paint] draws, just as big: the slide is open there,
/// so what lies on a video stays on it.
class SlideVideoLayer extends StatelessWidget {
  const SlideVideoLayer({super.key, required this.player});

  final SlidePlayer player;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => ListenableBuilder(
      listenable: player,
      builder: (context, _) => ClipRect(
        child: Stack(
          textDirection: TextDirection.ltr,
          children: [
            for (final (:element, :fills, :video) in player.videos)
              if (fills)
                Positioned.fill(
                  key: ObjectKey(video),
                  child: ColoredBox(
                    color: const Color(0xFF000000),
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: video.aspectRatio,
                        child: video.picture,
                      ),
                    ),
                  ),
                )
              else
                _placed(
                  element,
                  box.maxWidth / player.deck.size.width,
                  ObjectKey(video),
                  video.picture!,
                ),
          ],
        ),
      ),
    ),
  );

  /// [picture] where [e] lies, [px] to the EMU. What was cropped lies outside
  /// its box, where the slide is not open.
  static Widget _placed(SlideElement e, double px, Key key, Widget picture) {
    final at = Rect.fromLTRB(
      e.box.left * px,
      e.box.top * px,
      e.box.right * px,
      e.box.bottom * px,
    );
    final crop = switch (e) {
      PictureElement(:final crop?) when crop.width > 0 && crop.height > 0 =>
        crop,
      _ => const Rect.fromLTRB(0, 0, 1, 1),
    };
    final whole = Size(at.width / crop.width, at.height / crop.height);
    return Positioned.fromRect(
      key: key,
      rect: at,
      child: Transform.rotate(
        angle: e.rotation * math.pi / 180,
        child: Transform.flip(
          flipX: e.flipH,
          flipY: e.flipV,
          child: Stack(
            textDirection: TextDirection.ltr,
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: -crop.left * whole.width,
                top: -crop.top * whole.height,
                width: whole.width,
                height: whole.height,
                child: picture,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
