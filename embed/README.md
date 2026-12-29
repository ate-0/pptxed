# pptxed for other languages

The same player as the Flutter package, packed into one web page: `pptxed.html`. The engine and the fonts are inside, so it
needs no internet and nothing next to it. The libraries here open it in a window, or give you the page for your own.

| | Install | Show a PowerPoint |
|---|---|---|
| Python | `pip install "git+https://github.com/heshamhassan12345678-eng/pptxed#subdirectory=embed"` | `pptxed.show("lesson.pptx")` |
| Rust | `pptxed = { git = "https://github.com/heshamhassan12345678-eng/pptxed" }` | `pptxed::show("lesson.pptx")?;` |
| C, C++ | The library for your system and `pptxed.h`, from [Releases](https://github.com/heshamhassan12345678-eng/pptxed/releases) | `pptxed_show("lesson.pptx");` |
| JavaScript | `npm install` with the address of `pptxed-….tgz` from Releases | `await show(element, file)` |

`show` opens a window and comes back when it is closed or the show is over. In JavaScript it fills an element of your page
instead, and gives back a player with `next()`, `back()`, `goTo(index)` and `onEnd`.

Short programs to start from: [examples](examples).

## Inside a window of your own

`html` gives the whole show as one page, for any web view: `pptxed.html(path)` in Python, `pptxed::html(&bytes)` in Rust
(`default-features = false` leaves the window out), `pptxed_html(path)` in C, and `import { html } from 'pptxed/html'` in
Node and Electron.

## Any other language

- **It can call C** (C#, Java, Go, Swift...): use the C library.
- **It has a web view, or opens a browser:** the page is `pptxed.html` with one line after it. That is all the libraries do:

```html
<script>pptxed.open("the .pptx file as base64")</script>
```

The page's `pptxed` object also has `next()`, `back()`, `goTo(index)` and `onEnd`.

## What it needs

- A web view from 2023 or newer. Windows 11, macOS 13.3 and Linux with WebKitGTK 2.40 have one; Windows 10 gets it with Edge.
- On Linux, to build for Rust: `libwebkit2gtk-4.1-dev`. For Python: `python3-gi gir1.2-webkit2-4.1`, or `pip install pywebview[qt]`.
- Browsers play sounds only after the first click or key press on the page.
- Letters the packed fonts do not have (Chinese, Japanese, emoji...) show as boxes. The Flutter package uses the device's fonts
  for them; a web page cannot.

Tried on Linux so far. The Windows and macOS libraries are built, but nobody has tried them yet.

## Changing it

`python3 build.py` makes `pptxed.html` again from `player` (needs Flutter), `python3 check.py` looks whether it works
(needs Chrome or Chromium).
