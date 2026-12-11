// node --test scripts/dev/gpt_cut_out.test.mjs
import assert from 'node:assert/strict';
import test from 'node:test';

import { cutOutPrompt, pickSize, stretchAndTrim } from './gpt_cut_out.mjs';

/** A transparent canvas with one block at alpha 253, as the image API returns it. */
function cutOut(w, h, [x0, x1, y0, y1], alpha = 253) {
  const px = Buffer.alloc(w * h * 4);
  for (let y = y0; y <= y1; y++) for (let x = x0; x <= x1; x++) {
    const i = (y * w + x) * 4; px[i] = 20; px[i + 1] = 22; px[i + 2] = 18; px[i + 3] = alpha;
  }
  return { w, h, px };
}

test('the near-opaque alpha becomes 255 and the margin is trimmed to the product plus 2 px', () => {
  const img = stretchAndTrim(cutOut(100, 60, [30, 69, 10, 19]));
  assert.deepEqual(img.box, [28, 8, 44, 14]);
  assert.equal(img.w, 44);
  assert.equal(img.h, 14);
  const centre = ((7) * img.w + 22) * 4;
  assert.equal(img.px[centre + 3], 255);
  assert.equal(img.px[3], 0);
});

test('a product that touches the edge keeps the edge', () => {
  const img = stretchAndTrim(cutOut(50, 50, [0, 49, 20, 29]));
  assert.deepEqual(img.box, [0, 18, 50, 14]);
});

test('a fully transparent result is an error, not an empty file', () => {
  assert.throws(() => stretchAndTrim(cutOut(10, 10, [0, 0, 0, 0], 0)), /fully transparent/);
});

test('the size follows the photo proportions', () => {
  assert.equal(pickSize(1000, 1000), '1024x1024');
  assert.equal(pickSize(1588, 1144), '1536x1024');
  assert.equal(pickSize(720, 1280), '1024x1536');
});

test('the prompt keeps the description and asks for no redraw and no halo', () => {
  const p = cutOutPrompt('black saddle with REVIVAL zone printed on it');
  assert.match(p, /Keep the black saddle with REVIVAL zone printed on it exactly as it is/);
  assert.match(p, /Do not redraw/);
  assert.match(p, /no white or grey halo/);
});
