// The editor, played in a Chrome of its own (2026-12-10): the draft's page
// comes from `serve_draft.dart` of this folder (port 4327) and this answers
// and writes what the editor would. Nothing reaches the app nor the database.
//
// A page's blocks are the `website_blocks` rows of a production read (they
// are never committed): `DRAFT_HOME` names the file of the home's.
const { chromium } = require('playwright-core');
const fs = require('fs');
const BASE = 'http://127.0.0.1:4327';
async function open({ blocks, width = 1309, height = 859, touch = false, scale = 1 }) {
  const medidas = await (await fetch(BASE + '/__medidas')).json();
  const state = { settings: {}, blocks: JSON.parse(JSON.stringify(blocks)), id: null, layer: null, msgs: [], html: null, draws: 0 };
  const browser = await chromium.launch({ executablePath: '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' });
  const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: scale, hasTouch: touch });
  page.on('pageerror', (e) => console.log('ERROR DE PÁGINA', e.message.split('\n')[0]));
  async function draw(extra = {}) {
    const t = Date.now();
    const res = await fetch(BASE + '/_html/editor/borrador', { method: 'POST', headers: { authorization: 'Bearer ' + 'banco-de-pruebas-'.repeat(4), 'content-type': 'application/json' },
      body: JSON.stringify({ path: '/', page: { home: true }, settings: state.settings, blocks: state.blocks.map((b, i) => ({ ...b, order_index: i })), ...extra }) });
    const json = await res.json();
    if (!json.html) throw new Error('no dibujó: ' + res.status + ' ' + JSON.stringify(json).slice(0, 200));
    state.draws++;
    state.lastDraw = Date.now() - t;
    return json.html;
  }
  const block = (id) => state.blocks.find((b) => b.id === id);
  const canvasOf = (b, slide) => (slide == null || slide < 0 ? b.block_data : (b.block_data.slides || [])[slide]);
  const site = medidas.__site || {};
  function info() {
    if (state.id === 'header' || state.id === 'footer') {
      const measure = {};
      for (const f of site[state.id] || []) measure[f.key] = { label: f.label, var: f.var, unit: f.unit, shown: f.shown, def: f.default, value: state.settings[f.key] ? +state.settings[f.key] : null, min: f.min, max: f.max, step: f.step, only: null };
      return { can: { styles: true, buttons: true, looks: true, photos: true, box: true, colors: true, layers: true, letters: true }, measure };
    }
    const b = block(state.id);
    if (!b) return null;
    const i = state.blocks.indexOf(b), d = b.block_data || {}, t = b.block_type;
    const st = d.style && typeof d.style === 'object' ? d.style : {};
    const exact = ['hero', 'carousel', 'canvas', 'videoBanner'].includes(t);
    const out = {
      bar: { first: i === 0, last: i === state.blocks.length - 1, visible: b.is_visible !== false, copy: true, paste: false },
      can: { styles: true, buttons: true, looks: true, photos: true, box: true, colors: true, layers: true, letters: true },
      names: { title: 'Título', subtitle: 'Subtítulo' },
      gap: { value: d.spacingAfter ?? 0, default: 0, max: 200, only: null },
      padding: { top: st.paddingTop ?? 48, bottom: st.paddingBottom ?? 48, topDefault: 48, bottomDefault: 48, max: 240, only: null },
    };
    if (exact) out.height = { min: 200, max: 1600, exact: true, value: d.blockHeight || null, design: false, only: null };
    if (!exact || t === 'hero' || t === 'videoBanner') out.scale = { min: 0.5, max: 2, value: d.contentScale || 1, only: null };
    const fields = (medidas[t] || {}).fields || [];
    const measure = {};
    for (const f of fields) {
      if (f.when && !f.when.values.includes(String(d[f.when.key] ?? ''))) continue;
      measure[f.key] = { label: f.label, var: f.var, unit: f.unit, shown: f.shown, def: f.default, value: d[f.key] ?? null, min: f.min, max: f.max, step: f.step, only: null };
    }
    if (Object.keys(measure).length) out.measure = measure;
    if (state.layer) {
      const doc = canvasOf(b, state.layer.slide);
      const el = ((doc || {}).elements || []).find((x) => x.id === state.layer.id);
      out.layer = { slide: state.layer.slide, id: state.layer.id };
      if (el) Object.assign(out.layer, { kind: el.type, name: el.type, words: el.type === 'text' || (el.type === 'button' && !el.actions), values: { ...el } });
    }
    return out;
  }
  const tell = (name, args) => page.evaluate(([n, a]) => window[n] && window[n].apply(null, a), [name, args]).catch(() => null);
  const mark = (show = false) => tell('vbDraftPicked', [state.id, info(), show]);
  async function redraw() {
    const html = await draw();
    const ok = await page.evaluate(([a, b]) => window.vbDraftPatch(a, b), [state.html, html]);
    state.html = html;
    if (!ok) { state.reloads = (state.reloads || 0) + 1; await load(html); }
    await mark();
    return ok;
  }
  async function load(html) {
    state.html = html;
    const y = await page.evaluate(() => scrollY).catch(() => 0);
    await page.unroute('**/__borrador').catch(() => {});
    await page.route('**/__borrador', (r) => r.fulfill({ status: 200, contentType: 'text/html; charset=utf-8', body: html }));
    await page.goto(BASE + '/__borrador', { waitUntil: 'load' });
    if (y) await page.evaluate((v) => scrollTo(0, v), y);
  }
  function textField(b, spec) {
    const at = spec.indexOf('@'), key = (at < 0 ? spec : spec.slice(0, at)).split(',')[0];
    let node = b.block_data;
    if (at >= 0) { const [list, index] = spec.slice(at + 1).split('#'); node = (b.block_data[list.split(',')[0]] || [])[+index] || {}; }
    const fk = key === 'text' ? 'formatting' : key + 'Formatting';
    return { node, key, fk };
  }
  function apply(fmt, changes) {
    const out = { ...(fmt || {}) };
    for (const [k, v] of Object.entries(changes || {})) if (v === null || v === false) delete out[k]; else out[k] = v;
    return out;
  }
  let pending = null;
  async function app(name, args) {
    state.msgs.push([name, ...args]);
    const [id] = args, b = block(id);
    const sized = { vbDraftHeight: 'blockHeight', vbDraftScale: 'contentScale', vbDraftGap: 'spacingAfter', vbDraftWidth: 'maxWidth' };
    if (name === 'vbDraftMeasure' && (id === 'header' || id === 'footer')) {
      if (args[2] === 'commit') { state.settings[args[1]] = String(args[3]); await tell('vbDraftSized', [true]); pending = redraw(); }
      if (args[2] === 'reset') { state.settings[args[1]] = ''; await tell('vbDraftSized', [true]); pending = redraw(); }
      return;
    }
    if (name === 'vbDraftPick') { state.id = id; state.layer = null; await mark(); }
    else if (name === 'vbDraftLayer') { state.layer = args[2] ? { slide: args[1], id: args[2] } : null; await mark(); }
    else if (name === 'vbDraftEdit' && b) {
      const [, field, phase, text, token, changes] = args, f = textField(b, field);
      if (phase === 'look' || phase === 'begin') await tell('vbDraftEditing', [String(f.node[f.key] ?? ''), field, token, f.node[f.fk] || {}, ['Bloque', 'Texto'], null]);
      else if (phase === 'set' || phase === 'commit') {
        if (phase === 'commit') f.node[f.key] = text;
        if (changes) f.node[f.fk] = apply(f.node[f.fk], changes);
        await tell('vbDraftEdited', [true, token]);
        pending = redraw();
      }
    } else if (name === 'vbDraftButton' && b) {
      const [, spec, , phase, token, value] = args;
      const [kind, index] = spec.split('#');
      const K = { button: ['label', 'link', 'style', 'size', 'look', ['filled', 'outline', 'text']],
        hero: ['ctaText', 'ctaLink', 'actionVariant', 'actionSize', 'actionLook', ['filled', 'outline', 'text']],
        slide: ['ctaText', 'ctaLink', 'actionVariant', 'actionSize', 'actionLook', ['filled', 'outline', 'text']],
        cta: ['buttonText', 'buttonLink', 'actionVariant', 'actionSize', 'actionLook', ['filled', 'outline']],
        ctaSecondary: ['secondaryText', 'secondaryLink', null, 'secondarySize', 'secondaryLook', []],
        plan: ['ctaText', 'ctaLink', null, 'actionSize', 'actionLook', []],
        video: ['ctaText', 'ctaLink', 'actionVariant', 'actionSize', 'actionLook', ['filled', 'outline', 'text']],
        viewAll: ['viewAllText', 'viewAllLink', null, null, 'viewAllLook', []] }[kind];
      const node = kind === 'slide' ? b.block_data.slides[+index] : kind === 'plan' ? b.block_data.plans[+index] : b.block_data;
      if (phase === 'look' || phase === 'begin') {
        await tell('vbDraftButtoning', [token, { label: node[K[0]] || 'Ver todos los productos', href: node[K[1]] || '/productos', variant: K[2] ? node[K[2]] || (kind === 'cta' || kind === 'button' ? 'filled' : 'outline') : 'outline',
          size: K[3] ? node[K[3]] || null : null, effectiveSize: 'medium', destination: 'Productos', look: node[K[4]] || null, looks: K[5], sizes: !!K[3], path: ['Bloque', 'Botón'] }]);
      } else if (phase === 'set' || phase === 'commit') {
        node[K[0]] = value.label; node[K[1]] = value.href;
        if (K[2]) node[K[2]] = value.variant;
        if (K[3] && value.size) node[K[3]] = value.size;
        const look = {}; for (const [k, v] of Object.entries(value.look || {})) if (v !== null) look[k] = v;
        if (Object.keys(look).length) node[K[4]] = look; else delete node[K[4]];
        await tell('vbDraftButtoned', [token, true]);
        pending = redraw();
      } else if (phase === 'pick') await tell('vbDraftButtonPicked', [token, '/servicios', 'Servicios']);
    } else if (name === 'vbDraftLayerSet' && b && args[3] === 'commit') {
      const doc = canvasOf(b, args[1]), el = doc.elements.find((x) => x.id === args[2]);
      Object.assign(el, args[4]);
      await tell('vbDraftLayerSet', [true]);
      pending = redraw();
    } else if (name === 'vbDraftLayerDrag' && b) {
      if (args[3] === 'commit') {
        const doc = canvasOf(b, args[1]), el = doc.elements.find((x) => x.id === args[2]);
        Object.assign(el, args[5]);
        await tell('vbDraftLayered', [true]);
        pending = redraw();
      }
    } else if (name === 'vbDraftMeasure' && b) {
      if (args[2] === 'commit') { b.block_data[args[1]] = args[3]; await tell('vbDraftSized', [true]); pending = redraw(); }
      if (args[2] === 'reset') { delete b.block_data[args[1]]; await tell('vbDraftSized', [true]); pending = redraw(); }
    } else if (sized[name] && b) {
      if (args[1] === 'commit') { b.block_data[sized[name]] = args[2]; if (name === 'vbDraftHeight' && args[3]) b.block_data.contentScale = args[3]; await tell('vbDraftSized', [true]); pending = redraw(); }
      if (args[1] === 'reset') { delete b.block_data[sized[name]]; if (name === 'vbDraftHeight') delete b.block_data.contentScale; await tell('vbDraftSized', [true]); pending = redraw(); }
    } else if (name === 'vbDraftPadding' && b && args[1] === 'commit') {
      const st = (b.block_data.style = { ...(b.block_data.style || {}) });
      if (args[2] !== 'bottom') st.paddingTop = args[3];
      if (args[2] !== 'top') st.paddingBottom = args[3];
      await tell('vbDraftSized', [true]);
      pending = redraw();
    }
  }
  await page.exposeFunction('__app', (name, args) => { app(name, args).catch((e) => console.log('EDITOR', name, e.message)); });
  await page.addInitScript(() => { window.flutter_inappwebview = { callHandler: (name, ...args) => { window.__app(name, args); } }; });
  const h = {
    page, state, browser, info, tell, mark, redraw,
    wait: (ms) => page.waitForTimeout(ms),
    async start() { await load(await draw()); await page.waitForTimeout(300); },
    async settle(ms = 500) { await page.waitForTimeout(ms); if (pending) { await pending; pending = null; } await page.waitForTimeout(120); },
    blockId: (type) => state.blocks.find((b) => b.block_type === type).id,
    async pick(type) { state.id = h.blockId(type); state.layer = null; await mark(true); await page.waitForTimeout(500); },
    async center(sel, n = 0) {
      const l = page.locator(sel).nth(n);
      await l.scrollIntoViewIfNeeded().catch(() => {});
      const r = await l.boundingBox();
      return r && { x: r.x + r.width / 2, y: r.y + r.height / 2, r };
    },
    async drag(sel, dx, dy, n = 0, shot) {
      const c = await h.center(sel, n);
      if (!c) throw new Error('no está ' + sel);
      await page.mouse.move(c.x, c.y);
      await page.mouse.down();
      for (let i = 1; i <= 8; i++) await page.mouse.move(c.x + (dx * i) / 8, c.y + (dy * i) / 8);
      if (shot) await page.screenshot({ path: shot });
      const during = await page.evaluate(() => [].map.call(document.querySelectorAll('.vb-chip'), (x) => (x.getClientRects().length ? x.textContent : '')).filter(Boolean));
      await page.mouse.up();
      return during;
    },
    box: (sel, n = 0) => page.evaluate(([s, i]) => { const e = [].filter.call(document.querySelectorAll(s), (x) => x.getClientRects().length)[i]; if (!e) return null; const r = e.getBoundingClientRect(); return [r.left, r.top, r.width, r.height].map((v) => Math.round(v)); }, [sel, n]),
    shot: (path, clip) => page.screenshot({ path, clip }),
    close: () => browser.close(),
  };
  return h;
}
module.exports = { open, home: () => JSON.parse(fs.readFileSync(process.env.DRAFT_HOME, 'utf8')) };
