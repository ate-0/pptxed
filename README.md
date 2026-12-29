# pptxed

Shows PowerPoint files (.pptx) in a Flutter app: slides, animations, slide changes, buttons, sounds and videos. It reads and draws
the file itself, so it needs no internet and no other app.

![The example: text line by line, shapes that move, a button that shows an answer](doc/show.gif)

pptxed is the PowerPoint reader of [Boarded](https://github.com/ate-0/boarded-app), a school whiteboard.

## Use it

```yaml
dependencies:
  pptxed:
    git:
      url: https://github.com/ate-0/pptxed
      ref: v0.2.0
```

```dart
final player = await SlidePlayer.open('/path/to/lesson.pptx');

SlideShowView(player: player, onEnd: () => Navigator.pop(context))

player.dispose(); // when done
```

A tap, `→`, the space bar or a clicker plays the next animation, then turns the slide. `←` goes back.

To show a slide as a picture instead: `(await SlideDeck.open(path)).renderPage(0, 1920)`.
To draw the show yourself: `SlidePlayer.paint`, `next`, `back` and `tap`, with a `SlideVideoLayer` under it for the videos.

The example: `cd example && flutter create . && flutter run`.

On Linux, sounds need GStreamer: `libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev` to build.

## In Python, Rust, C and JavaScript

The same player, packed into one web page that needs no internet: `pptxed.show("lesson.pptx")`. See [embed](embed).

## What works

| | |
|---|---|
| Slides | Text, lists, pictures, tables, SmartArt, all of PowerPoint's preset shapes, themes, layouts and masters |
| Animations | Entrance, emphasis, exit and motion paths, on a click or by themselves, for shapes and for single paragraphs |
| Slide changes | Fade, push, wipe, split, cover, uncover, blinds, checkerboard, circle, wheel, dissolve and more; those in 3-D, like cube, doors, page curl, curtains, vortex and origami; Morph |
| Buttons | Next, back, first, last, a certain slide, end the show, web links, sounds, and animations a click on a shape starts |
| Timing | Slides that go on by themselves after a set time, and shows that start again at the end |
| Sounds | Of animations, slide changes and buttons; music and recorded voices |
| Videos | With a click, by themselves or in an animation; trimmed, cropped, turned, over and over, or on the whole slide. What lies on a video stays on it. Those on YouTube open in the browser |

## What does not

- Videos the device itself cannot play: their picture is shown. `.mp4` plays everywhere but on Linux; old `.wmv` files only on Windows.
- A video that an animation moves is a picture until it lies in its own place again.
- Charts: a gray box, unless the file holds a picture of the chart.
- WordArt effects, shadows and 3-D.
- Slide changes in 3-D are close to PowerPoint's, not the same to the last detail. Prestige is played as a fade.
- Morph moves whole shapes: words and letters do not travel on their own, and one shape fades into another instead of bending.
- Text animated letter by letter comes in at once, and charts and SmartArt animated piece by piece come in whole.
- Old `.ppt` files and files with a password.

## Fonts

Fonts the device does not have are drawn with bundled ones of the same width (Carlito for Calibri, Liberation Sans for
Arial...), so lines end where they do in PowerPoint. They are under the SIL Open Font License (`lib/fonts`).

## License

[MIT](LICENSE). The preset shapes are the ECMA-376 definitions as shipped by [Apache POI](https://poi.apache.org/)
(Apache License 2.0).
