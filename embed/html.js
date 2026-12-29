import { readFileSync } from 'node:fs';

/** The show as one web page, for Node and Electron. [pptx] is the content of the file. */
export function html(pptx) {
  const player = readFileSync(new URL('./pptxed.html', import.meta.url), 'utf8');
  return `${player}<script>pptxed.open("${Buffer.from(pptx).toString('base64')}")</script>`;
}
