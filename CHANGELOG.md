## 0.3.0

- Videos play, with the device's own player: with a click, by themselves or in an animation; trimmed, cropped, over and
  over, or on the whole slide. `SlideVideoLayer` is for apps that draw the show themselves.
- `parsePptx` takes the `path` of the file, so that its videos stay in it until they are needed.

## 0.2.0

- Shapes filled with the slide's background show it. They were white, and so was the white text on them.
- Slides go on by themselves after the time set in PowerPoint, and a show can start again at the end.
- PowerPoint's slide changes in 3-D (31 of them), and Morph.
- For Python, Rust, C and JavaScript apps too, offline: `embed`.
- `SlideShowViewState` has `next`, `back` and `goTo`, for buttons of your own. Sounds play in browsers.

## 0.1.0

First version: slides, animations, slide changes, buttons and sounds.
