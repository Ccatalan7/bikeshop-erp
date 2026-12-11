// What «Letra» changes of each text of each family of blocks, and whether it
// is seen: each line is an option that moves nothing there.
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
  const car = home().find((b) => b.block_type === 'categoryGrid');
  const photos = (car.block_data.categories || []).map((c) => c.imageUrl).filter(Boolean);
  const pic = photos[0] || '';
  const mk = (type, extra = {}, id) => ({ id: 'b-' + type + (id || ''), block_type: type, is_visible: true, block_data: { ...(medidas[type] || {}).defaults, ...extra } });
  const synth = [
    mk('hero', {}, '-sinfoto'), mk('hero', { imageUrl: pic }, '-foto'),
    mk('carousel'), mk('products', { productSource: 'newest', subtitle: 'Un subtítulo' }), mk('services'), mk('about', { imageUrl: pic }), mk('testimonials'), mk('features'), mk('cta'), mk('cta', { imageUrl: pic }, '-foto'),
    mk('gallery', { layout: 'grid', title: 'Título', subtitle: 'Sub', images: photos.slice(0, 6).map((u) => ({ imageUrl: u })) }, '-cuadricula'),
    mk('contact'), mk('faq'), mk('pricing'), mk('team'), mk('stats'), mk('newsletter'), mk('videoBanner'), mk('partnersBanner', { title: 'Marcas' }), mk('brandLogos'), mk('categoryGrid', { title: 'Cat', subtitle: 'Sub' }), mk('route'), mk('text'), mk('googleReviews'),
  ];
  const seen = new Set(), real = [];
  for (const b of all) { const k = b.block_type + '|' + (b.block_data.layout || b.block_data.style_variant || b.block_data.variant || '') + '|' + (b.block_data.imageUrl ? 'f' : ''); if (seen.has(k)) continue; seen.add(k); real.push({ ...b, id: 'r-' + b.block_type + '-' + real.length }); }
  const list = [...synth, ...real].filter((b) => (!only || only.includes(b.block_type)) && b.block_type !== 'footer' && b.block_type !== 'canvas');
  const h = await open({ blocks: list.slice(0, 1), width: 1200, height: 1400 });
  await h.page.emulateMedia({ reducedMotion: 'reduce' });
  await h.start();
  const seenLine = new Set();
  for (const b0 of list) {
    const b = JSON.parse(JSON.stringify(b0)); b.is_visible = true;
    h.state.blocks = [{ id: 'sp', block_type: 'text', is_visible: true, block_data: { text: 'Antes', spacingAfter: 120 } }, b]; h.state.id = null;
    try {
      await h.redraw();
      await h.wait(80);
      const out = await h.page.evaluate(() => {
        const block = [].find.call(document.querySelectorAll('[data-block-id]'), (x) => !['header', 'footer', 'sp'].includes(x.dataset.blockId));
        if (!block) return ['(no se dibuja)'];
        const res = [];
        [].forEach.call(block.querySelectorAll('[data-edit-text]'), (el) => {
          if (!el.getClientRects().length) return;
          const name = el.getAttribute('data-edit-text'), raw = el.getAttribute('data-vb-fmt');
          if (!raw) { res.push(name + ': sin formato'); return; }
          const preset = JSON.parse(raw), was = el.getAttribute('style');
          const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
          let node = walker.nextNode(); while (node && !node.textContent.trim()) node = walker.nextNode();
          const leaf = node ? node.parentElement : el;
          const look = () => {
            const st = getComputedStyle(leaf), range = document.createRange();
            range.selectNodeContents(el);
            const rs = range.getClientRects(), r = rs.length ? rs[0] : { left: 0, top: 0, width: 0 };
            let deco = '', e = leaf; while (e && e !== block) { deco += getComputedStyle(e).textDecorationLine; e = e.parentElement; }
            return { size: st.fontSize, weight: st.fontWeight + st.webkitTextStrokeWidth, style: st.fontStyle, deco, color: st.color, gap: st.letterSpacing, line: st.lineHeight, left: Math.round(r.left), width: Math.round(el.getBoundingClientRect().width), family: st.fontFamily, upper: st.textTransform };
          };
          const set = (f) => { const css = vbFmt.style(f, preset); if (css) el.setAttribute('style', css); else el.removeAttribute('style'); return look(); };
          const base = set({});
          const test = (what, f, keys) => { const l = set(f); if (!keys.some((k) => l[k] !== base[k])) res.push(name + ': ' + what); };
          test('tamaño', { fontSize: 33 }, ['size']);
          test('negrita', { bold: true }, ['weight']);
          if (base.weight === set({ bold: true }).weight) test('negrita de ancho', { bold: true }, ['width', 'left']);
          test('cursiva', { italic: true }, ['style']);
          test('subrayado', { underline: true }, ['deco']);
          test('color', { textColor: 0xFF12AB34 }, ['color']);
          test('color del tema', { colorRole: 'accent' }, ['color']);
          test('entre letras', { letterSpacing: 5 }, ['gap']);
          test('entre líneas', { lineHeight: 2.2 }, ['line']);
          test('estilo', { textStyle: 'title1' }, ['size']);
          const c = set({ textAlign: 'center' }).left, rr = set({ textAlign: 'right' }).left, ll = set({ textAlign: 'left' }).left;
          const parent = el.parentElement.getBoundingClientRect();
          if (c === ll && rr === ll) { const ps = getComputedStyle(el.parentElement), es = getComputedStyle(el); res.push(name + ': alineación (' + base.width + '/' + Math.round(parent.width) + ') <' + el.className + '> en <' + el.parentElement.className + '> ' + ps.display + ' ' + ps.flexDirection + ' ' + ps.alignItems + ' · ' + es.display + ' ' + es.textAlign + ' max ' + es.maxWidth + ' ws ' + es.whiteSpace); }
          test('ancho', { boxWidth: 90 }, ['width']);
          { set({}); const es = getComputedStyle(el); const drawn = es.display === 'flex' ? es.justifyContent : es.textAlign; const as = /center/.test(drawn) ? 'center' : /right|end/.test(drawn) ? 'right' : 'left';
            const p0 = (() => { const q = document.createRange(); q.selectNodeContents(el); const r = q.getClientRects()[0]; return r ? [r.left, r.top, r.right] : [0,0,0]; })();
            const b0 = block.getBoundingClientRect().height;
            set({ textAlign: as });
            const p1 = (() => { const q = document.createRange(); q.selectNodeContents(el); const r = q.getClientRects()[0]; return r ? [r.left, r.top, r.right] : [0,0,0]; })();
            const b1 = block.getBoundingClientRect().height;
            if (Math.abs(p0[0] - p1[0]) > 1 || Math.abs(p0[1] - p1[1]) > 1 || Math.abs(b0 - b1) > 1) res.push(name + ': SE MUEVE al elegir la alineación que ya tiene (' + as + ') ' + JSON.stringify(p0.map(Math.round)) + '→' + JSON.stringify(p1.map(Math.round)) + ' alto ' + Math.round(b0) + '→' + Math.round(b1) + ' <' + el.className + '> en <' + el.parentElement.className + '>'); }
          if (was === null) el.removeAttribute('style'); else el.setAttribute('style', was);
        });
        return res;
      });
      const tag = b.block_type + ' ' + (b.block_data.layout || b.block_data.style_variant || b.block_data.variant || '');
      for (const line of out) { const key = tag + ' · ' + line.replace(/#\d+/, '#'); if (seenLine.has(key)) continue; seenLine.add(key); console.log(tag + ' [' + b.id + '] · ' + line); }
    } catch (e) { console.log('ERR', b.id, e.message.split('\n')[0]); }
  }
  await h.browser.close();
  process.exit(0);
})();
