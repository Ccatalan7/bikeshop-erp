#!/usr/bin/env node
// Cuts a catalog product out of its photo with the OpenAI image API, for a
// slide, post or story where the product sits on a DARK ground. The owner,
// 2026-12-11, after seeing two Vision cut-outs on dark grounds: «tu eres una
// mierda recortando imagenes… si son fondos más claros, está bien que lo hagas
// tú, pero si son fondos más oscuros, hazlo con gpt». Vision
// (`cut_out_product.swift`) keeps a pale rim from the white studio background
// that shows on a dark ground; on a light ground the photo goes whole with
// `mix-blend-mode: multiply` and needs no cut-out at all.
//
//   node scripts/dev/gpt_cut_out.mjs <photo> <out.png> "<the product and the print on it>" [--redrawn]
//   node scripts/dev/gpt_cut_out.mjs --restore <photo> <cut.png> <out.png> [x y]
//   node scripts/dev/gpt_cut_out.mjs --check      (a request the API refuses for free)
//
// The description names the product and every printed word or logo that must
// stay («the black mountain bike saddle… REVIVAL zone, DYNAMIC zone… the metal
// rails»): naming them is what kept them letter for letter on 2026-12-11.
//
// The API returns a redrawn product, not the photo's pixels: the same day an
// official Shimano lever came back with the embossed SHIMANO on its hose boot
// turned into «SHIMANG» and its matte body mottled. Its outline, though, is
// clean. So the API's work is kept only at the edge: every pixel a few px
// inside both the cut and the photo's own product takes the photo's colour
// back (`restorePhoto`), after a small shift and scale are searched. The
// photo is sent padded with white to the API's proportions so both frames
// match; `--restore` does the same for a cut made before, at its printed box
// (`x y`) or found by centring. `--redrawn` keeps the API's pixels. Always look
// at the result next to the photo at 100 % before using it.
//
// The key is read from the macOS keychain (service `vinabike-openai-api`,
// account `imagenes`) and never printed. One request at a time: five in
// parallel all hung on 2026-11-22. A 1000 px square photo took 28–31 s and
// about US$0.065 (1.756 image tokens out, 1.024 in). Sizes are the three the
// API answers reliably; a custom size hung for 9 minutes on 2026-11-29.
// The opaque pixels come back at alpha 252–253: they are stretched to 255,
// and the transparent margin is trimmed (2 px kept) so the PNG is the product.
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

import { readPng, writePng } from './png_patch.mjs';

const MODEL = 'gpt-image-2.6-sunburst';
const ENDPOINT = 'https://api.openai.com/v1/images/edits';

/** The API size closest to the photo's proportions. */
export function pickSize(w, h) {
  const r = w / h;
  if (r >= 1.25) return '1536x1024';
  if (r <= 0.8) return '1024x1536';
  return '1024x1024';
}

export function cutOutPrompt(description) {
  return [
    'Remove the background of this product photo and make it fully transparent.',
    `Keep the ${description} exactly as it is: same framing, same size and position, same shape, materials, colors and reflections, and every printed letter, number and logo.`,
    'Do not redraw, restyle, relight, recolor or sharpen anything.',
    'Only the studio background becomes transparent, also where it shows through gaps and openings in the product.',
    'Clean, natural anti-aliased edges with no white or grey halo, no light fringe and no leftover patches of background.',
  ].join(' ');
}

/** Alpha 252–253 becomes 255; returns the image cropped to its visible box plus `pad`. */
export function stretchAndTrim(img, pad = 2) {
  const { w, h, px } = img;
  let x0 = w, y0 = h, x1 = -1, y1 = -1;
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const i = (y * w + x) * 4 + 3;
      px[i] = Math.min(255, Math.round(px[i] * 255 / 253));
      if (px[i] > 8) { if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y; }
    }
  }
  if (x1 < 0) throw new Error('The result is fully transparent.');
  x0 = Math.max(0, x0 - pad); y0 = Math.max(0, y0 - pad);
  x1 = Math.min(w - 1, x1 + pad); y1 = Math.min(h - 1, y1 + pad);
  const cw = x1 - x0 + 1, ch = y1 - y0 + 1, out = Buffer.alloc(cw * ch * 4);
  for (let y = 0; y < ch; y++) px.copy(out, y * cw * 4, ((y0 + y) * w + x0) * 4, ((y0 + y) * w + x1 + 1) * 4);
  return { w: cw, h: ch, px: out, box: [x0, y0, cw, ch] };
}

const lum = (px, i) => 0.299 * px[i] + 0.587 * px[i + 1] + 0.114 * px[i + 2];

/** Chessboard distance from each pixel of `mask` to the nearest pixel outside it or to the image edge; 0 outside. */
export function insideDistance(mask, w, h, cap = 64) {
  const d = new Uint8Array(w * h);
  for (let k = 0; k < d.length; k++) d[k] = mask[k] ? cap : 0;
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const k = y * w + x;
      if (!d[k]) continue;
      let v = x === 0 || y === 0 || x === w - 1 || y === h - 1 ? 1 : d[k];
      if (x > 0) v = Math.min(v, d[k - 1] + 1);
      if (y > 0) {
        v = Math.min(v, d[k - w] + 1);
        if (x > 0) v = Math.min(v, d[k - w - 1] + 1);
        if (x < w - 1) v = Math.min(v, d[k - w + 1] + 1);
      }
      d[k] = v;
    }
  }
  for (let y = h - 1; y >= 0; y--) {
    for (let x = w - 1; x >= 0; x--) {
      const k = y * w + x;
      if (!d[k]) continue;
      let v = d[k];
      if (x < w - 1) v = Math.min(v, d[k + 1] + 1);
      if (y < h - 1) {
        v = Math.min(v, d[k + w] + 1);
        if (x < w - 1) v = Math.min(v, d[k + w + 1] + 1);
        if (x > 0) v = Math.min(v, d[k + w - 1] + 1);
      }
      d[k] = v;
    }
  }
  return d;
}

/** The product in a studio photo: everything but the near-white background that reaches the border. */
export function productMask(img, threshold = 236) {
  const { w, h, px } = img;
  const mask = new Uint8Array(w * h).fill(1);
  const stack = [];
  const visit = (k) => { if (mask[k] && lum(px, k * 4) >= threshold) { mask[k] = 0; stack.push(k); } };
  for (let x = 0; x < w; x++) { visit(x); visit((h - 1) * w + x); }
  for (let y = 0; y < h; y++) { visit(y * w); visit(y * w + w - 1); }
  while (stack.length) {
    const k = stack.pop(), x = k % w;
    if (x > 0) visit(k - 1);
    if (x < w - 1) visit(k + 1);
    if (k >= w) visit(k - w);
    if (k < w * (h - 1)) visit(k + w);
  }
  return mask;
}

function solidBox(mask, w, h) {
  let x0 = w, y0 = h, x1 = -1, y1 = -1;
  for (let k = 0; k < mask.length; k++) {
    if (!mask[k]) continue;
    const x = k % w, y = (k - x) / w;
    if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y;
  }
  return x1 < 0 ? null : [x0, y0, x1, y1];
}

/** Where the cut sits in the photo's frame when nobody printed it: both products centred on each other. */
export function centredAt(cut, photo) {
  const solid = new Uint8Array(cut.w * cut.h);
  for (let k = 0; k < solid.length; k++) solid[k] = cut.px[k * 4 + 3] >= 250 ? 1 : 0;
  const a = solidBox(solid, cut.w, cut.h), b = solidBox(productMask(photo), photo.w, photo.h);
  if (!a || !b) return [0, 0];
  return [Math.round((b[0] + b[2] - a[0] - a[2]) / 2), Math.round((b[1] + b[3] - a[1] - a[3]) / 2)];
}

/**
 * Gives the cut the photo's own pixels back, in place. `photo` is the studio
 * photo in the API's frame and `at` the cut's top-left corner in that frame.
 * The best shift (±`search` px) and scale, the plain frame first on a tie,
 * are those where the difference between photo and redrawn product varies
 * least (a tone the API moved evenly does not count); then each pixel more
 * than `inset` px inside both the cut and the photo's product takes the
 * photo's colour, blended over `feather` px. Alpha is untouched. A redrawn
 * product too far from the photo (another shape, another frame, another
 * colour) is left as the API drew it.
 */
export function restorePhoto(cut, photo, at = [0, 0], {
  search = 6, scales = [1, 0.995, 1.005, 0.99, 1.01, 0.985, 1.015], inset = 2, feather = 3, maxResidual = 24, maxOffset = 40,
} = {}) {
  const { w, h, px } = cut;
  const solid = new Uint8Array(w * h);
  for (let k = 0; k < solid.length; k++) solid[k] = px[k * 4 + 3] >= 250 ? 1 : 0;
  const inCut = insideDistance(solid, w, h);
  const inPhoto = insideDistance(productMask(photo), photo.w, photo.h);
  const cx = w / 2, cy = h / 2;
  const probes = [];
  for (let y = 0; y < h; y += 3) for (let x = 0; x < w; x += 3) if (inCut[y * w + x] > inset + feather) probes.push(y * w + x);
  if (probes.length < 50) return { restored: 0, reason: 'too little solid product to compare' };
  let best = null;
  for (const s of scales) {
    for (let dy = -search; dy <= search; dy++) {
      for (let dx = -search; dx <= search; dx++) {
        let sum = 0, sumSq = 0;
        for (const k of probes) {
          const x = k % w, y = (k - x) / w;
          const ix = Math.round(at[0] + cx + (x - cx) * s + dx), iy = Math.round(at[1] + cy + (y - cy) * s + dy);
          const d = ix < 0 || iy < 0 || ix >= photo.w || iy >= photo.h ? 255 : lum(photo.px, (iy * photo.w + ix) * 4) - lum(px, k * 4);
          sum += d; sumSq += d * d;
        }
        const offset = sum / probes.length, residual = Math.sqrt(Math.max(0, sumSq / probes.length - offset * offset));
        if (!best || residual < best.residual) best = { s, dx, dy, residual, offset };
      }
    }
  }
  const fit = { scale: best.s, shift: [best.dx, best.dy], residual: Number(best.residual.toFixed(1)), offset: Number(best.offset.toFixed(1)) };
  if (best.residual > maxResidual || Math.abs(best.offset) > maxOffset) {
    return { restored: 0, ...fit, reason: `the redrawn product is too far from the photo (residual ${fit.residual}, tone ${fit.offset})` };
  }
  let restored = 0;
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const k = y * w + x;
      if (inCut[k] <= inset) continue;
      const fx = at[0] + cx + (x - cx) * best.s + best.dx, fy = at[1] + cy + (y - cy) * best.s + best.dy;
      const x0 = Math.floor(fx), y0 = Math.floor(fy);
      if (x0 < 0 || y0 < 0 || x0 + 1 >= photo.w || y0 + 1 >= photo.h) continue;
      const weight = Math.min(1, (inCut[k] - inset) / feather, (inPhoto[Math.round(fy) * photo.w + Math.round(fx)] - inset) / feather);
      if (weight <= 0) continue;
      const ax = fx - x0, ay = fy - y0, p = photo.px, pw = photo.w;
      for (let c = 0; c < 3; c++) {
        const top = p[(y0 * pw + x0) * 4 + c] * (1 - ax) + p[(y0 * pw + x0 + 1) * 4 + c] * ax;
        const bottom = p[((y0 + 1) * pw + x0) * 4 + c] * (1 - ax) + p[((y0 + 1) * pw + x0 + 1) * 4 + c] * ax;
        px[k * 4 + c] = Math.round((top * (1 - ay) + bottom * ay) * weight + px[k * 4 + c] * (1 - weight));
      }
      restored++;
    }
  }
  return { restored, ...fit };
}

/** The photo padded with white to the API's proportions and scaled to its frame, as a PNG path. */
function framedPhoto(photo, size, dir) {
  const [aw, ah] = size.split('x').map(Number);
  const [w, h] = sipsSize(photo);
  const padded = path.join(dir, 'padded.png'), framed = path.join(dir, 'framed.png');
  const ph = w / h > aw / ah ? Math.round(w * ah / aw) : h, pw = w / h > aw / ah ? w : Math.round(h * aw / ah);
  execFileSync('sips', ['-s', 'format', 'png', '-p', String(ph), String(pw), '--padColor', 'FFFFFF', photo, '--out', padded], { stdio: 'ignore' });
  execFileSync('sips', ['-z', String(ah), String(aw), padded, '--out', framed], { stdio: 'ignore' });
  return framed;
}

function describeRestore(r) {
  return r.restored
    ? `photo restored in ${r.restored} px (shift ${r.shift.join(',')}, scale ${r.scale}, residual ${r.residual}, tone ${r.offset})`
    : `photo NOT restored: ${r.reason}; the API's redrawn pixels stay`;
}

function keychainKey() {
  const key = execFileSync('security', ['find-generic-password', '-a', 'imagenes', '-s', 'vinabike-openai-api', '-w'], { encoding: 'utf8' }).trim();
  if (!key) throw new Error('No key in the keychain (service vinabike-openai-api, account imagenes).');
  return key;
}

function sipsSize(file) {
  const out = execFileSync('sips', ['-g', 'pixelWidth', '-g', 'pixelHeight', file], { encoding: 'utf8' });
  return [Number(/pixelWidth: (\d+)/.exec(out)[1]), Number(/pixelHeight: (\d+)/.exec(out)[1])];
}

async function post(form, timeoutMs) {
  const res = await fetch(ENDPOINT, {
    method: 'POST',
    headers: { Authorization: `Bearer ${keychainKey()}` },
    body: form,
    signal: AbortSignal.timeout(timeoutMs),
  });
  return { status: res.status, body: await res.json() };
}

/** Catalog data only. Never pass a customer, serial number or workshop notes. */
export function bikeReferencePrompt({ brand, model, kind, color }) {
  if (![brand, model, kind].every(value => typeof value === 'string' && value.trim())) {
    throw new Error('Missing brand, model or bike type');
  }
  const paint = color?.trim()
    ? `Frame paint in Chilean Spanish: ${color.trim()}.`
    : 'No color registered. Monochrome grayscale studio photograph, no color.';
  return [
    `A single photorealistic catalog product photograph of a ${brand.toUpperCase()} ${model.toUpperCase()}, ${kind}, Chile market.`,
    'Capture its characteristic frame silhouette, brand wordmark and period styling faithfully.',
    paint,
    'Exact perpendicular lateral drive-side view, chainring and chain visible, front wheel at right.',
    'Both wheels perfectly round, fully visible, on the same baseline, fill 90 percent of image width, equal white margins.',
    'Center the complete bike vertically and horizontally in a landscape 3:2 frame.',
    'Crisp studio softbox lighting, just a tiny soft contact shadow on seamless neutral white.',
    'No perspective, rider, scenery, stand, callout, labels, overlays or captions.',
    'No invented model year, specifications or component markings.',
  ].join(' ');
}

/** Run once per missing catalog variant, outside the ERP. Review before upload. */
export async function generateBikeReference(prompt, silhouette = false) {
  const response = await fetch('https://api.openai.com/v1/images/generations', {
    method: 'POST',
    headers: { Authorization: `Bearer ${keychainKey()}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      model: MODEL, size: '1536x1024', quality: 'medium', prompt,
      background: silhouette ? 'transparent' : 'opaque',
      output_format: silhouette ? 'png' : 'jpeg',
    }),
    signal: AbortSignal.timeout(240_000),
  });
  const body = await response.json();
  if (!response.ok) throw new Error(`API ${response.status}: ${body.error?.message}`);
  const usage = body.usage ?? {};
  return { image: Buffer.from(body.data[0].b64_json, 'base64'), usage, model: MODEL,
    estimatedUSD: body.usage ? imageCost(usage) : null };
}

function imageCost(u) {
  return ((u.output_tokens ?? 0) * 30 + (u.input_tokens_details?.image_tokens ?? 0) * 10 + (u.input_tokens_details?.text_tokens ?? 0) * 5) / 1e6;
}

async function main(argv) {
  if (argv[0] === '--check') {
    const form = new FormData();
    form.set('model', MODEL); form.set('quality', 'nope'); form.set('prompt', 'check');
    const { status, body } = await post(form, 30_000);
    console.log(status === 400 ? 'the API answers (400 as expected, nothing charged)' : `unexpected ${status}: ${JSON.stringify(body).slice(0, 300)}`);
    return;
  }
  const usage = 'Usage: gpt_cut_out.mjs <photo> <out.png> "<the product and the print on it>" [--redrawn]'
    + ' | --restore <photo> <cut.png> <out.png> [x y] | --check';
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'gpt-cut-'));
  try {
    if (argv[0] === '--restore') {
      const [, photo, cutPath, out, x, y] = argv;
      if (!photo || !cutPath || !out) { console.error(usage); process.exitCode = 2; return; }
      const [w, h] = sipsSize(photo);
      const frame = readPng(framedPhoto(photo, pickSize(w, h), dir));
      const cut = readPng(cutPath);
      const at = x !== undefined && y !== undefined ? [Number(x), Number(y)] : centredAt(cut, frame);
      const restore = restorePhoto(cut, frame, at);
      writePng(out, cut);
      console.log(`${out}: at ${at.join(',')}, ${describeRestore(restore)}`);
      return;
    }
    const redrawn = argv.includes('--redrawn');
    const [photo, out, description] = argv.filter((a) => a !== '--redrawn');
    if (!photo || !out || !description) { console.error(usage); process.exitCode = 2; return; }
    const [w, h] = sipsSize(photo);
    const size = pickSize(w, h);
    const framed = framedPhoto(photo, size, dir);
    const form = new FormData();
    form.set('model', MODEL);
    form.set('quality', 'high');
    form.set('background', 'transparent');
    form.set('output_format', 'png');
    form.set('size', size);
    form.set('prompt', cutOutPrompt(description));
    form.set('image[]', new Blob([fs.readFileSync(framed)], { type: 'image/png' }), 'photo.png');
    const started = Date.now();
    const { status, body } = await post(form, 240_000);
    if (status !== 200) throw new Error(`API ${status}: ${JSON.stringify(body.error ?? body).slice(0, 400)}`);
    const raw = path.join(dir, 'raw.png');
    fs.writeFileSync(raw, Buffer.from(body.data[0].b64_json, 'base64'));
    const img = stretchAndTrim(readPng(raw));
    const restore = redrawn ? 'redrawn pixels kept (--redrawn)' : describeRestore(restorePhoto(img, readPng(framed), img.box.slice(0, 2)));
    writePng(out, img);
    const u = body.usage ?? {};
    const cost = imageCost(u);
    console.log(`${out}: ${img.w}x${img.h} (box ${img.box.join(' ')} of the API image), ${((Date.now() - started) / 1000).toFixed(0)} s, about US$${cost.toFixed(3)}; ${restore}`);
  } finally {
    fs.rmSync(dir, { recursive: true });
  }
}

if (import.meta.url === `file://${process.argv[1]}`) {
  main(process.argv.slice(2)).catch((error) => { console.error(error.message); process.exitCode = 1; });
}
