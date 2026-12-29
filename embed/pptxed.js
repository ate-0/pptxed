/**
 * Shows a PowerPoint (.pptx) inside [element], as big as the element. Needs no internet.
 *
 *     import { show } from 'pptxed';
 *     const player = await show(document.querySelector('#slides'), file);
 *
 * [pptx] is a File, a Blob, an ArrayBuffer or bytes. What comes back has next(), back(), goTo(index)
 * and onEnd, a function of yours for when the show is over. To stop: element.replaceChildren().
 */
export async function show(element, pptx) {
  const frame = document.createElement('iframe');
  frame.allow = 'autoplay; fullscreen';
  frame.style.cssText = 'display: block; width: 100%; height: 100%; border: 0';
  frame.src = new URL('./pptxed.html', import.meta.url);
  const loaded = new Promise((done) => { frame.onload = done; });
  element.replaceChildren(frame);
  await loaded;
  const player = frame.contentWindow.pptxed;
  await player.open(pptx);
  frame.contentWindow.focus();
  return player;
}
