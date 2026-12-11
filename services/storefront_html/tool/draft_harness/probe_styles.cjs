// What «Estilo» changes of each family of blocks (ground, border, corners,
// shadow), and whether it is seen: 0 is a control that moves nothing.
//
// `DRAFT_HOME` and `DRAFT_ALL` name the files with the home's blocks and
// every page's (a production read, never committed); a first argument keeps
// some types: `node probe.cjs gallery,faq`.
const { open, home } = require('./editor.cjs');
const fs = require('fs');
const all = JSON.parse(fs.readFileSync(process.env.DRAFT_ALL, 'utf8'));
(async () => {
  const medidas = await (await fetch('http://127.0.0.1:4327/__medidas')).json();
  const only = process.argv[2] ? process.argv[2].split(',') : null;
  const h0 = home();
  const car = h0.find((b) => b.block_type === 'categoryGrid');
  const photos = (car.block_data.categories || []).map((c) => c.imageUrl).filter(Boolean);
  const pic = photos[0] || '';
  const mk = (type, extra = {}, id) => ({ id: 'b-' + type + (id || ''), block_type: type, is_visible: true, block_data: { ...(medidas[type] || {}).defaults, ...extra } });
  const synth = [
    mk('hero', {}, '-sinfoto'), mk('hero', { imageUrl: pic }, '-foto'),
    mk('carousel'), mk('products', { productSource: 'newest' }), mk('services'), mk('about', { imageUrl: pic }), mk('testimonials'), mk('features'), mk('cta'), mk('cta', { imageUrl: pic }, '-foto'),
    mk('gallery', { layout: 'grid', images: photos.slice(0, 6).map((u) => ({ imageUrl: u })) }, '-cuadricula'), mk('gallery', { layout: 'masonry', images: photos.slice(0, 5).map((u) => ({ imageUrl: u })) }, '-collage'), mk('gallery', { layout: 'carousel', images: photos.slice(0, 5).map((u) => ({ imageUrl: u })) }, '-carrusel'),
    mk('contact'), mk('faq'), mk('pricing'), mk('team'), mk('stats'), mk('newsletter'), mk('videoBanner'), mk('partnersBanner'), mk('brandLogos'), mk('categoryGrid'), mk('route'), mk('text'), mk('button'), mk('divider'), mk('googleReviews'), mk('canvas'),
  ];
  // Una muestra real de cada familia y diseño.
  const seen = new Set(), real = [];
  for (const b of all) { const k = b.block_type + '|' + (b.block_data.layout || b.block_data.style_variant || b.block_data.variant || '') + '|' + (b.block_data.imageUrl ? 'f' : ''); if (seen.has(k)) continue; seen.add(k); real.push({ ...b, id: 'r-' + b.block_type + '-' + real.length }); }
  const list = [...synth, ...real].filter((b) => (!only || only.includes(b.block_type)) && b.block_type !== 'footer');
  const h = await open({ blocks: list.slice(0, 1), width: 1200, height: 1800 });
  await h.page.emulateMedia({ reducedMotion: 'reduce' });
  const tools = await h.browser.newPage();
  await tools.goto('about:blank');
  const count = (png, rect) => tools.evaluate(async ([b64, r]) => {
    const i = new Image(); i.src = 'data:image/png;base64,' + b64; await i.decode();
    const c = document.createElement('canvas'); c.width = i.width; c.height = i.height; const x = c.getContext('2d', { willReadFrequently: true }); x.drawImage(i, 0, 0);
    const d = x.getImageData(0, 0, c.width, c.height).data;
    let magenta = 0, lime = 0;
    for (let k = 0; k < d.length; k += 4) { if (d[k] > 240 && d[k + 1] < 16 && d[k + 2] > 240) magenta++; if (d[k] < 16 && d[k + 1] > 240 && d[k + 2] < 16) lime++; }
    const at = (px, py) => { px = Math.max(0, Math.min(c.width - 1, Math.round(px))); py = Math.max(0, Math.min(c.height - 1, Math.round(py))); const o = (py * c.width + px) * 4; return [d[o], d[o + 1], d[o + 2]].join(','); };
    return { magenta: magenta / (c.width * c.height), lime, corner: at(r.x + 3, r.y + 3), w: c.width, h: c.height };
  }, [png, rect]);
  const diff = (a, b) => tools.evaluate(async ([p, q]) => {
    const load = async (s) => { const i = new Image(); i.src = 'data:image/png;base64,' + s; await i.decode(); const c = document.createElement('canvas'); c.width = i.width; c.height = i.height; const x = c.getContext('2d', { willReadFrequently: true }); x.drawImage(i, 0, 0); return x.getImageData(0, 0, c.width, c.height); };
    const A = await load(p), B = await load(q); if (A.width !== B.width || A.height !== B.height) return -1;
    let n = 0; for (let k = 0; k < A.data.length; k += 4) if (Math.abs(A.data[k] - B.data[k]) + Math.abs(A.data[k + 1] - B.data[k + 1]) + Math.abs(A.data[k + 2] - B.data[k + 2]) > 24) n++;
    return n;
  }, [a, b]);
  async function shoot(block, style) {
    const b = JSON.parse(JSON.stringify(block));
    b.is_visible = true;
    if (style) b.block_data.style = { ...(b.block_data.style || {}), ...style };
    h.state.blocks = [{ id: 'sp', block_type: 'text', is_visible: true, block_data: { text: 'Antes', spacingAfter: 120 } }, b]; h.state.id = null;
    const html = await (async () => { const before = h.state.html; await h.redraw(); return before; })();
    await h.page.addStyleTag({ content: '*,*::before,*::after{animation:none!important;transition:none!important}.vb-chip,.vb-tools,.vb-mark,.vb-add{display:none!important}' }).catch(() => {});
    await h.page.evaluate(() => scrollTo(0, 0));
    await h.wait(120);
    const r = await h.page.evaluate(() => { const e = [].find.call(document.querySelectorAll('[data-block-id]'), (x) => !['header', 'footer', 'sp'].includes(x.dataset.blockId)); if (!e) return null; const q = e.getBoundingClientRect(); return { x: q.left, y: q.top, width: q.width, height: q.height }; });
    if (!r || r.height < 2) return null;
    const pad = 40, clip = { x: 0, y: Math.max(0, r.y), width: 1200, height: Math.min(r.height + pad, 1800 - Math.max(0, r.y)) };
    const png = (await h.page.screenshot({ clip })).toString('base64');
    return { png, r, rel: { x: r.x, y: 0 } };
  }
  await h.start();
  const rows = [];
  for (const b of list) {
    try {
      const base = await shoot(b, null);
      if (!base) { console.log(b.id, 'no se dibuja'); continue; }
      const bg = await shoot(b, { backgroundType: 'solid', backgroundColor: '#FFFF00FF' });
      const border = await shoot(b, { borderWidth: 10, borderStyle: 'solid', borderColor: '#FF00FF00' });
      const radius = await shoot(b, { backgroundType: 'solid', backgroundColor: '#FFFF00FF', borderRadius: 40 });
      const shadow = await shoot(b, { shadowPreset: 'overlay', shadowEnabled: true, shadowBlur: 30, shadowOffsetY: 10, shadowColor: '#88000000' });
      const cb = await count(bg.png, bg.rel), cl = await count(border.png, border.rel);
      const dr = await diff(bg.png, radius.png), ds = await diff(base.png, shadow.png), db = await diff(base.png, bg.png);
      if (process.argv[3]) for (const [n, s] of Object.entries({ base, bg, border, radius, shadow })) fs.writeFileSync(`${process.env.DRAFT_OUT || '.'}/estilo-${b.id}-${n}.png`, Buffer.from(s.png, 'base64'));
      const row = { id: b.id, type: b.block_type, fondo: Math.round(cb.magenta * 100) + '%', cambia: db, borde: cl.lime, esquinas: dr, sombra: ds };
      rows.push(row);
      console.log(row.id.padEnd(28), 'fondo', row.fondo.padStart(4), String(row.cambia).padStart(7), ' borde', String(row.borde).padStart(6), ' esquinas', String(row.esquinas).padStart(6), ' sombra', String(row.sombra).padStart(7), (row.cambia === 0 || (row.cambia === -1 && row.fondo === '0%')) ? ' <<< FONDO NO SE VE' : '', cl.lime < 200 ? ' <<< BORDE NO SE VE' : '', dr === 0 ? ' <<< ESQUINAS NO' : '', ds === 0 ? ' <<< SOMBRA NO' : '');
    } catch (e) { console.log(b.id, 'ERROR', e.message.split('\n')[0]); }
  }
  await h.close();
})();
