import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:xml/xml.dart';

import 'light_png.dart';
import 'drawingml.dart';
import 'ooxml.dart';
import 'pptx_package.dart';
import 'slide_model.dart';
import 'slide_timing.dart';
import 'tables.dart';
import 'text_styles.dart';
import 'theme.dart';
import 'timing_parser.dart';

/// Reads a whole PowerPoint into the slide model. Pure Dart: it runs in
/// a background isolate. Throws a [SlideFileException] for files that are not
/// PowerPoints; anything inside that cannot be read is left out or marked.
///
/// With the [path] of the file, its videos stay in it until they are played.
Deck parsePptx(Uint8List bytes, {String? path}) {
  final p = PptxPackage.read(bytes);
  final parts = slideParts(p);
  final reader = _DeckReader(p, {
    for (final (i, part) in parts.indexed) part: i,
  }, keepsVideos: path == null);
  return Deck(
    size: slideSizeEmu(p),
    slides: [for (final part in parts) reader.slide(part)],
    images: reader.images,
    sounds: reader.sounds,
    videos: reader.videos,
    path: path,
    loops:
        boolAttr(reader.show, 'loop', false) ||
        child(reader.show, 'kiosk') != null,
  );
}

/// What the `a:hlinkClick` [click] of [owner] does, if it can be done here:
/// PowerPoint's jumps (next, previous, first, last, last viewed, end of the
/// show), a jump to one of the slides shown ([slideIndex]: part to index), or
/// a web page or e-mail address; and the sound it plays ([keepSound] gives its
/// key). Macros, programs, other files and other presentations do nothing.
SlideLink? readSlideLink(
  PptxPackage p,
  String owner,
  XmlElement? click,
  Map<String, int> slideIndex, {
  String? Function(String? rel)? keepSound,
}) {
  if (click == null) return null;
  final sound = keepSound?.call(relAttr(child(click, 'snd'), 'embed'));
  final onlySound = sound == null ? null : SoundLink(sound);
  final action = attr(click, 'action') ?? '';
  // A video on the web: `a:videoFile`, with `r:link`.
  final rel = relAttr(click, 'id') ?? relAttr(click, 'link');
  if (action.startsWith('ppaction://hlinkshowjump')) {
    final jump = Uri.tryParse(action)?.queryParameters['jump'];
    final to = switch (jump) {
      'nextslide' => SlideJump.next,
      'previousslide' => SlideJump.previous,
      'firstslide' => SlideJump.first,
      'lastslide' => SlideJump.last,
      'lastslideviewed' => SlideJump.lastViewed,
      'endshow' => SlideJump.end,
      _ => null,
    };
    return to == null ? onlySound : JumpLink(to, sound: sound);
  }
  if (action == 'ppaction://hlinksldjump') {
    final index = slideIndex[p.target(owner, rel)];
    return index == null ? onlySound : SlideIndexLink(index, sound: sound);
  }
  if (action.isEmpty && rel != null && rel.isNotEmpty) {
    final r = p.rels(owner)[rel];
    if (r == null || !r.external) return onlySound;
    final scheme = Uri.tryParse(r.target)?.scheme.toLowerCase();
    if (scheme == 'http' || scheme == 'https' || scheme == 'mailto') {
      // YouTube's address for a player in a page shows an error on its own.
      final player = RegExp(
        r'^https?://www\.youtube(?:-nocookie)?\.com/embed/([\w-]+)',
      ).firstMatch(r.target);
      return WebLink(
        player == null
            ? r.target
            : 'https://www.youtube.com/watch?v=${player[1]}',
        sound: sound,
      );
    }
  }
  return onlySound;
}

/// A shape's own `a:hlinkClick` (in its `p:cNvPr`), if any.
XmlElement? clickOf(XmlElement shape) {
  for (final nv in ['nvSpPr', 'nvPicPr', 'nvGrpSpPr', 'nvCxnSpPr']) {
    final click = at(shape, [nv, 'cNvPr', 'hlinkClick']);
    if (click != null) return click;
  }
  return null;
}

/// Where the video of a `p:pic` is, if it has one.
XmlElement? videoOf(XmlElement picture) {
  final props = at(picture, ['nvPicPr', 'nvPr']);
  return child(props, 'videoFile') ?? child(props, 'quickTimeFile');
}

/// The number of a shape on its slide, if it has one.
int? idOf(XmlElement shape) {
  for (final nv in shape.childElements) {
    final id = int.tryParse(attr(child(nv, 'cNvPr'), 'id') ?? '');
    if (id != null) return id == 0 ? null : id;
  }
  return null;
}

/// The name of a shape in PowerPoint's list of objects.
String nameOf(XmlElement shape) =>
    [for (final nv in shape.childElements) ?attr(child(nv, 'cNvPr'), 'name')]
        .firstOrNull ??
    '';

/// Where a shape tree comes from; placeholders are drawn only on slides.
enum _Level { slide, layout, master }

class _DeckReader {
  _DeckReader(this.p, this.slideIndex, {required this.keepsVideos});

  final PptxPackage p;
  final bool keepsVideos;

  /// The slides shown: part path to index.
  final Map<String, int> slideIndex;

  SlideLink? link(String owner, XmlElement? click) => readSlideLink(
    p,
    owner,
    click,
    slideIndex,
    keepSound: (rel) => keepSound(owner, rel),
  );
  final Map<String, Uint8List> images = {};
  final Map<String, Uint8List> sounds = {}, videos = {};
  late final size = slideSizeEmu(p);

  /// The presentation's table styles (`ppt/tableStyles.xml`).
  late final XmlElement? tableStyles = root(
    related(p.presentationPart, 'tableStyles'),
  );

  String? related(String? part, String type) {
    if (part == null) return null;
    for (final r in p.rels(part).values) {
      if (!r.external && r.type.endsWith('/$type')) return r.target;
    }
    return null;
  }

  /// How the show runs (`p:showPr`).
  late final XmlElement? show = child(
    root(related(p.presentationPart, 'presProps')),
    'showPr',
  );

  XmlElement? root(String? part) =>
      part == null ? null : p.xml(part)?.rootElement;

  /// Keeps the picture [rel] of [part]; its key in [images].
  String? keep(String part, String? rel) {
    final target = p.target(part, rel);
    if (target == null) return null;
    if (images.containsKey(target)) return target;
    final bytes = p.bytes(target);
    if (bytes == null) return null;
    images[target] = lightPng(bytes);
    return target;
  }

  /// Keeps the sound [rel] of [part]; its key in [sounds].
  String? keepSound(String part, String? rel) {
    final target = p.target(part, rel);
    if (target == null) return null;
    if (sounds.containsKey(target)) return target;
    final bytes = p.bytes(target);
    if (bytes == null) return null;
    sounds[target] = bytes;
    return target;
  }

  /// The key of the video [rel] of [part], if it is in the file.
  String? keepVideo(String part, String? rel) {
    final target = p.target(part, rel);
    if (target == null || !p.has(target)) return null;
    if (keepsVideos && !videos.containsKey(target)) {
      final bytes = p.bytes(target);
      if (bytes == null) return null;
      videos[target] = bytes;
    }
    return target;
  }

  /// The sounds and videos of the pictures below [tree], played as [plays]
  /// says.
  Map<int, SlideMedia> media(
    XmlElement? tree,
    String part,
    Map<int, MediaOf> plays,
  ) {
    final out = <int, SlideMedia>{};
    for (final e
        in tree == null
            ? const <XmlElement>[]
            : descendantsNamed(tree, 'pic')) {
      final props = at(e, ['nvPicPr', 'nvPr']);
      final video = videoOf(e);
      final link =
          video ?? child(props, 'audioFile') ?? child(props, 'wavAudioFile');
      final id = idOf(e);
      if (link == null || id == null) continue;
      final keep = video == null ? keepSound : keepVideo;
      // The file itself is in `p14:media`; older ones link to it.
      final inside = descendantsNamed(props!, 'media').firstOrNull;
      final file =
          keep(part, relAttr(inside, 'embed')) ??
          keep(part, relAttr(link, 'embed') ?? relAttr(link, 'link'));
      if (file == null) continue;
      double trimmed(String side) =>
          double.tryParse(attr(child(inside, 'trim'), side) ?? '') ?? 0;
      out[id] = (plays[id] ?? SlideMedia.new)(
        file,
        video: video != null,
        start: trimmed('st'),
        cut: trimmed('end'),
      );
    }
    return out;
  }

  SlideModel slide(String part) {
    final slide = root(part);
    if (slide == null) {
      return SlideModel(
        elements: [MissingElement(box: Offset.zero & size, label: 'Slide')],
      );
    }
    final layoutPart = related(part, 'slideLayout');
    final masterPart = related(layoutPart, 'slideMaster');
    final layout = root(layoutPart), master = root(masterPart);
    final theme = root(related(masterPart, 'theme'));
    var map = colourMap(child(master, 'clrMap'));
    for (final e in [layout, slide]) {
      final over = at(e, ['clrMapOvr', 'overrideClrMapping']);
      if (over != null) map = {...map, ...colourMap(over)};
    }
    final colours = ColorContext(scheme: themeColours(theme), map: map);
    final formats = at(theme, ['themeElements', 'fmtScheme']);
    DrawingContext ctx(String owner) => DrawingContext(
      colours: colours,
      formats: formats,
      keepImage: (rel) => keep(owner, rel),
      readLink: (click) => link(owner, click),
    );

    Fill? background;
    for (final (e, owner) in [
      (slide, part),
      (layout, layoutPart),
      (master, masterPart),
    ]) {
      final bg = at(e, ['cSld', 'bg']);
      if (bg == null || owner == null) continue;
      background =
          readFill(child(bg, 'bgPr'), ctx(owner)) ??
          refFill(child(bg, 'bgRef'), ctx(owner));
      break;
    }

    final tree = _TreeReader(
      this,
      background: background,
      layout: layout,
      master: master,
      fonts: ThemeFonts.of(theme),
      defaultText: child(root(p.presentationPart), 'defaultTextStyle'),
    );
    final showMaster = boolAttr(slide, 'showMasterSp', true);
    final times = TimingReader(
      colours: colours,
      keepSound: (rel) => keepSound(part, rel),
    );
    final timing = times.read(slide);
    final (:after, :onClick) = times.advance(slide);
    return SlideModel(
      background: background,
      timing: timing,
      transition: times.transition(slide),
      after: boolAttr(show, 'useTimings', true) ? after : null,
      onClick: onClick,
      media: media(at(slide, ['cSld', 'spTree']), part, times.media),
      elements: [
        if (showMaster &&
            boolAttr(layout, 'showMasterSp', true) &&
            masterPart != null)
          ...tree.read(
            at(master, ['cSld', 'spTree']),
            _Level.master,
            ctx(masterPart),
            masterPart,
          ),
        if (showMaster && layoutPart != null)
          ...tree.read(
            at(layout, ['cSld', 'spTree']),
            _Level.layout,
            ctx(layoutPart),
            layoutPart,
          ),
        ...tree.read(
          at(slide, ['cSld', 'spTree']),
          _Level.slide,
          ctx(part),
          part,
        ),
      ],
    );
  }
}

/// Reads shape trees, finding what a slide's placeholder takes from its
/// layout and master.
class _TreeReader {
  _TreeReader(
    this.deck, {
    required this.background,
    required this.layout,
    required this.master,
    required this.fonts,
    required this.defaultText,
  });

  final _DeckReader deck;

  /// The slide's.
  final Fill? background;
  final XmlElement? layout, master;
  final ThemeFonts fonts;

  /// The presentation's `p:defaultTextStyle`.
  final XmlElement? defaultText;

  /// The elements of a shape tree (or of a group) that [owner] holds.
  List<SlideElement> read(
    XmlElement? tree,
    _Level level,
    DrawingContext ctx,
    String owner,
  ) {
    final out = <SlideElement>[];
    for (final e in tree?.childElements ?? const <XmlElement>[]) {
      switch (e.name.local) {
        case 'sp' || 'cxnSp':
          out.addAll([?_shape(e, level, ctx)]);
        case 'grpSp':
          out.addAll([?_group(e, level, ctx, owner)]);
        case 'pic':
          out.addAll([?_picture(e, level, ctx)]);
        case 'graphicFrame':
          final frame = _frame(e, level, ctx, owner);
          if (frame == null) continue;
          _cover(out, frame.box);
          out.add(frame);
        case 'AlternateContent':
          // What a newer PowerPoint adds (equations, ink...) comes with a
          // fallback older readers draw: so does pptxed.
          out.addAll(read(child(e, 'Fallback'), level, ctx, owner));
      }
    }
    return out;
  }

  /// Tells the texts [under] a table or a chart in [box] what lies on them, so
  /// they can get out from under it. Not for pictures: those are often see
  /// through, like writing saved as a picture.
  void _cover(List<SlideElement> under, Rect box) {
    for (final (i, e) in under.indexed) {
      if (e is! ShapeElement || e.rotation != 0 || !e.box.overlaps(box)) {
        continue;
      }
      final text = e.text;
      if (text == null || !text.props.shrink) continue;
      under[i] = e.withText(
        TextBody(
          props: text.props.under(box.shift(-e.box.topLeft)),
          paragraphs: text.paragraphs,
        ),
      );
    }
  }

  SlideElement? _group(
    XmlElement e,
    _Level level,
    DrawingContext ctx,
    String owner,
  ) {
    final props = child(e, 'grpSpPr');
    final place = placementOf(child(props, 'xfrm'));
    final inner = ctx.copyWith(groupFill: readFill(props, ctx));
    final children = read(e, level, inner, owner);
    if (place == null || children.isEmpty) return null;
    return GroupElement(
      id: level == _Level.slide ? idOf(e) : null,
      name: nameOf(e),
      box: place.box,
      rotation: place.rotation,
      flipH: place.flipH,
      flipV: place.flipV,
      link: ctx.readLink(clickOf(e)),
      childBox: place.childBox ?? place.box,
      children: children,
    );
  }

  SlideElement? _shape(XmlElement e, _Level level, DrawingContext ctx) {
    final ph = placeholderOf(e);
    if (ph != null && level != _Level.slide) return null;
    // The shape, then (for a placeholder) its layout's and master's.
    final chain = [e, ...?(ph == null ? null : _inherited(ph))];
    final props = [for (final s in chain) _props(s)];
    final place = props.map((p) => placementOf(child(p, 'xfrm'))).nonNulls;
    if (place.isEmpty) return null;
    final where = place.first;
    final style = chain.map((s) => child(s, 'style')).nonNulls.firstOrNull;
    Fill? fill;
    for (final (i, p) in props.indexed) {
      fill =
          readFill(p, ctx) ??
          (boolAttr(chain[i], 'useBgFill', false)
              ? BackgroundFill(background, deck.size)
              : null);
      if (fill != null) break;
    }
    var outline = refOutline(child(style, 'lnRef'), ctx);
    for (final p in props.reversed) {
      outline = readOutline(child(p, 'ln'), ctx, outline);
    }
    final TextSources sources;
    if (ph == null) {
      sources = TextSources(
        lists: [?defaultText],
        fontRef: child(style, 'fontRef'),
      );
    } else {
      final kind = switch (_masterType(_typeOf(ph, chain))) {
        'title' => 'titleStyle',
        'body' => 'bodyStyle',
        _ => 'otherStyle',
      };
      sources = TextSources(
        bodies: [for (final s in chain.skip(1)) ?child(s, 'txBody')],
        lists: [
          ?at(master, ['txStyles', kind]),
          ?defaultText,
        ],
        fontRef: child(style, 'fontRef'),
      );
    }
    return ShapeElement(
      id: level == _Level.slide ? idOf(e) : null,
      name: nameOf(e),
      box: where.box,
      rotation: where.rotation,
      flipH: where.flipH,
      flipV: where.flipV,
      link: ctx.readLink(clickOf(e)),
      geometry:
          props.map(geometryOf).nonNulls.firstOrNull ??
          const PresetGeometry('rect'),
      fill: fill ?? refFill(child(style, 'fillRef'), ctx) ?? const NoFill(),
      outline: outline,
      text: readText(child(e, 'txBody'), sources, ctx, fonts),
    );
  }

  SlideElement? _picture(XmlElement e, _Level level, DrawingContext ctx) {
    final ph = placeholderOf(e);
    if (ph != null && level != _Level.slide) return null;
    final chain = [e, ...?(ph == null ? null : _inherited(ph))];
    final place = chain
        .map((s) => placementOf(child(_props(s), 'xfrm')))
        .nonNulls
        .firstOrNull;
    if (place == null) return null;
    final id = level == _Level.slide ? idOf(e) : null;
    final blipFill = child(e, 'blipFill');
    final key = ctx.keepImage(relAttr(child(blipFill, 'blip'), 'embed'));
    if (key == null) {
      return MissingElement(id: id, box: place.box, label: 'Picture');
    }
    final lower = key.toLowerCase();
    if (lower.endsWith('.emf') || lower.endsWith('.wmf')) {
      return MissingElement(id: id, box: place.box, label: 'Picture (EMF)');
    }
    final props = _props(e);
    return PictureElement(
      id: id,
      name: nameOf(e),
      box: place.box,
      rotation: place.rotation,
      flipH: place.flipH,
      flipV: place.flipV,
      link: ctx.readLink(clickOf(e)) ?? ctx.readLink(videoOf(e)),
      image: key,
      crop: cropOf(child(blipFill, 'srcRect')),
      geometry: geometryOf(props) ?? const PresetGeometry('rect'),
      outline: readOutline(
        child(props, 'ln'),
        ctx,
        refOutline(at(e, ['style', 'lnRef']), ctx),
      ),
    );
  }

  /// A graphic frame: a table, SmartArt, a chart or an embedded object.
  SlideElement? _frame(
    XmlElement e,
    _Level level,
    DrawingContext ctx,
    String owner,
  ) {
    final place = placementOf(child(e, 'xfrm'));
    if (place == null) return null;
    final id = level == _Level.slide ? idOf(e) : null;
    final data = at(e, ['graphic', 'graphicData']);
    final uri = attr(data, 'uri') ?? '';
    if (uri.endsWith('/table') && child(data, 'tbl') != null) {
      return readTable(
        child(data, 'tbl')!,
        place.box,
        ctx,
        styles: deck.tableStyles,
        textDefaults: [?defaultText],
        fonts: fonts,
        id: id,
        name: nameOf(e),
      );
    }
    if (uri.endsWith('/diagram')) {
      return _smartArt(data!, place.box, ctx, owner, id, nameOf(e)) ??
          MissingElement(id: id, box: place.box, label: 'SmartArt');
    }
    if (uri.endsWith('/chart')) {
      return MissingElement(id: id, box: place.box, label: 'Chart');
    }
    if (uri.endsWith('/ole')) {
      // Embedded objects keep a picture of themselves.
      final pic = descendantsNamed(data!, 'pic').firstOrNull;
      final key = ctx.keepImage(
        relAttr(at(pic, ['blipFill', 'blip']), 'embed'),
      );
      if (key != null) {
        return PictureElement(
          id: id,
          name: nameOf(e),
          box: place.box,
          image: key,
        );
      }
      return MissingElement(id: id, box: place.box, label: 'Embedded object');
    }
    return MissingElement(id: id, box: place.box, label: 'Object');
  }

  /// SmartArt as the shapes PowerPoint saved for it (`dsp:drawing`), in a
  /// group the size of its frame.
  SlideElement? _smartArt(
    XmlElement data,
    Rect box,
    DrawingContext ctx,
    String owner,
    int? id,
    String name,
  ) {
    final ids = child(data, 'relIds');
    final model = deck.p.target(owner, relAttr(ids, 'dm'));
    final ext = model == null
        ? null
        : descendantsNamed(deck.p.xml(model)!, 'dataModelExt').firstOrNull;
    // The drawing hangs off the slide: by the data model's pointer, else the
    // slide's only diagram drawing.
    final drawing =
        deck.p.target(owner, attr(ext, 'relId')) ??
        deck.related(owner, 'diagramDrawing');
    final tree = at(deck.root(drawing), ['spTree']);
    if (drawing == null || tree == null) return null;
    final children = read(
      tree,
      _Level.slide,
      ctx.copyWith(
        keepImage: (rel) => deck.keep(drawing, rel),
        readLink: (click) => deck.link(drawing, click),
      ),
      drawing,
    );
    if (children.isEmpty) return null;
    return GroupElement(
      id: id,
      name: name,
      box: box,
      childBox: Rect.fromLTWH(0, 0, box.width, box.height),
      children: children,
    );
  }

  /// A placeholder's type: its own, else the layout placeholder's it follows.
  static String _typeOf(XmlElement ph, List<XmlElement> chain) =>
      attr(ph, 'type') ??
      chain
          .skip(1)
          .map(placeholderOf)
          .map((p) => attr(p, 'type'))
          .nonNulls
          .firstOrNull ??
      'obj';

  static XmlElement? _props(XmlElement shape) => child(shape, 'spPr');

  /// The layout's and the master's shapes a slide placeholder takes after.
  List<XmlElement> _inherited(XmlElement ph) {
    final inLayout = findPlaceholder(
      layout,
      type: attr(ph, 'type') ?? 'obj',
      idx: attr(ph, 'idx'),
    );
    final type = attr(inLayout == null ? ph : placeholderOf(inLayout), 'type');
    final inMaster = findPlaceholder(master, type: _masterType(type ?? 'obj'));
    return [?inLayout, ?inMaster];
  }
}

/// The `p:ph` of a shape, if it is a placeholder.
XmlElement? placeholderOf(XmlElement shape) {
  for (final nv in ['nvSpPr', 'nvPicPr', 'nvGraphicFramePr', 'nvCxnSpPr']) {
    final ph = at(shape, [nv, 'nvPr', 'ph']);
    if (ph != null) return ph;
  }
  return null;
}

/// The master placeholder kind a layout or slide placeholder of [type]
/// takes its look from.
String _masterType(String type) => switch (type) {
  'ctrTitle' || 'title' => 'title',
  'dt' || 'ftr' || 'sldNum' => type,
  _ => 'body',
};

/// The placeholder in [root]'s shape tree with index [idx] (first), or of
/// [type] (titles match each other).
XmlElement? findPlaceholder(XmlElement? root, {String? type, String? idx}) {
  final tree = at(root, ['cSld', 'spTree']);
  if (tree == null) return null;
  final all = [
    for (final s in descendantsNamed(tree, 'sp'))
      if (placeholderOf(s) case final ph?) (s, ph),
  ];
  if (idx != null) {
    for (final (s, ph) in all) {
      if (attr(ph, 'idx') == idx) return s;
    }
  }
  if (type == null) return null;
  for (final (s, ph) in all) {
    if ((attr(ph, 'type') ?? 'obj') == type) return s;
  }
  const titles = {'title', 'ctrTitle'};
  if (titles.contains(type)) {
    for (final (s, ph) in all) {
      if (titles.contains(attr(ph, 'type'))) return s;
    }
  }
  return null;
}
