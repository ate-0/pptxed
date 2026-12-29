import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pptxed/pptxed.dart';

import 'slide_show_test.dart' show Heard;

void main() {
  testWidgets('the example, from the first slide to the end', (tester) async {
    final heard = Heard();
    final deck = parsePptx(File('example/assets/show.pptx').readAsBytesSync());
    final player = SlidePlayer(deck, sounds: heard);
    var ended = 0;
    // 80 pixels to the inch, the slide 75 from the top.
    tester.view.physicalSize = const Size(1066.67, 750);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Offset at(double x, double y) => Offset(x * 80, 75 + y * 80);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SlideShowView(player: player, onEnd: () => ended++),
      ),
    );
    Future<void> tap(Offset where) async {
      await tester.tapAt(where);
      await tester.pump();
      // The speaker's picture is decoded outside the test's clock.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
    }

    await tester.pumpAndSettle();
    expect(player.steps.value, (next: true, back: false));
    await tap(at(6.6, 5.4)); // Start
    expect(player.index, 1);
    expect(heard.log, ['chime']);
    for (var line = 0; line < 4; line++) {
      expect(player.steps.value.next, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
    }
    expect(player.steps.value, (next: false, back: true));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(player.index, 1);
    await tap(at(6, 6.5));
    expect(player.index, 2);
    for (var step = 0; step < 4; step++) {
      await tap(at(6, 6.5));
    }
    expect(heard.log.last, 'whoosh');
    await tap(at(6, 6.5));
    expect(player.index, 3);

    await tap(at(3, 4.8)); // Show the answer
    await tap(at(8, 4.8)); // Ding
    await tap(at(11, 4.8)); // the speaker
    expect(heard.log.sublist(heard.log.length - 3), [
      'whoosh stopped',
      'chime',
      'tune over and over',
    ]);
    expect((player.index, ended), (3, 0));
    await tap(at(5, 6.3)); // End
    expect(ended, 1);
    await tap(at(12, 6.5)); // on from the last slide
    expect(ended, 2);
    await tap(at(2, 6.3)); // First slide
    expect(player.index, 0);
    expect(heard.log.last, 'tune stopped');
    await tester.pumpWidget(const SizedBox());
    player.dispose();
  });

  testWidgets('slides go on by themselves, over and over', (tester) async {
    const empty = SlideModel(elements: [], after: 1000);
    const waits = SlideModel(elements: [], after: 1000, onClick: false);
    SlidePlayer playerOf({required bool loops}) => SlidePlayer(
      Deck(
        size: const Size(9144000, 5143500),
        slides: const [empty, waits],
        images: const {},
        loops: loops,
      ),
      sounds: Heard(),
    );
    var ended = 0;
    Future<void> show(SlidePlayer player) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SlideShowView(player: player, onEnd: () => ended++),
      ),
    );
    const second = Duration(milliseconds: 1010);

    final once = playerOf(loops: false);
    await show(once);
    await tester.pump(second);
    expect(once.index, 1);
    await tester.pump(second);
    expect((once.index, ended), (1, 1));

    final again = playerOf(loops: true);
    await show(again);
    await tester.pump(second);
    expect(again.index, 1);
    await tester.tapAt(const Offset(400, 300)); // "On mouse click" is off
    expect(again.index, 1);
    await tester.pump(second);
    expect((again.index, ended), (0, 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect((again.index, ended), (0, 1)); // on from the last one: the first

    // Out of sight it stands still.
    for (final state in ['inactive', 'hidden', 'paused']) {
      tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.values.byName(state),
      );
    }
    await tester.pump(second * 3);
    expect(again.index, 0);
    for (final state in ['hidden', 'inactive', 'resumed']) {
      tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.values.byName(state),
      );
    }
    await tester.pump(second);
    expect(again.index, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(second * 3);
    expect(again.index, 1);
    once.dispose();
    again.dispose();
  });
}
