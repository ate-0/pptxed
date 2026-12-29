import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pptxed/pptxed.dart';
import 'package:pptxed/src/formula.dart';
import 'package:pptxed/src/slide_motion.dart';
import 'package:pptxed/src/slide_timeline.dart';

import 'parser_objects_test.dart' show bytes, edited, layoutRel, ns, rels;

const _inch = 914400;

/// A blue square of an inch, [id] inches from the left.
String _square(int id, {String click = '', String text = ''}) =>
    '<p:sp><p:nvSpPr><p:cNvPr id="$id" name="S$id">$click</p:cNvPr>'
    '<p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm>'
    '<a:off x="${id * _inch}" y="0"/><a:ext cx="$_inch" cy="$_inch"/></a:xfrm>'
    '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom>'
    '<a:solidFill><a:srgbClr val="0000FF"/></a:solidFill></p:spPr>$text</p:sp>';

/// A speaker picture with the sound rId21.
const _speaker =
    '<p:pic><p:nvPicPr><p:cNvPr id="6" name="Music">'
    '<a:hlinkClick r:id="" action="ppaction://media"/></p:cNvPr><p:cNvPicPr/>'
    '<p:nvPr><a:audioFile r:link="rId21"/></p:nvPr></p:nvPicPr><p:blipFill/>'
    '<p:spPr><a:xfrm><a:off x="${6 * _inch}" y="0"/>'
    '<a:ext cx="$_inch" cy="$_inch"/></a:xfrm></p:spPr></p:pic>';

String _target(int id, [String inside = '']) =>
    '<p:tgtEl><p:spTgt spid="$id">$inside</p:spTgt></p:tgtEl>';

String _show(int id, {bool visible = true, int delay = 0, String of = ''}) =>
    '<p:set><p:cBhvr><p:cTn dur="1" fill="hold"><p:stCondLst>'
    '<p:cond delay="$delay"/></p:stCondLst></p:cTn>${_target(id, of)}'
    '<p:attrNameLst><p:attrName>style.visibility</p:attrName></p:attrNameLst>'
    '</p:cBhvr><p:to><p:strVal val="${visible ? 'visible' : 'hidden'}"/></p:to>'
    '</p:set>';

String _fade(int id, int dur, {String way = 'in'}) =>
    '<p:animEffect transition="$way" filter="fade"><p:cBhvr>'
    '<p:cTn dur="$dur"/>${_target(id)}</p:cBhvr></p:animEffect>';

/// A step: started by a click, or by itself.
String _step(String effects, {bool auto = false, String after = ''}) =>
    '<p:par><p:cTn fill="hold"><p:stCondLst><p:cond delay="indefinite"/>'
    '${auto ? '<p:cond evt="onBegin" delay="0"/>' : ''}</p:stCondLst>'
    '<p:childTnLst><p:par><p:cTn fill="hold"><p:stCondLst>'
    '<p:cond delay="0"/></p:stCondLst><p:childTnLst><p:par>'
    '<p:cTn presetID="10" presetClass="entr" fill="hold"><p:stCondLst>'
    '<p:cond delay="0"/></p:stCondLst><p:childTnLst>$effects</p:childTnLst>'
    '$after</p:cTn></p:par></p:childTnLst></p:cTn></p:par></p:childTnLst>'
    '</p:cTn></p:par>';

String _timing(String main, {String more = ''}) =>
    '<p:timing><p:tnLst><p:par><p:cTn dur="indefinite" nodeType="tmRoot">'
    '<p:childTnLst><p:seq><p:cTn dur="indefinite" nodeType="mainSeq">'
    '<p:childTnLst>$main</p:childTnLst></p:cTn></p:seq>$more</p:childTnLst>'
    '</p:cTn></p:par></p:tnLst></p:timing>';

String _whoosh =
    '<p:subTnLst><p:audio><p:cMediaNode vol="80000">'
    '<p:cTn display="0" masterRel="sameClick"><p:stCondLst>'
    '<p:cond evt="begin" delay="0"/></p:stCondLst></p:cTn>'
    '<p:tgtEl><p:sndTgt r:embed="rId20"/></p:tgtEl></p:cMediaNode></p:audio>'
    '</p:subTnLst>';

/// `text.pptx` with these shapes and animations on its third slide.
Deck _deck(
  String shapes, {
  String after = '',
  Map<String, String> parts = const {},
}) => parsePptx(
  edited(
    bytes('text'),
    parts: {
      'ppt/slides/slide3.xml':
          '<p:sld $ns><p:cSld><p:spTree><p:nvGrpSpPr>'
          '<p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
          '<p:grpSpPr/>$shapes</p:spTree></p:cSld>$after</p:sld>',
      'ppt/slides/_rels/slide3.xml.rels':
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '${layoutRel()}'
          '<Relationship Id="rId20" Type="$rels/audio" Target="../media/whoosh.wav"/>'
          '<Relationship Id="rId21" Type="$rels/audio" Target="../media/music.m4a"/>'
          '</Relationships>',
      'ppt/media/whoosh.wav': 'RIFF whoosh',
      'ppt/media/music.m4a': 'music',
      ...parts,
    },
  ),
);

const _slide = 2;

/// Writes down what is played.
class Heard implements SlideSounds {
  final List<String> log = [];
  final Map<String, VoidCallback?> ends = {};

  @override
  SlideSound start(
    String name,
    Uint8List bytes, {
    double volume = 1,
    bool loops = false,
    Duration from = Duration.zero,
    VoidCallback? onEnd,
  }) {
    final short = name.split('/').last.split('.').first;
    log.add('$short${loops ? ' over and over' : ''}');
    ends[short] = onEnd;
    return _HeardSound(short, log);
  }

  @override
  Future<void> dispose() async {}
}

class _HeardSound implements SlideSound {
  _HeardSound(this.name, this.log);
  final String name;
  final List<String> log;

  @override
  void pause() => log.add('$name paused');
  @override
  void resume() => log.add('$name on');
  @override
  void stop() => log.add('$name stopped');
}

/// The middle of the square [id], in EMU.
ui.Offset _on(int id) => ui.Offset((id + 0.5) * _inch, 0.5 * _inch);

/// How blue the square [id] is, from 0 (white) to 1, in its lower right corner
/// (where it has no text).
Future<double> _blue(WidgetTester tester, SlidePlayer player, int id) async {
  final size = player.deck.size;
  final height = 400 * size.height / size.width;
  final rec = ui.PictureRecorder();
  player.paint(ui.Canvas(rec), ui.Rect.fromLTWH(0, 0, 400, height), 400);
  final picture = rec.endRecording();
  final data = await tester.runAsync(() async {
    final image = await picture.toImage(400, height.round());
    return image.toByteData(format: ui.ImageByteFormat.rawRgba);
  });
  final at = ui.Offset(id + 0.93, 0.93) * _inch.toDouble() * (400 / size.width);
  final i = (at.dy.round() * 400 + at.dx.round()) * 4;
  return 1 - data!.getUint8(i) / 255; // white has red in it, blue has none
}

Future<void> _wait(WidgetTester tester, int milliseconds) async {
  await tester.pump(); // the clock starts with the next frame
  await tester.pump(Duration(milliseconds: milliseconds));
}

void main() {
  test('formulas', () {
    const at = {'ppt_x': 0.5, 'ppt_w': 0.2};
    for (final (formula, value, out) in [
      ('#ppt_x', 0.0, 0.5),
      ('1+#ppt_w/2', 0.0, 1.1),
      ('(-#ppt_w/2)', 0.0, -0.1),
      ('ppt_x-.03', 0.0, 0.47),
      (r'#ppt_w*sin(2.5*pi*$)', 1.0, 0.2),
      (r'#ppt_x+(cos(-2*pi*(1-$))*-#ppt_x)*(1-$)', 1.0, 0.5),
      ('2^3-1', 0.0, 7.0),
      ('-1.5e1', 0.0, -15.0),
    ]) {
      expect(evaluate(formula, at, value: value), closeTo(out, 1e-9));
    }
    for (final no in ['visible', '1+', '(1', 'sin', '1/0', '']) {
      expect(evaluate(no, at), isNull, reason: no);
    }
  });

  test('motion paths: absolute and relative, curves, closed', () {
    void at(String path, double share, double x, double y) {
      final p = pointOn(path, share);
      expect(p.dx, closeTo(x, 0.002), reason: path);
      expect(p.dy, closeTo(y, 0.002), reason: path);
    }

    at('M 0 0 L 0.25 0 E', 1, 0.25, 0);
    at('M 0 0 L 0.25 0 E', 0.5, 0.125, 0);
    at('M 0 0 l 0.1 0.1 l 0.1 -0.1 E', 1, 0.2, 0);
    at('M0,0C0,0.1 0.2,0.1 0.2,0', 1, 0.2, 0);
    at('M 0 0 L 0.1 0 L 0.1 0.1 Z', 1, 0, 0);
    at('M 0 0 E', 1, 0, 0);
    at('nonsense', 1, 0, 0);
  });

  test('times: delay, repeat, back and forth, speeding up', () {
    const target = AnimationTarget(2);
    double at(TimeNode n, double now, {bool passed = false}) {
      final line = SlideTimeline(SlideTiming(steps: [AnimationStep(n)]));
      line.next(0);
      final done = line.at(now);
      return done.isEmpty ? -1 : done.single.$2;
    }

    const turn = TurnChange(target, 90);
    const late = TimeNode(delay: 500, duration: 1000, change: turn);
    expect(at(late, 400), -1);
    expect(at(late, 1000), 0.5);
    expect(at(late, 9000), 1);
    const gone = TimeNode(duration: 1000, holds: false, change: turn);
    expect(at(gone, 1001), -1);
    const twice = TimeNode(duration: 1000, repeat: 2, change: turn);
    expect(at(twice, 1250), 0.25);
    expect(at(twice, 2500), 1);
    const back = TimeNode(duration: 1000, autoReverse: true, change: turn);
    expect(at(back, 1750), 0.25);
    expect(at(back, 2500), 0);
    const fast = TimeNode(duration: 1000, accelerate: 1, change: turn);
    expect(at(fast, 500), 0.25);
    const slow = TimeNode(duration: 1000, decelerate: 1, change: turn);
    expect(at(slow, 500), 0.75);
  });

  testWidgets('a click plays the next animation, its sound with it', (
    tester,
  ) async {
    final heard = Heard();
    final player = SlidePlayer(
      _deck(
        _square(2) + _square(3) + _square(4),
        after: _timing(
          _step(_show(2) + _fade(2, 1000), after: _whoosh) +
              _step(
                _fade(3, 400, way: 'out') +
                    _show(3, visible: false, delay: 399),
              ),
        ),
      ),
      sounds: heard,
    )..show(_slide);
    expect(player.performs(0), isTrue);
    final moving = SlidePlayer(player.deck, onlyMoving: true);
    expect(moving.performs(_slide), isTrue);
    expect(moving.performs(0), isFalse);
    moving.dispose();
    expect(player.steps.value, (next: true, back: false));
    // What an animation brings in is not there yet; the others are.
    expect(await _blue(tester, player, 2), 0);
    expect(await _blue(tester, player, 3), 1);
    expect(await _blue(tester, player, 4), 1);

    expect(player.next(), isTrue);
    expect(heard.log, ['whoosh']);
    await _wait(tester, 500);
    expect(await _blue(tester, player, 2), closeTo(0.5, 0.02));
    await _wait(tester, 600);
    expect(await _blue(tester, player, 2), 1);
    expect(tester.binding.transientCallbackCount, 0); // the clock rests

    // The next click in the middle of an animation ends it first.
    expect(player.next(), isTrue);
    await _wait(tester, 200);
    expect(await _blue(tester, player, 3), closeTo(0.5, 0.02));
    expect(player.next(), isTrue);
    await tester.pump();
    expect(await _blue(tester, player, 3), 0);
    expect(player.steps.value, (next: false, back: true));
    expect(player.next(), isFalse); // now the next slide

    // Back takes one away at a time.
    expect(player.back(), isTrue);
    expect(await _blue(tester, player, 3), 1);
    expect(await _blue(tester, player, 2), 1);
    expect(player.back(), isTrue);
    expect(await _blue(tester, player, 2), 0);
    expect(player.back(), isFalse); // now the slide before
    expect(heard.log, ['whoosh']);
    player.dispose();
  });

  testWidgets('coming back to a slide: all played already, in silence', (
    tester,
  ) async {
    final heard = Heard();
    final player = SlidePlayer(
      _deck(
        _square(2),
        after:
            '<p:transition><p:push/><p:sndAc><p:stSnd>'
            '<p:snd r:embed="rId20" name="whoosh.wav"/></p:stSnd></p:sndAc>'
            '</p:transition>${_timing(_step(_show(2), after: _whoosh))}',
      ),
      sounds: heard,
    )..show(_slide - 1);
    player.show(_slide, back: true);
    expect(await _blue(tester, player, 2), 1);
    expect(player.steps.value, (next: false, back: true));
    expect(heard.log, isEmpty);
    expect(tester.binding.transientCallbackCount, 0);
    player.dispose();
  });

  testWidgets('a slide change, its sound, then what starts by itself', (
    tester,
  ) async {
    final heard = Heard();
    final player = SlidePlayer(
      _deck(
        _square(2) + _square(3),
        after:
            '<mc:AlternateContent xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006">'
            '<mc:Choice Requires="p14"><p:transition spd="slow" '
            'xmlns:p14="http://schemas.microsoft.com/office/powerpoint/2010/main" '
            'p14:dur="1000"><p14:notYetKnown/><p:sndAc><p:stSnd loop="1">'
            '<p:snd r:embed="rId20" name="w"/></p:stSnd></p:sndAc></p:transition>'
            '</mc:Choice><mc:Fallback><p:transition spd="slow"><p:fade/>'
            '</p:transition></mc:Fallback></mc:AlternateContent>'
            '${_timing(_step(_show(2) + _fade(2, 200), auto: true))}',
      ),
      sounds: heard,
    );
    final change = player.deck.slides[_slide].transition!;
    expect((change.kind, change.duration), ('fade', 1000));
    player.show(_slide);
    await _blue(tester, player, 2); // the player learns its size
    player.next();
    heard.log.clear();
    player
      ..show(0)
      ..show(_slide);
    expect(heard.log.last, 'whoosh over and over');
    await _wait(tester, 500);
    expect(await _blue(tester, player, 3), closeTo(0.5, 0.02));
    expect(await _blue(tester, player, 2), 0);
    await tester.pump(const Duration(milliseconds: 500));
    expect(await _blue(tester, player, 3), 1);
    await tester.pump(const Duration(milliseconds: 100));
    expect(await _blue(tester, player, 2), closeTo(0.5, 0.02));
    await tester.pump(const Duration(milliseconds: 200));
    expect(await _blue(tester, player, 2), 1);

    // A click during the change ends it.
    player
      ..show(0)
      ..show(_slide);
    await _wait(tester, 100);
    expect(player.next(), isTrue);
    expect(await _blue(tester, player, 3), 1);
    await _wait(tester, 300);
    expect(await _blue(tester, player, 2), 1);
    player.dispose();
  });

  testWidgets('Morph and changes in 3-D, played', (tester) async {
    for (final (effect, half) in [
      // What is new fades in during the second half.
      ('<p159:morph xmlns:p159="p159" option="byObject"/>', 0.5),
      ('<p14:prism xmlns:p14="p14"/>', null),
      ('<p14:prism xmlns:p14="p14" isContent="1"/>', null),
    ]) {
      final player = SlidePlayer(
        _deck(
          _square(2),
          after: '<p:transition spd="slow">$effect</p:transition>',
        ),
        sounds: Heard(),
      )..show(_slide);
      await _blue(tester, player, 2); // the player learns its size
      player
        ..show(0)
        ..show(_slide);
      final time = player.deck.slides[_slide].transition!.duration.round();
      await _wait(tester, time ~/ 4);
      if (half != null) expect(await _blue(tester, player, 2), 0);
      await tester.pump(Duration(milliseconds: time ~/ 2));
      if (half != null) {
        expect(await _blue(tester, player, 2), closeTo(half, 0.03));
      }
      await tester.pump(Duration(milliseconds: time ~/ 2));
      expect(await _blue(tester, player, 2), 1);
      expect(tester.binding.transientCallbackCount, 0);
      player.dispose();
    }
  });

  test('when a slide goes on by itself, as the file says', () {
    const never = '<p:transition advClick="0"/>';
    const timed = '<p:transition advTm="4000"><p:fade/></p:transition>';
    Deck deck(String transition, [String show = '']) => _deck(
      _square(2),
      after: transition,
      parts: {
        if (show.isNotEmpty)
          'ppt/presProps.xml': '<p:presentationPr $ns>$show</p:presentationPr>',
      },
    );
    ({double? after, bool onClick, bool loops}) read(Deck d) => (
      after: d.slides[_slide].after,
      onClick: d.slides[_slide].onClick,
      loops: d.loops,
    );

    expect(read(deck('')), (after: null, onClick: true, loops: false));
    expect(read(deck(timed)), (after: 4000, onClick: true, loops: false));
    expect(read(deck(never)), (after: null, onClick: false, loops: false));
    expect(deck(never).slides[_slide].transition, isNull);
    expect(read(deck(timed, '<p:showPr loop="1"/>')), (
      after: 4000,
      onClick: true,
      loops: true,
    ));
    expect(read(deck(timed, '<p:showPr useTimings="0"/>')).after, isNull);
    expect(read(deck(timed, '<p:showPr><p:kiosk/></p:showPr>')).loops, isTrue);
  });

  testWidgets('the time of a slide: clicks nobody makes, then on', (
    tester,
  ) async {
    var up = 0;
    final player = SlidePlayer(
      _deck(
        _square(2) + _square(3),
        after:
            '<p:transition advTm="3000"/>'
            '${_timing(_step(_show(2)) + _step(_show(3) + _fade(3, 2500)))}',
      ),
      sounds: Heard(),
    )..onTimeUp = () => up++;
    Future<void> seconds(double s) async {
      for (var i = 0; i < s * 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    player.show(_slide);
    await _blue(tester, player, 2); // its pictures are there
    await seconds(1.5); // the first click, after a third of the time
    expect(
      (await _blue(tester, player, 2), player.steps.value.next),
      (1, true),
    );
    await seconds(1); // the second one: 2.5 seconds long
    expect(player.steps.value.next, isFalse);
    await seconds(1);
    expect(up, 0); // it still moves
    await seconds(1.5); // the movement comes to its end first
    expect((await _blue(tester, player, 3), up), (1, 1));

    // Nobody listens: it waits for a click, until someone listens again.
    player
      ..show(0)
      ..show(_slide)
      ..onTimeUp = null;
    await seconds(10);
    expect((player.steps.value.next, up), (true, 1));
    player
      ..next()
      ..next()
      ..onTimeUp = () => up++;
    await seconds(4);
    expect(up, 2);
    player.dispose();
    await seconds(10);
    expect(up, 2);
  });

  testWidgets('buttons: a sound, a sound with a jump, a trigger', (
    tester,
  ) async {
    final heard = Heard();
    const snd = '<a:snd r:embed="rId20" name="whoosh.wav"/>';
    final player = SlidePlayer(
      _deck(
        _square(
              2,
              click:
                  '<a:hlinkClick r:id="" action="ppaction://noaction">$snd</a:hlinkClick>',
            ) +
            _square(
              3,
              click:
                  '<a:hlinkClick r:id="" action="ppaction://hlinkshowjump?jump=nextslide">$snd</a:hlinkClick>',
            ) +
            _square(4) +
            _square(5),
        after: _timing(
          '',
          more:
              '<p:seq><p:cTn fill="hold" nodeType="interactiveSeq"><p:stCondLst>'
              '<p:cond evt="onClick" delay="0">${_target(4)}</p:cond></p:stCondLst>'
              '<p:childTnLst>${_step(_show(5) + _fade(5, 300))}</p:childTnLst>'
              '</p:cTn></p:seq>',
        ),
      ),
      sounds: heard,
    )..show(_slide);

    expect(player.answers(_on(2)), isTrue);
    var tap = player.tap(_on(2));
    expect(tap.used, isTrue);
    expect(tap.link, isA<SoundLink>());
    expect(heard.log, ['whoosh']);
    tap = player.tap(_on(3));
    expect((tap.link! as JumpLink).jump, SlideJump.next);
    expect(heard.log, ['whoosh', 'whoosh stopped', 'whoosh']);

    expect(await _blue(tester, player, 5), 0);
    expect(player.answers(_on(5)), isFalse);
    expect(player.tap(_on(5)).used, isFalse);
    expect(player.next(), isFalse); // a trigger is not for any click
    expect(player.answers(_on(4)), isTrue);
    expect(player.tap(_on(4)), (used: true, link: null));
    await _wait(tester, 400);
    expect(await _blue(tester, player, 5), 1);
    // Again, from the start.
    player.tap(_on(4));
    await _wait(tester, 150);
    expect(await _blue(tester, player, 5), closeTo(0.5, 0.02));
    player.dispose();
  });

  testWidgets('music: by itself, paused and on with a tap, over slides', (
    tester,
  ) async {
    final heard = Heard();
    String node(String more) =>
        '<p:audio><p:cMediaNode vol="80000" numSld="2"$more><p:cTn '
        'repeatCount="indefinite" fill="hold" display="0"><p:stCondLst>'
        '<p:cond delay="indefinite"/></p:stCondLst></p:cTn>${_target(6)}'
        '</p:cMediaNode></p:audio>';
    final play =
        '<p:cmd type="call" cmd="playFrom(0.0)"><p:cBhvr>'
        '<p:cTn dur="1" fill="hold"/>${_target(6)}</p:cBhvr></p:cmd>';
    final deck = _deck(
      _square(2) + _speaker,
      after: _timing(_step(play, auto: true), more: node('')),
    );
    final media = deck.slides[_slide].media[6]!;
    expect((media.loops, media.slides, media.volume), (true, 2, 1.0));
    final player = SlidePlayer(deck, sounds: heard)..show(_slide);
    await tester.pump();
    expect(heard.log, ['music over and over']);
    expect(player.tap(_on(6)).used, isTrue);
    expect(heard.log.last, 'music paused');
    player.tap(_on(6));
    expect(heard.log.last, 'music on');
    player.show(_slide - 1); // it goes on for one more slide
    expect(heard.log.last, 'music on');
    player.show(_slide);
    expect(heard.log.sublist(3), ['music stopped', 'music over and over']);
    // When it is over by itself, a tap plays it again.
    heard.ends['music']!();
    player.tap(_on(6));
    expect(heard.log.last, 'music over and over');
    player.stopSounds();
    expect(heard.log.last, 'music stopped');
    player.dispose();
  });

  testWidgets('text comes in paragraph by paragraph; colours change', (
    tester,
  ) async {
    const text =
        '<p:txBody><a:bodyPr/><a:p><a:r><a:t>One</a:t></a:r></a:p>'
        '<a:p><a:r><a:t>Two</a:t></a:r></a:p></p:txBody>';
    String part(int n) => '<p:txEl><p:pRg st="$n" end="$n"/></p:txEl>';
    final deck = _deck(
      _square(2, text: text),
      after: _timing(
        _step(_show(2, of: part(0))) +
            _step(_show(2, of: part(1))) +
            _step(
              '<p:animClr clrSpc="rgb"><p:cBhvr><p:cTn dur="1000" fill="hold"/>'
              '${_target(2)}<p:attrNameLst><p:attrName>fillcolor</p:attrName>'
              '</p:attrNameLst></p:cBhvr><p:to><a:srgbClr val="FF00FF"/></p:to>'
              '</p:animClr>',
            ),
      ),
    );
    final targets = deck.slides[_slide].timing!.steps
        .map((s) => s.root.children.single.children.single.children.single)
        .map((n) => n.change!.target!.part);
    expect(targets, [(0, 0), (1, 1), null]);
    final player = SlidePlayer(deck, sounds: Heard())..show(_slide);
    // The square itself is there from the start, only its text is not.
    expect(await _blue(tester, player, 2), 1);
    player
      ..next()
      ..next()
      ..next();
    await _wait(tester, 500);
    expect(await _blue(tester, player, 2), closeTo(0.5, 0.02)); // half red
    player.dispose();
  });

  testWidgets('a diagram animated piece by piece comes whole, in one step', (
    tester,
  ) async {
    String piece(String id) => '<p:graphicEl><a:dgm id="{$id}"/></p:graphicEl>';
    final deck = _deck(
      _square(2),
      after: _timing(
        _step(_show(2, of: piece('A'))) + _step(_show(2, of: piece('B'))),
      ),
    );
    expect(deck.slides[_slide].timing!.steps, hasLength(1));
  });

  test('every slide of the test files still has what it had', () {
    for (final name in ['text', 'shapes', 'tables', 'pictures', 'arabic']) {
      final deck = parsePptx(bytes(name));
      expect(deck.sounds, isEmpty);
      expect(deck.slides.every((s) => s.timing == null), isTrue);
    }
  });
}
