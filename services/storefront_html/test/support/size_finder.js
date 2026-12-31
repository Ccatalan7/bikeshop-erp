// The products block chosen by size, as a visitor uses it: a wheel, a width,
// a valve, and what the shop has. `guide_blocks_test.dart` draws the page and
// runs one of these at a time:
//
//   node size_finder.js <page.json> <scenario>
'use strict';
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { Visitor } = require('./page_in_node.js');

const [, , file, scenario] = process.argv;
const { html, script, sizes } = JSON.parse(readFileSync(file, 'utf8'));

const all = (page, selector) => page.window.document.querySelectorAll(selector);
const text = (page, selector) => page.find(selector).textContent;
const shown = (page) => all(page, '.sz-list>li').filter((row) => !row.hidden)
  .map((row) => row.querySelector('.pcard-name').textContent.trim());
const strips = (page) => all(page, '.sz-widths').filter((strip) => !strip.hidden);
const pick = (page, strip, value) => {
  const cell = all(page, `${strip} input`).find((input) => input.value === value && input.shown);
  assert.ok(cell, `${value} is not to be picked`);
  cell.click();
};

const walks = {
  async 'every size shows what fits it'(page) {
    for (const [key, { wheel, label, rim, names }] of Object.entries(sizes)) {
      pick(page, '.sz-wheels', wheel);
      assert.equal(strips(page).length, 1, 'one strip of widths');
      pick(page, '.sz-widths', key);
      assert.deepEqual(shown(page), names, key);
      assert.equal(text(page, '.sz-size'), label);
      assert.equal(text(page, '.sz-rim'), `En milímetros termina en ${rim}`);
      assert.equal(text(page, '.sz-count'), names.length ? `${names.length} ${names.length > 1 ? 'productos' : 'producto'} en stock` : 'Sin stock');
      assert.equal(page.find('.sz-none').hidden, names.length > 0);
    }
  },

  async 'a wheel opens with the width more products fit'(page) {
    pick(page, '.sz-wheels', '700');
    // 28 to 45 mm: the first width inside is 28C.
    assert.equal(text(page, '.sz-size'), '700 x 28C');
    assert.deepEqual(shown(page), ['Cámara 700']);
    // Each wheel remembers its own.
    pick(page, '.sz-widths', '700x35C');
    pick(page, '.sz-wheels', '26');
    assert.equal(text(page, '.sz-size'), '26 x 2.10');
    pick(page, '.sz-wheels', '700');
    assert.equal(text(page, '.sz-size'), '700 x 35C');
  },

  async 'the valve leaves only its own'(page) {
    assert.deepEqual(shown(page), ['Cámara 26 ancha', 'Cámara 26 ancha francesa']);
    pick(page, '.sz-valves', 'francesa');
    assert.deepEqual(shown(page), ['Cámara 26 ancha francesa']);
    assert.equal(text(page, '.sz-count'), '1 producto en stock');
    pick(page, '.sz-valves', '');
    assert.equal(shown(page).length, 2);
  },

  async 'what is not in stock is asked for by its name'(page) {
    const ask = page.find('.sz-none a');
    assert.equal(ask.shown, false);
    pick(page, '.sz-wheels', '20');
    assert.ok(ask.shown);
    assert.equal(ask.href, `https://wa.me/56912345678?text=${encodeURIComponent('Hola, busco cámaras 20 x 1.50.')}`);
    pick(page, '.sz-widths', '20x1-3/8');
    pick(page, '.sz-valves', 'auto');
    assert.equal(ask.href, `https://wa.me/56912345678?text=${encodeURIComponent('Hola, busco cámaras 20 x 1 3/8, válvula de auto.')}`);
  },
};

(async () => {
  const page = await new Visitor().open('https://tienda.example/guias/medidas', { html, scripts: [script] });
  await walks[scenario](page);
})().catch((error) => { console.error(error); process.exit(1); });
