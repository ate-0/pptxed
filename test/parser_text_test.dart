import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:archive/archive.dart';
import 'package:pptxed/src/ooxml.dart';
import 'package:pptxed/src/pptx_package.dart';
import 'package:pptxed/src/pptx_parser.dart';
import 'package:pptxed/src/slide_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

Uint8List bytes(String name) => File('test/data/$name.pptx').readAsBytesSync();

Deck parse(String name) => parsePptx(bytes(name));

/// The shapes of a slide that hold text.
List<ShapeElement> texts(SlideModel s) => [
  for (final e in s.elements)
    if (e is ShapeElement && e.text != null) e,
];

String plain(TextParagraph p) => p.runs.map((r) => r.text).join();

/// [deck] with slide [n] (1-based) replaced by [xml].
Uint8List withSlide(Uint8List deck, int n, String xml) {
  final zip = ZipDecoder().decodeBytes(deck);
  final out = Archive();
  for (final f in zip) {
    out.add(
      f.name == 'ppt/slides/slide$n.xml' ? ArchiveFile.string(f.name, xml) : f,
    );
  }
  return Uint8List.fromList(ZipEncoder().encode(out));
}

void main() {
  test('the title takes its size, centring and font from the master', () {
    final title = texts(parse('text').slides[0]).first;
    final p = title.text!.paragraphs.single;
    expect(plain(p), 'Fractions');
    expect(p.align, TextAlign.center);
    final run = p.runs.single;
    expect(run.sizePt, 44);
    expect(run.font, 'Calibri');
    expect(run.color.toARGB32(), 0xFF000000);
    expect(title.text!.props.anchor, TextAnchor.middle);
  });

  test('bullets, levels and run styles in a body placeholder', () {
    final body = texts(parse('text').slides[1])[1].text!;
    final ps = body.paragraphs;
    expect(ps.map((p) => p.level), [0, 1, 2, 0, 0, 0]);
    expect((ps[0].bullet as CharBullet).char, '•');
    expect(ps[0].marginLeftEmu, 342900);
    expect(ps[0].indentEmu, -342900);
    expect((ps[1].bullet as CharBullet).char, '–');
    expect(ps[1].marginLeftEmu, 742950);
    expect(ps[0].runs.single.sizePt, 32);
    expect(ps[1].runs.single.sizePt, 28);
    final styled = ps[4].runs;
    expect(styled.map((r) => r.text), [
      'bold ',
      'italic ',
      'underline ',
      'strike ',
      'red',
    ]);
    expect(styled[0].bold, isTrue);
    expect(styled[1].italic, isTrue);
    expect(styled[2].underline, isTrue);
    expect(styled[3].strike, isTrue);
    expect(styled[4].color.toARGB32(), 0xFFC00000);
    expect(styled[0].italic || styled[0].underline || styled[0].strike, false);
    expect(ps[5].align, TextAlign.center);
    expect(ps[0].spaceBefore, isA<SpacingPercent>());
  });

  test('bullets of symbol fonts become characters every device has', () {
    CharBullet bulletOf(String own, {String inherited = ''}) {
      final deck = parsePptx(
        withSlide(
          bytes('text'),
          3,
          '<p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
          'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">'
          '<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/>'
          '<p:nvPr/></p:nvGrpSpPr><p:grpSpPr/><p:sp><p:nvSpPr>'
          '<p:cNvPr id="2" name=""/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr>'
          '<a:xfrm><a:off x="0" y="0"/><a:ext cx="914400" cy="914400"/></a:xfrm>'
          '</p:spPr><p:txBody><a:bodyPr/><a:lstStyle><a:lvl1pPr>$inherited'
          '</a:lvl1pPr></a:lstStyle><a:p><a:pPr>$own</a:pPr>'
          '<a:r><a:t>x</a:t></a:r></a:p></p:txBody></p:sp></p:spTree></p:cSld>'
          '</p:sld>',
        ),
      );
      return texts(deck.slides[2]).single.text!.paragraphs.single.bullet
          as CharBullet;
    }

    String font(String name) => '<a:buFont typeface="$name" charset="2"/>';
    String char(String c) => '<a:buChar char="$c"/>';
    for (final (name, from, to) in [
      ('Wingdings', '§', '▪'),
      ('Wingdings', 'Ø', '➢'),
      ('Wingdings', 'ü', '✓'),
      ('Wingdings', 'v', '❖'),
      ('Wingdings', 'q', '❑'),
      ('Wingdings', 'Ÿ', '•'), // Windows-1252's 0x9F
      ('Wingdings', '&#xF0D8;', '➢'), // the private characters
      ('Wingdings', '%', '•'), // not listed
      ('Symbol', '·', '•'),
      ('Wingdings 2', '—', '●'),
      ('Wingdings 3', '}', '►'),
      ('Webdings', '4', '►'),
    ]) {
      final b = bulletOf('${font(name)}${char(from)}');
      expect((b.char, b.font), (to, 'Arial'), reason: '$name $from');
    }
    // Ordinary fonts keep their characters.
    final o = bulletOf('${font('Courier New')}${char('o')}');
    expect((o.char, o.font), ('o', 'Courier New'));
    // A dash in the text's own font, where the list has Wingdings.
    final list = '${font('Wingdings')}${char('§')}';
    expect(bulletOf('', inherited: list).char, '▪');
    final dash = bulletOf('<a:buFontTx/>${char('-')}', inherited: list);
    expect((dash.char, dash.font), ('-', null));
  });

  test('numbering, shrink to fit, anchored at the bottom', () {
    final boxes = texts(parse('text').slides[2]);
    final numbered = boxes[0].text!.paragraphs;
    expect(numbered.map(plain), ['Third', 'Fourth', 'Fifth']);
    final n = numbered.first.bullet as NumberBullet;
    expect(n.scheme, 'arabicPeriod');
    expect(n.startAt, 3);
    final shrunk = boxes[1].text!.props;
    expect(shrunk.fontScale, 0.625);
    expect(shrunk.lineSpaceReduction, closeTo(0.2, 1e-9));
    expect(shrunk.wrap, isTrue);
    expect(boxes[2].text!.props.anchor, TextAnchor.bottom);
    // A text box takes the presentation's default text style: 18 pt.
    expect(numbered.first.runs.single.sizePt, 18);
  });

  test('Arabic: right to left, with the theme font for Arabic', () {
    final p = parse('arabic');
    final title = texts(p.slides[0]).first.text!.paragraphs.single;
    expect(title.rtl, isTrue);
    expect(plain(title), 'الكسور');
    final theme = PptxPackage.read(bytes('arabic'))
        .xml('ppt/theme/theme1.xml')!
        .rootElement;
    final arabic = descendantsNamed(
      at(theme, ['themeElements', 'fontScheme', 'minorFont'])!,
      'font',
    ).firstWhere((f) => attr(f, 'script') == 'Arab');
    final body = texts(p.slides[0])[1].text!.paragraphs.first;
    expect(body.runs.single.complexFont, attr(arabic, 'typeface'));
  });

  test('as PowerPoint saves it: a placeholder with no box of its own, '
      'found by its index, and a slide-number field', () {
    const xml =
        '<p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
        'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/>'
        '<p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>'
        '<p:sp><p:nvSpPr><p:cNvPr id="3" name="Content"/><p:cNvSpPr/>'
        '<p:nvPr><p:ph idx="1"/></p:nvPr></p:nvSpPr><p:spPr/>'
        '<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:t>Slide </a:t></a:r>'
        '<a:fld id="{B6F15528-21DE-4FAA-801E-634DDDAF4B2B}" type="slidenum">'
        '<a:rPr lang="en-US"/><a:t>3</a:t></a:fld><a:br/><a:r><a:t>next line</a:t>'
        '</a:r></a:p></p:txBody></p:sp></p:spTree></p:cSld>'
        '<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>';
    final deck = withSlide(bytes('text'), 2, xml);
    final parsed = parsePptx(deck);
    final shape = texts(parsed.slides[1]).single;
    // The box of the layout's placeholder idx 1.
    final pkg = PptxPackage.read(deck);
    final layoutPart = pkg
        .rels('ppt/slides/slide2.xml')
        .values
        .singleWhere((r) => r.type.endsWith('/slideLayout'))
        .target;
    final masterPart = pkg
        .rels(layoutPart)
        .values
        .singleWhere((r) => r.type.endsWith('/slideMaster'))
        .target;
    // The layout's idx 1 placeholder; when it has no box, the master's body.
    XmlNode shapeOf(XmlElement ph) => ph.parent!.parent!.parent!;
    final inLayout = shapeOf(
      descendantsNamed(
        pkg.xml(layoutPart)!,
        'ph',
      ).firstWhere((e) => attr(e, 'idx') == '1'),
    );
    final inMaster = shapeOf(
      descendantsNamed(
        pkg.xml(masterPart)!,
        'ph',
      ).firstWhere((e) => attr(e, 'type') == 'body'),
    );
    final off =
        descendantsNamed(inLayout, 'off').firstOrNull ??
        descendantsNamed(inMaster, 'off').first;
    expect(shape.box.left, double.parse(attr(off, 'x')!));
    expect(shape.box.top, double.parse(attr(off, 'y')!));
    expect(plain(shape.text!.paragraphs.single), 'Slide 3\nnext line');
    // Its text looks like the master's body text.
    expect(shape.text!.paragraphs.single.runs.first.sizePt, 32);
  });

  test('text shrinks to fit when the shape or its master says so', () {
    TextBody body(String bodyPr) => texts(
      parsePptx(
        withSlide(bytes('text'), 1, '''
<p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:cSld><p:spTree>
<p:sp><p:nvSpPr><p:cNvPr id="2" name="Title"/><p:cNvSpPr/><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr><p:spPr/>
<p:txBody>$bodyPr<a:p><a:r><a:t>Fractions</a:t></a:r></a:p></p:txBody></p:sp>
</p:spTree></p:cSld></p:sld>'''),
      ).slides[0],
    ).single.text!;

    expect(body('<a:bodyPr/>').props.shrink, isTrue, reason: 'the master');
    expect(body('<a:bodyPr><a:noAutofit/></a:bodyPr>').props.shrink, isFalse);
    final saved = body(
      '<a:bodyPr><a:normAutofit fontScale="77500" lnSpcReduction="20000"/></a:bodyPr>',
    ).props;
    expect((saved.shrink, saved.fontScale), (true, 0.775));
    expect(saved.smaller.fontScale, closeTo(0.7, 1e-9));
  });

  test('text knows the tables and charts that lie on it', () {
    String frame(int id, int top, int left) =>
        '<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="$id" name=""/>'
        '<p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr>'
        '<p:xfrm><a:off x="$left" y="$top"/><a:ext cx="2000" cy="1000"/></p:xfrm>'
        '<a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/chart"/>'
        '</a:graphic></p:graphicFrame>';
    final deck = parsePptx(
      withSlide(bytes('text'), 1, '''
<p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"><p:cSld><p:spTree>
${frame(2, 500, 0)}
<p:sp><p:nvSpPr><p:cNvPr id="3" name=""/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>
<p:spPr><a:xfrm><a:off x="100" y="200"/><a:ext cx="4000" cy="3000"/></a:xfrm></p:spPr>
<p:txBody><a:bodyPr><a:normAutofit/></a:bodyPr><a:p><a:r><a:t>Fractions</a:t></a:r></a:p></p:txBody></p:sp>
${frame(4, 1000, 300)}${frame(5, 9000, 300)}${frame(6, 2000, 0)}
</p:spTree></p:cSld></p:sld>'''),
    );
    // Measured from the text's own box; not what is behind or beside it.
    expect(texts(deck.slides[0]).single.text!.props.covers, const [
      Rect.fromLTWH(200, 800, 2000, 1000),
      Rect.fromLTWH(-100, 1800, 2000, 1000),
    ]);
  });
}
