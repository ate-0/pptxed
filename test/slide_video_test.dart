import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pptxed/pptxed.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'parser_objects_test.dart' show bytes, edited, layoutRel, ns, rels;
import 'slide_show_test.dart' show Heard;

const _inch = 914400;

/// A video (or what [inside] says) in a square of an inch, 2 inches from the
/// left.
String _video({
  String picture = '',
  String inside =
      '<a:videoFile r:link="rId30"/><p:extLst><p:ext uri="{DAA4B4D4}">'
      '<p14:media xmlns:p14="http://schemas.microsoft.com/office/powerpoint/2010/main" '
      'r:embed="rId31"><p14:trim st="1000" end="500.5"/></p14:media></p:ext></p:extLst>',
}) =>
    '<p:pic><p:nvPicPr><p:cNvPr id="2" name="Film">'
    '<a:hlinkClick r:id="" action="ppaction://media"/></p:cNvPr><p:cNvPicPr/>'
    '<p:nvPr>$inside</p:nvPr></p:nvPicPr><p:blipFill><a:blip r:embed="$picture"/>'
    '</p:blipFill><p:spPr><a:xfrm><a:off x="${2 * _inch}" y="0"/>'
    '<a:ext cx="$_inch" cy="$_inch"/></a:xfrm></p:spPr></p:pic>';

/// A blue square that lies on the lower right quarter of the video.
const _onIt =
    '<p:sp><p:nvSpPr><p:cNvPr id="3" name="Square"/><p:cNvSpPr/><p:nvPr/>'
    '</p:nvSpPr><p:spPr><a:xfrm><a:off x="${5 * _inch ~/ 2}" y="${_inch ~/ 2}"/>'
    '<a:ext cx="$_inch" cy="$_inch"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/>'
    '</a:prstGeom><a:solidFill><a:srgbClr val="0000FF"/></a:solidFill></p:spPr></p:sp>';

/// How the video plays: `p:video` with [more], its time ending as [fill] says.
String _timing({String more = '', String fill = 'hold', String node = ''}) =>
    '<p:timing><p:tnLst><p:par><p:cTn dur="indefinite" nodeType="tmRoot">'
    '<p:childTnLst><p:video$more><p:cMediaNode vol="40000"$node><p:cTn fill="$fill" '
    'display="0"><p:stCondLst><p:cond delay="indefinite"/></p:stCondLst></p:cTn>'
    '<p:tgtEl><p:spTgt spid="2"/></p:tgtEl></p:cMediaNode></p:video></p:childTnLst>'
    '</p:cTn></p:par></p:tnLst></p:timing>';

Uint8List _file(String shapes, String after) => edited(
  bytes('text'),
  parts: {
    'ppt/slides/slide1.xml':
        '<p:sld $ns><p:cSld><p:spTree><p:nvGrpSpPr>'
        '<p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
        '<p:grpSpPr/>$shapes</p:spTree></p:cSld>$after</p:sld>',
    'ppt/slides/_rels/slide1.xml.rels':
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '${layoutRel()}'
        '<Relationship Id="rId30" Type="$rels/video" Target="../media/film.mp4"/>'
        '<Relationship Id="rId31" Type="$rels/media" Target="../media/film.mp4"/>'
        '<Relationship Id="rId32" Type="$rels/image" Target="../media/film.png"/>'
        '<Relationship Id="rId33" Type="$rels/video" TargetMode="External" '
        'Target="https://www.youtube.com/embed/aB-3_x?feature=oembed"/>'
        '</Relationships>',
    'ppt/media/film.mp4': 'a film',
    'ppt/media/film.png': 'its picture',
  },
);

Deck _deck({String shapes = '', String? after}) =>
    parsePptx(_file(_video() + shapes, after ?? _timing()));

/// Plays nothing, and writes down what it should.
class Seen implements SlideVideos {
  final List<String> log = [];
  late VoidCallback? show, end;
  late SeenVideo last;

  @override
  void prepare(Deck deck, SlideMedia media) => log.add('ready');

  @override
  SlideVideo start(
    Deck deck,
    SlideMedia media, {
    Duration from = Duration.zero,
    VoidCallback? onShow,
    VoidCallback? onEnd,
  }) {
    log.add('from ${from.inMilliseconds}');
    end = onEnd;
    last = SeenVideo(log);
    show = () {
      last.picture = const ColoredBox(key: Key('film'), color: _red);
      onShow!();
    };
    return last;
  }

  @override
  Future<void> dispose() async => log.add('gone');
}

const _red = Color(0xFFFF0000);

class SeenVideo implements SlideVideo {
  SeenVideo(this.log);
  final List<String> log;
  @override
  Widget? picture;
  @override
  double get aspectRatio => 2;
  @override
  void pause() => log.add('paused');
  @override
  void resume() => log.add('on');
  @override
  void stop() => log.add('stopped');
}

const _onFilm = Offset(2.25 * _inch, 0.25 * _inch);
const _onSquare = Offset(2.75 * _inch, 0.75 * _inch);

/// The colour of the slide at [at] (EMU), drawn on red.
Future<Color> _colour(
  WidgetTester tester,
  SlidePlayer player,
  Offset at,
) async {
  final size = player.deck.size;
  final whole = Rect.fromLTWH(0, 0, 800, 800 * size.height / size.width);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawRect(whole, Paint()..color = _red);
  player.paint(canvas, whole, 800);
  final data = await tester.runAsync(() async {
    final image = await recorder.endRecording().toImage(
      800,
      whole.height.round(),
    );
    return image.toByteData();
  });
  final px = 800 / size.width;
  final i = ((at.dy * px).round() * 800 + (at.dx * px).round()) * 4;
  return Color.fromARGB(
    data!.getUint8(i + 3),
    data.getUint8(i),
    data.getUint8(i + 1),
    data.getUint8(i + 2),
  );
}

void main() {
  test('what a video is and how it plays', () {
    final deck = _deck(
      after: _timing(more: ' fullScrn="1"', fill: 'remove'),
    );
    final media = deck.slides.first.media[2]!;
    expect((media.video, media.start, media.cut), (true, 1000, 500.5));
    expect((media.fills, media.rewinds, media.volume), (true, true, 0.5));
    expect(String.fromCharCodes(deck.videos[media.sound]!), 'a film');
    // Not taken out of a file that is there to take it from.
    final onDevice = parsePptx(_file(_video(), ''), path: '/lesson.pptx');
    expect((onDevice.videos.length, onDevice.path), (0, '/lesson.pptx'));
    expect(onDevice.slides.first.media[2]!.video, isTrue);
  });

  test('a video on YouTube is a link to its page', () {
    final deck = parsePptx(
      _file(
        _video(picture: 'rId32', inside: '<a:videoFile r:link="rId33"/>'),
        '',
      ),
    );
    expect(deck.slides.first.media, isEmpty);
    expect(
      deck.slides.first.elements.whereType<PictureElement>().single.link,
      isA<WebLink>().having(
        (l) => l.url,
        'url',
        'https://www.youtube.com/watch?v=aB-3_x',
      ),
    );
  });

  testWidgets('a tap plays it under the slide, another holds it', (
    tester,
  ) async {
    final seen = Seen();
    final player = SlidePlayer(
      _deck(shapes: _onIt),
      onlyMoving: true,
      sounds: Heard(),
      videos: seen,
    )..show(0);
    expect(player.performs(0), isTrue);
    expect(player.answers(_onFilm), isTrue);
    expect(player.tap(_onFilm), (used: true, link: null));
    expect(seen.log, ['ready', 'from 1000']);
    // Until it shows, its picture is there.
    expect(player.videos, isEmpty);
    expect(await _colour(tester, player, _onFilm), isNot(_red));
    seen.show!();
    expect(player.videos.single.video, seen.last);
    expect(await _colour(tester, player, _onFilm), _red);
    expect(await _colour(tester, player, _onSquare), const Color(0xFF0000FF));
    player.tap(_onFilm);
    player.tap(_onFilm);
    expect(seen.log.sublist(2), ['paused', 'on']);
    // When it is over its last moment stays; a tap plays it again.
    seen.end!();
    expect(player.videos, hasLength(1));
    player.tap(_onFilm);
    expect(seen.log.last, 'on');
    player.show(1);
    expect((seen.log.last, player.videos.length), ('stopped', 0));
    player.dispose();
    expect(seen.log.last, 'gone');
  });

  testWidgets('it stays open while something else moves', (tester) async {
    final seen = Seen();
    const fade =
        '<p:seq><p:cTn dur="indefinite" nodeType="mainSeq"><p:childTnLst><p:par>'
        '<p:cTn fill="hold"><p:stCondLst><p:cond delay="indefinite"/></p:stCondLst>'
        '<p:childTnLst><p:animEffect transition="out" filter="fade"><p:cBhvr>'
        '<p:cTn dur="1000"/><p:tgtEl><p:spTgt spid="3"/></p:tgtEl></p:cBhvr>'
        '</p:animEffect></p:childTnLst></p:cTn></p:par></p:childTnLst></p:cTn></p:seq>';
    final player = SlidePlayer(
      _deck(
        shapes: _onIt,
        after: _timing().replaceFirst('<p:video', '$fade<p:video'),
      ),
      sounds: Heard(),
      videos: seen,
    )..show(0);
    player.tap(_onFilm);
    seen.show!();
    expect(player.next(), isTrue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(await _colour(tester, player, _onFilm), _red);
    final half = await _colour(tester, player, _onSquare);
    expect(half.r, closeTo(0.5, 0.1));
    expect(half.b, closeTo(0.5, 0.1));
    player.dispose();
  });

  testWidgets('it rewinds, hides or fills the slide when it was told to', (
    tester,
  ) async {
    Future<(SlidePlayer, Seen)> play(String after) async {
      final seen = Seen();
      final player = SlidePlayer(
        _deck(after: after),
        sounds: Heard(),
        videos: seen,
      )..show(0);
      return (player, seen);
    }

    var (player, seen) = await play(_timing(fill: 'remove'));
    player.tap(_onFilm);
    seen.show!();
    seen.end!();
    expect((player.videos.length, seen.log.last), (0, 'stopped'));
    expect(await _colour(tester, player, _onFilm), isNot(_red));
    player.dispose();

    (player, seen) = await play(_timing(node: ' showWhenStopped="0"'));
    expect(await _colour(tester, player, _onFilm), const Color(0xFFFFFFFF));
    expect(player.tap(_onFilm).used, isFalse);
    player.dispose();

    (player, seen) = await play(_timing(more: ' fullScrn="1"'));
    player.tap(_onFilm);
    seen.show!();
    expect(await _colour(tester, player, const Offset(9, 9)), _red);
    expect(player.answers(const Offset(9, 9)), isTrue);
    player.tap(const Offset(9, 9));
    expect(seen.log.last, 'paused');
    seen.end!();
    expect(await _colour(tester, player, const Offset(9, 9)), isNot(_red));
    player.dispose();
  });

  testWidgets('the video lies right under its place, cropped and turned', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(400, 400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final seen = Seen();
    final deck = Deck(
      size: const Size(400, 400),
      images: const {},
      slides: const [
        SlideModel(
          elements: [
            PictureElement(
              id: 2,
              box: Rect.fromLTWH(100, 100, 200, 100),
              rotation: 90,
              image: '',
              crop: Rect.fromLTRB(0.5, 0, 1, 1),
            ),
          ],
          media: {2: SlideMedia('film.mp4', video: true)},
        ),
      ],
    );
    final player = SlidePlayer(deck, sounds: Heard(), videos: seen);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SlideShowView(player: player),
      ),
    );
    await tester.tapAt(const Offset(200, 150));
    seen.show!();
    await tester.pump();
    // Twice as wide, and turned about the middle of what is left of it.
    expect(
      tester.getRect(find.byKey(const Key('film'))),
      rectMoreOrLessEquals(const Rect.fromLTRB(150, -150, 250, 250)),
    );
    await tester.pumpWidget(const SizedBox());
    player.dispose();
  });

  group("the device's player", () {
    late Directory folder;
    late FakePlatform platform;
    setUp(() {
      folder = Directory.systemTemp.createTempSync('pptxed_test');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => folder.path,
          );
      platform = VideoPlayerPlatform.instance = FakePlatform();
    });
    tearDown(() => folder.deleteSync(recursive: true));

    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 400));

    testWidgets('takes it out of the file, trims it, and cleans up', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final lesson = File('${folder.path}/lesson.pptx')
          ..writeAsBytesSync(_file(_video(), _timing()));
        final old = Directory('${folder.path}/pptxed_media_old')..createSync();
        Process.runSync('touch', ['-d', '3 days ago', old.path]);
        final deck = (await SlideDeck.open(lesson.path)).deck;
        final videos = DeviceVideos();
        var shown = 0, ended = 0;
        final video = videos.start(
          deck,
          deck.slides.first.media[2]!,
          from: const Duration(seconds: 1),
          onShow: () => shown++,
          onEnd: () => ended++,
        );
        await settle();
        expect(old.existsSync(), isFalse);
        expect(
          File.fromUri(Uri.parse(platform.uri!)).readAsStringSync(),
          'a film',
        );
        expect(
          platform.log,
          containsAllInOrder(['volume 0.5', 'loops false', 'at 1000', 'play']),
        );
        expect((shown, ended, video.picture), (0, 0, null));
        platform.position = const Duration(milliseconds: 1100);
        await settle();
        expect((shown, ended), (1, 0));
        expect(video.picture, isNotNull);
        platform.position = const Duration(milliseconds: 4600); // of 5 s
        await settle();
        expect((shown, ended, platform.log.last), (1, 1, 'pause'));
        platform.log.clear();
        video.resume();
        await settle();
        expect(platform.log, containsAllInOrder(['at 1000', 'play']));
        await videos.dispose();
        expect(platform.log.last, 'gone');
        expect(folder.listSync().map((e) => e.uri.pathSegments.last), [
          'lesson.pptx',
        ]);
      });
    });

    testWidgets('over and over, also when it was trimmed', (tester) async {
      await tester.runAsync(() async {
        final videos = DeviceVideos();
        final deck = _deck();
        var ended = 0;
        videos.start(
          deck,
          const SlideMedia(
            'ppt/media/film.mp4',
            video: true,
            loops: true,
            start: 200,
          ),
          onEnd: () => ended++,
        );
        await settle();
        platform.position = const Duration(seconds: 1);
        await settle();
        platform.log.clear();
        platform.events.add(VideoEvent(eventType: VideoEventType.completed));
        await settle();
        expect(platform.log.last, 'play');
        expect(platform.log.lastWhere((l) => l.startsWith('at')), 'at 200');
        expect(ended, 0);
        await videos.dispose();
      });
    });

    testWidgets('one it cannot play is over at once', (tester) async {
      await tester.runAsync(() async {
        platform.broken = true;
        final videos = DeviceVideos();
        var ended = 0;
        final video = videos.start(
          _deck(),
          const SlideMedia('ppt/media/film.mp4', video: true),
          onEnd: () => ended++,
        );
        await settle();
        expect((ended, video.picture), (1, null));
        await videos.dispose();
      });
    });
  });
}

/// A video of 5 seconds that is where [position] says.
class FakePlatform extends VideoPlayerPlatform {
  final List<String> log = [];
  final StreamController<VideoEvent> events = StreamController();
  Duration position = Duration.zero;
  bool broken = false;
  String? uri;

  @override
  Future<void> init() async {}
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    uri = options.dataSource.uri;
    broken
        ? events.addError(PlatformException(code: 'x', message: 'no'))
        : events.add(
            VideoEvent(
              eventType: VideoEventType.initialized,
              duration: const Duration(seconds: 5),
              size: const Size(2, 1),
            ),
          );
    return 1;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => events.stream;
  @override
  Future<void> setVolume(int playerId, double volume) async {
    if (volume != 1) log.add('volume $volume');
  }

  @override
  Future<void> setLooping(int playerId, bool looping) async {
    if (log.lastOrNull != 'loops $looping') log.add('loops $looping');
  }

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> play(int playerId) async => log.add('play');
  @override
  Future<void> pause(int playerId) async => log.add('pause');
  @override
  Future<void> seekTo(int playerId, Duration to) async {
    log.add('at ${to.inMilliseconds}');
    position = to;
  }

  @override
  Future<Duration> getPosition(int playerId) async => position;
  @override
  Future<void> dispose(int playerId) async => log.add('gone');
}
