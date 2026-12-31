// Dibuja las dos válvulas saliendo de la llanta, sin tapa y a la misma
// escala (1 mm son 12 px): la de auto, 8 mm en un hoyo de 8,5; la francesa,
// 6 mm en uno de 6,5, con su tuerca de fijación y la de la punta. Mismo
// metal que el dibujo del neumático. WebP con fondo transparente.
//
//   node valvulas.mjs <carpeta de salida> [ver.png]
import { createRequire } from 'node:module';
import { writeFileSync } from 'node:fs';
const require = createRequire(new URL('../../../../package.json', import.meta.url));
const { chromium } = require('playwright-core');

const [, , carpeta, ver] = process.argv;
const W = 720, H = 640, S = 12, cx = W / 2;
// La imagen parte justo donde parte la llanta, para que calce con su texto.
const ANCHO = W - 80;
// La cara de arriba de la llanta y su grueso; la cámara va debajo.
const llanta = 520, grueso = 3.2 * S;
const metal = (id, medio, claro = '#f2f4f6', oscuro = '#6f7983') => `<linearGradient id="${id}" gradientUnits="userSpaceOnUse" x1="${cx - medio}" x2="${cx + medio}" y1="0" y2="0"><stop offset="0" stop-color="${oscuro}"/><stop offset=".3" stop-color="${claro}"/><stop offset=".55" stop-color="#c4cbd2"/><stop offset="1" stop-color="${oscuro}"/></linearGradient>`;
const goma = (id, medio) => `<linearGradient id="${id}" gradientUnits="userSpaceOnUse" x1="${cx - medio}" x2="${cx + medio}" y1="0" y2="0"><stop offset="0" stop-color="#15171a"/><stop offset=".32" stop-color="#4b525a"/><stop offset=".6" stop-color="#2c3137"/><stop offset="1" stop-color="#121417"/></linearGradient>`;
const hilo = (medio, de, a, paso) => {
  let d = '';
  for (let y = de; y < a; y += paso) d += `M${cx - medio},${y.toFixed(1)} L${cx + medio},${(y + paso * 0.42).toFixed(1)} `;
  return d;
};
const base = (hoyo) => `
<path d="M40,${llanta} H${cx - hoyo / 2} V${llanta + grueso} H40 Z M${cx + hoyo / 2},${llanta} H${W - 40} V${llanta + grueso} H${cx + hoyo / 2} Z" fill="url(#llanta)"/>
<path d="M40,${llanta + 1.5} H${cx - hoyo / 2} M${cx + hoyo / 2},${llanta + 1.5} H${W - 40}" stroke="#f3f5f7" stroke-width="3"/>
<path d="M40,${llanta + grueso - 1.5} H${cx - hoyo / 2} M${cx + hoyo / 2},${llanta + grueso - 1.5} H${W - 40}" stroke="#7d8791" stroke-width="3"/>
<path d="M150,${llanta + grueso - 1} H${W - 150} C${W - 110},${llanta + grueso - 1} ${W - 84},${llanta + grueso + 24} ${W - 74},${H} H74 C84,${llanta + grueso + 24} 110,${llanta + grueso - 1} 150,${llanta + grueso - 1} Z" fill="url(#camara)"/>`;
const comun = `<linearGradient id="llanta" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stop-color="#cfd5db"/><stop offset="1" stop-color="#9aa3ad"/></linearGradient>
<linearGradient id="camara" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stop-color="#3f464e"/><stop offset=".5" stop-color="#23272c"/><stop offset="1" stop-color="#191c20"/></linearGradient>`;

const auto = (() => {
  const m = 4 * S, arriba = llanta - 39 * S;
  const rosca = arriba + 12 * S;
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${ANCHO}" height="${H}" viewBox="40 0 ${ANCHO} ${H}"><defs>${comun}${metal('m', m - 3, '#f6e7b8', '#8a7238')}${goma('g', m)}</defs>
${base(8.5 * S)}
<path d="M${cx - m},${llanta + grueso + 1} V${rosca} q0,-10 10,-10 H${cx + m - 10} q10,0 10,10 V${llanta + grueso + 1} Z" fill="url(#g)"/>
<path d="M${cx - m + 5},${rosca - 8} V${arriba + 8} l7,-8 H${cx + m - 12} l7,8 V${rosca - 8} Z" fill="url(#m)"/>
<path d="${hilo(m - 5, arriba + 12, rosca - 12, 8.4)}" stroke="#7a6430" stroke-width="2.6" opacity=".8"/>
<ellipse cx="${cx}" cy="${arriba + 1}" rx="${m - 12}" ry="6" fill="#6b5828"/>
<rect x="${cx - 6}" y="${arriba - 7}" width="12" height="12" rx="3" fill="#e9dcae"/>
</svg>`;
})();
const francesa = (() => {
  const m = 3 * S, arriba = llanta - 38 * S;
  const tubo = arriba + 9.5 * S;
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${ANCHO}" height="${H}" viewBox="40 0 ${ANCHO} ${H}"><defs>${comun}${metal('m', m)}${metal('n', 5.2 * S)}${metal('p', 2.3 * S)}</defs>
${base(6.5 * S)}
<rect x="${cx - m}" y="${tubo}" width="${2 * m}" height="${llanta + grueso - tubo}" fill="url(#m)"/>
<path d="${hilo(m, tubo + 8, llanta + grueso - 6, 7.2)}" stroke="#5d6771" stroke-width="2.4" opacity=".7"/>
<path d="M${cx - 5.2 * S},${llanta - 2} v-22 l7,-9 H${cx + 5.2 * S - 7} l7,9 v22 Z" fill="url(#n)"/>
<path d="M${cx - 5.2 * S},${llanta - 24} H${cx + 5.2 * S}" stroke="#7d8791" stroke-width="2"/>
<path d="M${cx - m},${tubo + 1} l10,-13 H${cx + m - 10} l10,13 Z" fill="url(#m)"/>
<rect x="${cx - 2.15 * S}" y="${tubo - 5.2 * S}" width="${4.3 * S}" height="${4.4 * S}" fill="url(#p)"/>
<path d="${hilo(2.15 * S, tubo - 5.2 * S + 5, tubo - 1.2 * S, 6.4)}" stroke="#5d6771" stroke-width="2.2" opacity=".75"/>
<rect x="${cx - 0.75 * S}" y="${arriba + 1.2 * S}" width="${1.5 * S}" height="${4 * S}" fill="#aab2bb"/>
<rect x="${cx - 2.3 * S}" y="${arriba}" width="${4.6 * S}" height="${3.1 * S}" rx="5" fill="url(#p)"/>
<path d="M${cx - 17},${arriba + 5} V${arriba + 32} M${cx - 6},${arriba + 5} V${arriba + 32} M${cx + 6},${arriba + 5} V${arriba + 32} M${cx + 17},${arriba + 5} V${arriba + 32}" stroke="#707a84" stroke-width="2.4"/>
</svg>`;
})();

const b = await chromium.launch({ executablePath: '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', headless: true });
const p = await (await b.newContext({ viewport: { width: ANCHO * 2, height: H } })).newPage();
await p.setContent(`<body style="margin:0;background:#fff;display:flex">${auto.replaceAll('id="', 'id="a-').replaceAll('url(#', 'url(#a-')}${francesa}</body>`);
if (ver) await p.screenshot({ path: ver });
for (const [nombre, svg] of [['auto', auto], ['francesa', francesa]]) {
  const webp = await p.evaluate(async ({ svg, ANCHO, H }) => {
    const img = new Image();
    img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg);
    await img.decode();
    const c = document.createElement('canvas'); c.width = ANCHO; c.height = H;
    c.getContext('2d').drawImage(img, 0, 0);
    return c.toDataURL('image/webp', 0.88);
  }, { svg, ANCHO, H });
  writeFileSync(`${carpeta}/valvula-${nombre}.webp`, Buffer.from(webp.split(',')[1], 'base64'));
}
await b.close();
