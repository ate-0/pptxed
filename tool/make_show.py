"""Makes the example's presentation: animations, slide changes, buttons, sounds.

    pip install -r tool/requirements.txt
    python3 tool/make_show.py             # writes example/assets/show.pptx

python-pptx has no animations, so those are written as XML. The sounds are made
here too, out of sine waves and noise.
"""

import io
import itertools
import math
import os
import random
import struct
import wave

from lxml import etree
from PIL import Image, ImageDraw
from pptx import Presentation
from pptx.dml.color import RGBColor
from pptx.enum.shapes import MSO_SHAPE
from pptx.enum.text import MSO_ANCHOR, PP_ALIGN
from pptx.opc.constants import RELATIONSHIP_TYPE as RT
from pptx.opc.package import Part
from pptx.opc.packuri import PackURI
from pptx.oxml.ns import qn
from pptx.util import Emu, Inches, Pt

OUT = os.path.join(os.path.dirname(__file__), '..', 'example', 'assets', 'show.pptx')
NS = ('xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
      'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"')
MEDIA = 'http://schemas.microsoft.com/office/2007/relationships/media'
BLUE, DARK = RGBColor(0x1E, 0x5B, 0xD8), RGBColor(0x14, 0x1E, 0x33)
PALE, ORANGE = RGBColor(0xE8, 0xEF, 0xFC), RGBColor(0xF2, 0x8C, 0x28)
WHITE = RGBColor(0xFF, 0xFF, 0xFF)


# Sounds

def wav(samples, rate):
    out = io.BytesIO()
    with wave.open(out, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(b''.join(
            struct.pack('<h', int(max(-1, min(1, s)) * 30000)) for s in samples))
    return out.getvalue()


def note(frequency, seconds, rate):
    """A bell: it rings out, so notes run into each other without a click."""
    n = int(seconds * rate)
    return [0.45 * math.exp(-4 * i / n) * min(1, i / 60) *
            (math.sin(2 * math.pi * frequency * i / rate) +
             0.3 * math.sin(4 * math.pi * frequency * i / rate)) for i in range(n)]


def chime():
    return wav(note(880, .15, 16000) + note(1319, .6, 16000), 16000)


def whoosh():
    rate, n, chance = 16000, 8000, random.Random(1)
    out, last = [], 0
    for i in range(n):
        t = i / n
        last += (chance.uniform(-1, 1) - last) * (0.04 + 0.35 * math.sin(math.pi * t))
        out.append(last * math.sin(math.pi * t) ** 2)
    return wav(out, rate)


def tune():
    c = [262, 330, 392, 523, 440, 392, 330, 392, 349, 440, 523, 440, 392, 330, 294, 262]
    return wav(list(itertools.chain(*(note(f, .35, 11025) for f in c))), 11025)


# Animations

class Timing:
    """The `p:timing` of one slide."""

    def __init__(self):
        self.ids = itertools.count(3)
        self.main, self.triggers, self.media, self.builds = [], [], [], []

    def ctn(self, attributes, inside='', delay=None):
        start = '' if delay is None else (
            f'<p:stCondLst><p:cond delay="{delay}"/></p:stCondLst>')
        return f'<p:cTn id="{next(self.ids)}" {attributes}>{start}{inside}</p:cTn>'

    def target(self, shape, paragraph=None):
        part = '' if paragraph is None else (
            f'<p:txEl><p:pRg st="{paragraph}" end="{paragraph}"/></p:txEl>')
        return f'<p:tgtEl><p:spTgt spid="{shape}">{part}</p:spTgt></p:tgtEl>'

    def appear(self, shape, paragraph=None):
        return ('<p:set><p:cBhvr>' + self.ctn('dur="1" fill="hold"', delay=0) +
                self.target(shape, paragraph) +
                '<p:attrNameLst><p:attrName>style.visibility</p:attrName></p:attrNameLst>'
                '</p:cBhvr><p:to><p:strVal val="visible"/></p:to></p:set>')

    def reveal(self, shape, how='fade', dur=500, paragraph=None):
        return (self.appear(shape, paragraph) +
                f'<p:animEffect transition="in" filter="{how}"><p:cBhvr>' +
                self.ctn(f'dur="{dur}"') + self.target(shape, paragraph) +
                '</p:cBhvr></p:animEffect>')

    def value(self, shape, name, keys, dur, more=''):
        tav = ''.join(f'<p:tav tm="{int(t * 100000)}"><p:val><p:strVal val="{v}"/></p:val></p:tav>'
                      for t, v in keys)
        return ('<p:anim calcmode="lin" valueType="num"><p:cBhvr additive="base">' +
                self.ctn(f'dur="{dur}" fill="hold" {more}') + self.target(shape) +
                f'<p:attrNameLst><p:attrName>{name}</p:attrName></p:attrNameLst></p:cBhvr>'
                f'<p:tavLst>{tav}</p:tavLst></p:anim>')

    def fly(self, shape):
        return (self.appear(shape) +
                self.value(shape, 'ppt_x', [(0, '0-#ppt_w/2'), (1, '#ppt_x')], 700, 'decel="100000"') +
                self.value(shape, 'ppt_y', [(0, '#ppt_y'), (1, '#ppt_y')], 700))

    def spin(self, shape):
        return ('<p:animRot by="21600000"><p:cBhvr>' + self.ctn('dur="1200" fill="hold"') +
                self.target(shape) + '<p:attrNameLst><p:attrName>r</p:attrName></p:attrNameLst>'
                '</p:cBhvr></p:animRot>')

    def grow(self, shape):
        return ('<p:animScale><p:cBhvr>' + self.ctn('dur="500" autoRev="1" fill="hold"') +
                self.target(shape) + '</p:cBhvr><p:by x="150000" y="150000"/></p:animScale>')

    def move(self, shape, path):
        return (f'<p:animMotion origin="layout" path="{path}" pathEditMode="relative" ptsTypes="">'
                '<p:cBhvr>' + self.ctn('dur="1500" fill="hold"') + self.target(shape) +
                '<p:attrNameLst><p:attrName>ppt_x</p:attrName><p:attrName>ppt_y</p:attrName>'
                '</p:attrNameLst></p:cBhvr></p:animMotion>')

    def recolour(self, shape, colour):
        return ('<p:animClr clrSpc="rgb"><p:cBhvr>' + self.ctn('dur="600" fill="hold"') +
                self.target(shape) + '<p:attrNameLst><p:attrName>fillcolor</p:attrName></p:attrNameLst>'
                f'</p:cBhvr><p:to><a:srgbClr val="{colour}"/></p:to></p:animClr>')

    def effect(self, inside, kind, preset, auto=False, sound=None, click=True):
        """One step: a click, or [auto] when the slide is shown."""
        after = '' if sound is None else (
            '<p:subTnLst><p:audio><p:cMediaNode vol="80000">' +
            self.ctn('display="0" masterRel="sameClick"',
                     '<p:stCondLst><p:cond evt="begin" delay="0"><p:tn val="0"/></p:cond></p:stCondLst>'
                     '<p:endCondLst><p:cond evt="onStopAudio" delay="0"><p:tgtEl><p:sldTgt/></p:tgtEl>'
                     '</p:cond></p:endCondLst>') +
            f'<p:tgtEl><p:sndTgt r:embed="{sound}"/></p:tgtEl></p:cMediaNode></p:audio></p:subTnLst>')
        begin = '<p:cond evt="onBegin" delay="0"><p:tn val="2"/></p:cond>' if auto else ''
        node = 'afterEffect' if auto else 'clickEffect'
        inner = self.ctn(f'presetID="{preset}" presetClass="{kind}" presetSubtype="0" fill="hold" '
                         f'nodeType="{node}"', f'<p:childTnLst>{inside}</p:childTnLst>{after}', 0)
        if after:  # the sound starts with the effect it belongs to
            own = inner.split('id="')[1].split('"')[0]
            inner = inner.replace('<p:tn val="0"/>', f'<p:tn val="{own}"/>')
        middle = self.ctn('fill="hold"', f'<p:childTnLst><p:par>{inner}</p:par></p:childTnLst>', 0)
        wait = 'indefinite' if click else '0'
        return ('<p:par>' + self.ctn(
            'fill="hold"', f'<p:stCondLst><p:cond delay="{wait}"/>{begin}</p:stCondLst>'
            f'<p:childTnLst><p:par>{middle}</p:par></p:childTnLst>') + '</p:par>')

    def step(self, inside, kind='entr', preset=10, **more):
        self.main.append(self.effect(inside, kind, preset, **more))

    def trigger(self, button, inside, kind='entr', preset=10):
        step = self.effect(inside, kind, preset, click=False)
        click = f'<p:cond evt="onClick" delay="0">{self.target(button)}</p:cond>'
        self.triggers.append(
            '<p:seq concurrent="1" nextAc="seek">' + self.ctn(
                'restart="whenNotActive" fill="hold" evtFilter="cancelBubble" nodeType="interactiveSeq"',
                f'<p:stCondLst>{click}</p:stCondLst><p:endSync evt="end" delay="0"><p:rtn val="all"/>'
                f'</p:endSync><p:childTnLst>{step}</p:childTnLst>') +
            f'<p:nextCondLst>{click}</p:nextCondLst></p:seq>')

    def music(self, shape):
        self.media.append(
            '<p:audio><p:cMediaNode vol="60000">' + self.ctn(
                'repeatCount="indefinite" fill="hold" display="0"',
                '<p:stCondLst><p:cond delay="indefinite"/></p:stCondLst><p:endCondLst>'
                '<p:cond evt="onStopAudio" delay="0"><p:tgtEl><p:sldTgt/></p:tgtEl></p:cond>'
                '</p:endCondLst>') + self.target(shape) + '</p:cMediaNode></p:audio>')

    def xml(self):
        slide = '<p:tgtEl><p:sldTgt/></p:tgtEl>'
        main = '' if not self.main else (
            '<p:seq concurrent="1" nextAc="seek"><p:cTn id="2" dur="indefinite" nodeType="mainSeq">'
            f'<p:childTnLst>{"".join(self.main)}</p:childTnLst></p:cTn>'
            f'<p:prevCondLst><p:cond evt="onPrev" delay="0">{slide}</p:cond></p:prevCondLst>'
            f'<p:nextCondLst><p:cond evt="onNext" delay="0">{slide}</p:cond></p:nextCondLst></p:seq>')
        builds = f'<p:bldLst>{"".join(self.builds)}</p:bldLst>' if self.builds else ''
        return (f'<p:timing {NS}><p:tnLst><p:par><p:cTn id="1" dur="indefinite" restart="never" '
                f'nodeType="tmRoot"><p:childTnLst>{main}{"".join(self.triggers)}{"".join(self.media)}'
                f'</p:childTnLst></p:cTn></p:par></p:tnLst>{builds}</p:timing>')


# Slides

def text(shape, words, size, colour, align=PP_ALIGN.CENTER, bold=False):
    frame = shape.text_frame
    frame.word_wrap = True
    for i, line in enumerate(words):
        p = frame.paragraphs[0] if i == 0 else frame.add_paragraph()
        p.alignment = align
        p.space_after = Pt(14)
        run = p.add_run()
        run.text = line
        run.font.size, run.font.bold, run.font.color.rgb = Pt(size), bold, colour


def shape(slide, kind, x, y, w, h, colour, words=None, size=22, on=WHITE):
    s = slide.shapes.add_shape(kind, Inches(x), Inches(y), Inches(w), Inches(h))
    s.fill.solid()
    s.fill.fore_color.rgb = colour
    s.line.fill.background()
    s.shadow.inherit = False
    if words:
        s.text_frame.vertical_anchor = MSO_ANCHOR.MIDDLE
        text(s, [words], size, on, bold=True)
        s.text_frame.paragraphs[0].space_after = Pt(0)
    return s


def heading(slide, words):
    shape(slide, MSO_SHAPE.RECTANGLE, 0, 0, 13.333, 1.1, DARK)
    box = slide.shapes.add_textbox(Inches(.6), Inches(.2), Inches(12), Inches(.8))
    text(box, [words], 32, WHITE, PP_ALIGN.LEFT, bold=True)


def click(target, action, rel='', sound=None):
    """Makes [target] a button."""
    inside = f'<a:snd r:embed="{sound}" name="chime.wav"/>' if sound else ''
    target._element.xpath('./p:nvSpPr/p:cNvPr')[0].append(etree.fromstring(
        f'<a:hlinkClick {NS} r:id="{rel}" action="{action}">{inside}</a:hlinkClick>'))


def finish(slide, change, timing=None):
    """The slide change and the animations, where the schema wants them."""
    after = slide._element.find(qn('p:clrMapOvr'))
    for xml in [change and f'<p:transition {NS} spd="med">{change}</p:transition>',
                timing and timing.xml()]:
        if xml:
            after.addnext(etree.fromstring(xml))
            after = after.getnext()


def speaker():
    image = Image.new('RGBA', (256, 256), (0, 0, 0, 0))
    d = ImageDraw.Draw(image)
    d.ellipse((4, 4, 252, 252), fill=(0x1E, 0x5B, 0xD8, 255))
    d.polygon([(64, 104), (96, 104), (136, 68), (136, 188), (96, 152), (64, 152)], fill='white')
    for r in (28, 52):
        d.arc((140 - r, 128 - r, 140 + r, 128 + r), -45, 45, fill='white', width=12)
    out = io.BytesIO()
    image.save(out, 'PNG')
    out.seek(0)
    return out


def main():
    deck = Presentation()
    deck.slide_width, deck.slide_height = Emu(12192000), Emu(6858000)
    blank = next(l for l in deck.slide_layouts if l.name == 'Blank')
    parts = {}

    def sound(slide, name, data, kind=RT.AUDIO):
        if name not in parts:
            parts[name] = Part(PackURI(f'/ppt/media/{name}.wav'), 'audio/x-wav',
                               deck.part.package, data())
        return slide.part.relate_to(parts[name], kind)

    s = deck.slides.add_slide(blank)
    s.background.fill.solid()
    s.background.fill.fore_color.rgb = DARK
    title = s.shapes.add_textbox(Inches(1.6), Inches(1.9), Inches(10), Inches(1.4))
    text(title, ['pptxed'], 80, WHITE, bold=True)
    under = s.shapes.add_textbox(Inches(1.6), Inches(3.5), Inches(10), Inches(.8))
    text(under, ['PowerPoint slides in a Flutter app'], 28, PALE)
    start = shape(s, MSO_SHAPE.ROUNDED_RECTANGLE, 5.4, 5, 2.5, .9, BLUE, 'Start')
    click(start, 'ppaction://hlinkshowjump?jump=nextslide', sound=sound(s, 'chime', chime))
    t = Timing()
    t.step(t.reveal(title.shape_id, dur=900), auto=True)
    t.step(t.reveal(under.shape_id, 'wipe(left)', 700), preset=22)
    finish(s, None, t)

    s = deck.slides.add_slide(blank)
    heading(s, 'Text, line by line')
    lines = ['Each tap brings in the next line', 'The arrow keys and clickers work too',
             'Going back takes one away again', 'After the last one comes the next slide']
    box = s.shapes.add_textbox(Inches(1.2), Inches(1.9), Inches(11), Inches(4))
    text(box, lines, 30, DARK, PP_ALIGN.LEFT)
    t = Timing()
    for i, how in enumerate(['fade', 'wipe(left)', 'blinds(horizontal)', 'dissolve']):
        t.step(t.reveal(box.shape_id, how, 600, i))
    t.builds.append(f'<p:bldP spid="{box.shape_id}" grpId="0" build="p"/>')
    finish(s, '<p:push dir="l"/>', t)

    s = deck.slides.add_slide(blank)
    heading(s, 'Shapes that move')
    ball = shape(s, MSO_SHAPE.OVAL, 1.1, 2.4, 2, 2, BLUE, 'Fly in')
    turn = shape(s, MSO_SHAPE.ROUNDED_RECTANGLE, 4.2, 2.4, 2, 2, ORANGE, 'Spin')
    star = shape(s, MSO_SHAPE.STAR_5_POINT, 7.1, 2.2, 2.4, 2.4, BLUE)
    way = shape(s, MSO_SHAPE.ISOSCELES_TRIANGLE, 10.3, 2.4, 2, 2, ORANGE)
    t = Timing()
    t.step(t.fly(ball.shape_id), preset=2, sound=sound(s, 'whoosh', whoosh))
    t.step(t.spin(turn.shape_id), 'emph', 8)
    t.step(t.grow(star.shape_id) + t.recolour(star.shape_id, 'F28C28'), 'emph', 6)
    t.step(t.move(way.shape_id, 'M 0 0 C -0.12 0.4 0.12 0.4 0 0 E'), 'path', 0)
    finish(s, '<p:split orient="vert" dir="out"/>', t)

    s = deck.slides.add_slide(blank)
    heading(s, 'Buttons and sounds')
    ask = shape(s, MSO_SHAPE.ROUNDED_RECTANGLE, 1, 1.8, 5.2, 2.2, PALE, '7 × 8 = ?', 48, DARK)
    show = shape(s, MSO_SHAPE.ROUNDED_RECTANGLE, 1, 4.4, 5.2, .9, BLUE, 'Show the answer')
    answer = shape(s, MSO_SHAPE.ROUNDED_RECTANGLE, 7.1, 1.8, 5.2, 2.2, ORANGE, '56', 60)
    ding = shape(s, MSO_SHAPE.ROUNDED_RECTANGLE, 7.1, 4.4, 2.5, .9, BLUE, 'Ding')
    click(ding, 'ppaction://noaction', sound=sound(s, 'chime', chime))
    music = s.shapes.add_picture(speaker(), Inches(10.4), Inches(4.2), Inches(1.3))
    own = music._element.nvPicPr
    link, inside = sound(s, 'tune', tune), sound(s, 'tune', tune, MEDIA)
    own.find(qn('p:cNvPr')).append(etree.fromstring(
        f'<a:hlinkClick {NS} r:id="" action="ppaction://media"/>'))
    own.find(qn('p:nvPr')).append(etree.fromstring(f'<a:audioFile {NS} r:link="{link}"/>'))
    own.find(qn('p:nvPr')).append(etree.fromstring(
        f'<p:extLst {NS}><p:ext uri="{{DAA4B4D4-6D71-4841-9C94-3DE7FCFB9230}}"><p14:media '
        f'xmlns:p14="http://schemas.microsoft.com/office/powerpoint/2010/main" r:embed="{inside}"/>'
        '</p:ext></p:extLst>'))
    first = shape(s, MSO_SHAPE.ROUNDED_RECTANGLE, 1, 5.9, 2.5, .8, DARK, 'First slide', 18)
    click(first, 'ppaction://hlinkshowjump?jump=firstslide')
    end = shape(s, MSO_SHAPE.ROUNDED_RECTANGLE, 3.7, 5.9, 2.5, .8, DARK, 'End', 18)
    click(end, 'ppaction://hlinkshowjump?jump=endshow')
    t = Timing()
    t.trigger(show.shape_id, t.reveal(answer.shape_id, 'box(out)', 500), preset=4)
    t.music(music.shape_id)
    finish(s, '<p:cover dir="u"/>', t)
    deck.save(OUT)


if __name__ == '__main__':
    main()
