// node --test scripts/dev/gpt_cut_out.test.mjs
import assert from 'node:assert/strict';
import test from 'node:test';

import { bikeReferencePrompt, centredAt, cutOutPrompt, insideDistance, pickSize, productMask, restorePhoto, stretchAndTrim } from './gpt_cut_out.mjs';

test('bike rendering uses catalog identity, consistent framing and no customer details', () => {
  const bike = { brand: 'Trek', model: 'Marlin 5', kind: 'mountain bike', serial: 'PRIVATE', owner: 'PRIVATE' };
  const prompt = bikeReferencePrompt({ ...bike, color: 'Negro con letras celestes' });
  for (const part of ['TREK MARLIN 5', 'drive-side', 'front wheel at right', '3:2',
    'neutral white', 'Negro con letras celestes', 'No invented model year']) {
    assert.ok(prompt.includes(part));
  }
  assert.doesNotMatch(prompt, /PRIVATE/);
  assert.match(bikeReferencePrompt(bike), /Monochrome grayscale/);
  assert.throws(() => bikeReferencePrompt({ ...bike, model: ' ' }));
});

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

/** RGBA image filled with `bg`, plus boxes [x0, x1, y0, y1, rgb, alpha]. */
function image(w, h, bg, boxes = []) {
  const px = Buffer.alloc(w * h * 4);
  for (let k = 0; k < w * h; k++) { px[k * 4] = bg[0]; px[k * 4 + 1] = bg[1]; px[k * 4 + 2] = bg[2]; px[k * 4 + 3] = bg[3] ?? 255; }
  for (const [x0, x1, y0, y1, rgb, alpha = 255] of boxes) {
    for (let y = y0; y <= y1; y++) for (let x = x0; x <= x1; x++) {
      const i = (y * w + x) * 4; px[i] = rgb[0]; px[i + 1] = rgb[1]; px[i + 2] = rgb[2]; px[i + 3] = alpha;
    }
  }
  return { w, h, px };
}
const WHITE = [255, 255, 255], LETTER = [250, 250, 250];
const at = (img, x, y) => [...img.px.subarray((y * img.w + x) * 4, (y * img.w + x) * 4 + 4)];

/** The product's grain: a dark surface whose every pixel differs from its neighbours. */
const shade = (x, y) => 30 + ((x * 37 + y * 101) % 61);
function paint(img, x0, x1, y0, y1, colour) {
  for (let y = y0; y <= y1; y++) for (let x = x0; x <= x1; x++) {
    const [r, g, b, a = 255] = colour(x, y), i = (y * img.w + x) * 4;
    img.px[i] = r; img.px[i + 1] = g; img.px[i + 2] = b; img.px[i + 3] = a;
  }
  return img;
}
/** A studio photo: a dark grained product on white with a white letter printed on it. */
const photo = () => paint(paint(image(200, 200, WHITE), 40, 159, 40, 159, (x, y) => Array(3).fill(shade(x, y))), 90, 99, 90, 99, () => LETTER);
/** The API's cut of it at (38, 38), trimmed with 2 px: the same product a little darker, its letter redrawn in the wrong place. */
const redrawn = () => paint(paint(image(124, 124, [0, 0, 0, 0]), 2, 121, 2, 121, (x, y) => Array(3).fill(shade(x + 38, y + 38) - 6)), 32, 41, 32, 41, () => LETTER);

test('the inside distance counts steps to the outside or to the image edge', () => {
  const mask = new Uint8Array(49);
  for (let y = 1; y <= 5; y++) for (let x = 1; x <= 5; x++) mask[y * 7 + x] = 1;
  const d = insideDistance(mask, 7, 7);
  assert.equal(d[3 * 7 + 3], 3);
  assert.equal(d[1 * 7 + 1], 1);
  assert.equal(d[0], 0);
  assert.equal(insideDistance(new Uint8Array(9).fill(1), 3, 3)[4], 2);
});

test('the product mask keeps a white letter inside the product and drops the background', () => {
  const m = productMask(photo());
  assert.equal(m[0], 0);
  assert.equal(m[50 * 200 + 50], 1);
  assert.equal(m[95 * 200 + 95], 1);
});

test('a cut without a printed box is centred on the photo product', () => {
  assert.deepEqual(centredAt(redrawn(), photo()), [38, 38]);
});

test('the photo comes back inside the cut: the real letter, not the redrawn one, and the edge stays', () => {
  const cut = redrawn();
  const r = restorePhoto(cut, photo(), [38, 38]);
  assert.deepEqual(r.shift, [0, 0]);
  assert.equal(r.scale, 1);
  assert.deepEqual(at(cut, 57, 57), [...LETTER, 255]);
  const inside = shade(74, 74), edge = shade(40, 98) - 6;
  assert.deepEqual(at(cut, 36, 36), [inside, inside, inside, 255]);
  assert.deepEqual(at(cut, 2, 60), [edge, edge, edge, 255]);
  assert.equal(at(cut, 0, 0)[3], 0);
});

test('a frame two pixels off is found by the search', () => {
  const cut = redrawn();
  const r = restorePhoto(cut, photo(), [36, 39]);
  assert.deepEqual(r.shift, [2, -1]);
  assert.deepEqual(at(cut, 57, 57), [...LETTER, 255]);
});

test('a redrawn product far from the photo keeps the API pixels', () => {
  const cut = image(124, 124, [0, 0, 0, 0], [[2, 121, 2, 121, [230, 230, 60]]]);
  const r = restorePhoto(cut, photo(), [38, 38]);
  assert.equal(r.restored, 0);
  assert.match(r.reason, /too far from the photo/);
  assert.deepEqual(at(cut, 60, 60), [230, 230, 60, 255]);
});
