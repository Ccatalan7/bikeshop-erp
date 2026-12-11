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
//   node scripts/dev/gpt_cut_out.mjs <photo> <out.png> "<the product and the print on it>"
//   node scripts/dev/gpt_cut_out.mjs --check      (a request the API refuses for free)
//
// The description names the product and every printed word or logo that must
// stay («the black mountain bike saddle… REVIVAL zone, DYNAMIC zone… the metal
// rails»): naming them is what kept them letter for letter on 2026-12-11.
// Always compare the result with the catalog photo at 100 % before using it:
// the API returns a redrawn image, not the photo's pixels.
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

async function main(argv) {
  if (argv[0] === '--check') {
    const form = new FormData();
    form.set('model', MODEL); form.set('quality', 'nope'); form.set('prompt', 'check');
    const { status, body } = await post(form, 30_000);
    console.log(status === 400 ? 'the API answers (400 as expected, nothing charged)' : `unexpected ${status}: ${JSON.stringify(body).slice(0, 300)}`);
    return;
  }
  const [photo, out, description] = argv;
  if (!photo || !out || !description) {
    console.error('Usage: gpt_cut_out.mjs <photo> <out.png> "<the product and the print on it>" | --check');
    process.exitCode = 2;
    return;
  }
  const [w, h] = sipsSize(photo);
  const form = new FormData();
  form.set('model', MODEL);
  form.set('quality', 'high');
  form.set('background', 'transparent');
  form.set('output_format', 'png');
  form.set('size', pickSize(w, h));
  form.set('prompt', cutOutPrompt(description));
  form.set('image[]', new Blob([fs.readFileSync(photo)], { type: photo.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg' }), path.basename(photo));
  const started = Date.now();
  const { status, body } = await post(form, 240_000);
  if (status !== 200) throw new Error(`API ${status}: ${JSON.stringify(body.error ?? body).slice(0, 400)}`);
  const raw = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'gpt-cut-')), 'raw.png');
  fs.writeFileSync(raw, Buffer.from(body.data[0].b64_json, 'base64'));
  const img = stretchAndTrim(readPng(raw));
  writePng(out, img);
  fs.rmSync(path.dirname(raw), { recursive: true });
  const u = body.usage ?? {};
  const cost = ((u.output_tokens ?? 0) * 30 + (u.input_tokens_details?.image_tokens ?? 0) * 10 + (u.input_tokens_details?.text_tokens ?? 0) * 5) / 1e6;
  console.log(`${out}: ${img.w}x${img.h} (box ${img.box.join(' ')} of the API image), ${((Date.now() - started) / 1000).toFixed(0)} s, about US$${cost.toFixed(3)}`);
}

if (import.meta.url === `file://${process.argv[1]}`) {
  main(process.argv.slice(2)).catch((error) => { console.error(error.message); process.exitCode = 1; });
}
