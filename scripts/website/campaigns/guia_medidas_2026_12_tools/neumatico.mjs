// Dibuja el costado de un neumático 29 x 2.25 (57-622) montado en su aro, a
// escala: 1 mm son 5,8 px, el talón asienta a 311 mm del centro y el
// neumático sube 57. Sale en WebP con fondo transparente, para que tome el
// gris de la página. Imprime además dónde quedó cada número, en porcentaje
// de la imagen: son los lugares de los rótulos del bloque «Imagen».
//
//   node neumatico.mjs <salida.webp> [ver.png]
import { createRequire } from 'node:module';
import { writeFileSync } from 'node:fs';
const require = createRequire(new URL('../../../../package.json', import.meta.url));
const { chromium } = require('playwright-core');

const [, , salida, ver] = process.argv;
const W = 2400, H = 800, S = 5.8;
const TALON = 311, ALTO = 57, R = TALON + ALTO, BORDE = 318.5;
const cx = W / 2, cy = 206 + R * S;
const punto = (mm, grados) => {
  const a = (grados * Math.PI) / 180;
  return [cx + mm * S * Math.sin(a), cy - mm * S * Math.cos(a)];
};
const n = (v) => v.toFixed(1);
const P = (mm, g) => punto(mm, g).map(n).join(',');
// Una franja del aro entre dos radios, de un ángulo a otro.
const franja = (r1, r2, a0 = -38, a1 = 38) =>
  `M${P(r2, a0)} A${n(r2 * S)},${n(r2 * S)} 0 0 1 ${P(r2, a1)} L${P(r1, a1)} A${n(r1 * S)},${n(r1 * S)} 0 0 0 ${P(r1, a0)} Z`;
const arco = (r, a0 = -38, a1 = 38) => `M${P(r, a0)} A${n(r * S)},${n(r * S)} 0 0 1 ${P(r, a1)}`;
// Un taco: cuatro esquinas en milímetros sobre la circunferencia y radio.
const taco = (g, ancho, r1, r2, angosta = 0.82, corre = 0) => {
  const medio = (ancho / 2 / R) * (180 / Math.PI);
  return `M${P(r1, g - medio + corre)} L${P(r2, g - medio * angosta)} L${P(r2, g + medio * angosta)} L${P(r1, g + medio + corre)} Z`;
};
// Un poco de desorden, siempre el mismo: la goma no es un engranaje.
let semilla = 7;
const azar = (de, a) => { semilla = (semilla * 16807) % 2147483647; return de + (semilla / 2147483647) * (a - de); };

const PASO = 2.35;
let corona = '', hombro = '', caras = '', brillo = '';
let i = 0;
for (let g = -37.5; g <= 37.5; g += PASO, i++) {
  corona += taco(g + PASO * 0.5 + azar(-0.06, 0.06), 6.6, R - 1.5, R + 3.1 + azar(-0.15, 0.15), 0.86);
  const largo = i % 2 ? 9.6 : 6.4;
  const ancho = (i % 2 ? 7.4 : 8.8) + azar(-0.2, 0.2);
  // La cara de arriba del taco del hombro y su costado, más claro.
  hombro += taco(g, ancho, R - 3.2, R + 1.7, 0.92);
  caras += taco(g, ancho, R - 3.2 - largo, R - 2.7, 0.97, i % 2 ? 0.1 : -0.06);
  const medio = (ancho / 2 / R) * (180 / Math.PI);
  brillo += `M${P(R - 2.9, g - medio * 0.94)} L${P(R - 2.9, g + medio * 0.94)} `;
}

// Los rayos salen de dos en dos, uno hacia cada lado de la maza.
let rayos = '', niples = '';
const DENTRO = 293.5;
for (let k = -4; k <= 3; k++) {
  const g = 5.625 + k * 11.25;
  const lado = k % 2 === 0 ? 1 : -1;
  const [x, y] = punto(DENTRO, g);
  const a = ((g + lado * 5.5) * Math.PI) / 180;
  const dx = -Math.sin(a), dy = Math.cos(a);
  const hasta = 420;
  rayos += `M${n(x)},${n(y)} L${n(x + dx * hasta)},${n(y + dy * hasta)} `;
  niples += `M${n(x - dx * 6)},${n(y - dy * 6)} L${n(x + dx * 46)},${n(y + dy * 46)} `;
}

// La válvula francesa, entre dos rayos, saliendo hacia el centro.
const [vx, vy] = punto(DENTRO, 0);
let hilo = '';
for (let y = vy + 34; y < H; y += 7) hilo += `M${n(vx - 17)},${n(y)} L${n(vx + 17)},${n(y + 2.5)} `;

const LETRA = 104, BASE = 335.6, SEP = 5;
const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${H}" viewBox="0 0 ${W} ${H}">
<defs>
<radialGradient id="goma" gradientUnits="userSpaceOnUse" cx="${cx}" cy="${n(cy)}" r="${n((R + 4) * S)}">
<stop offset="${n4(BORDE / (R + 4))}" stop-color="#17191d"/>
<stop offset="${n4((BORDE + 5) / (R + 4))}" stop-color="#24282d"/>
<stop offset="${n4((BORDE + 24) / (R + 4))}" stop-color="#363b42"/>
<stop offset="${n4((R - 13) / (R + 4))}" stop-color="#2b3036"/>
<stop offset="${n4((R - 2) / (R + 4))}" stop-color="#1c1f23"/>
<stop offset="1" stop-color="#15171a"/>
</radialGradient>
<radialGradient id="aro" gradientUnits="userSpaceOnUse" cx="${cx}" cy="${n(cy)}" r="${n(BORDE * S)}">
<stop offset="${n4(293 / BORDE)}" stop-color="#6f7882"/>
<stop offset="${n4(296 / BORDE)}" stop-color="#8b949e"/>
<stop offset="${n4(302 / BORDE)}" stop-color="#aab2bb"/>
<stop offset="${n4(311 / BORDE)}" stop-color="#c3cad1"/>
<stop offset="${n4(315.6 / BORDE)}" stop-color="#b2bac3"/>
<stop offset="${n4(316.4 / BORDE)}" stop-color="#e9edf1"/>
<stop offset="1" stop-color="#d3d9df"/>
</radialGradient>
<linearGradient id="metal" x1="${n(vx - 17)}" x2="${n(vx + 17)}" y1="0" y2="0" gradientUnits="userSpaceOnUse">
<stop offset="0" stop-color="#7d8791"/><stop offset=".35" stop-color="#eef1f4"/><stop offset=".6" stop-color="#c2c9d0"/><stop offset="1" stop-color="#737d87"/>
</linearGradient>
<path id="linea" d="${arco(BASE, -30, 30)}"/>
<filter id="grano" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency=".9" numOctaves="2" seed="4"/><feColorMatrix values="0 0 0 0 1  0 0 0 0 1  0 0 0 0 1  0 0 0 .55 -.24"/></filter>
<clipPath id="soloGoma"><path d="${franja(BORDE, R + 1)}"/></clipPath>
</defs>
<path d="${rayos}" stroke="#8a939d" stroke-width="11.6" fill="none"/>
<path d="${rayos}" stroke="#d9dee3" stroke-width="4" fill="none" transform="translate(-1.6 0)"/>
<path d="${niples}" stroke="#7b858f" stroke-width="22" fill="none"/>
<path d="${niples}" stroke="#cfd5db" stroke-width="8" fill="none" transform="translate(-3 0)"/>
<rect x="${n(vx - 17)}" y="${n(vy - 4)}" width="34" height="${n(H - vy + 8)}" fill="url(#metal)"/>
<path d="${hilo}" stroke="#5f6973" stroke-width="2.4" fill="none" opacity=".75"/>
<path d="M${n(vx - 33)},${n(vy + 3)} h66 l-5,24 h-56 z" fill="#4c555f"/>
<path d="M${n(vx - 33)},${n(vy + 3)} h66 l-1.6,7 h-62.8 z" fill="#8d97a1"/>
<path d="${corona}" fill="#101215"/>
<path d="${franja(BORDE - 1, R)}" fill="url(#goma)"/>
<path d="${hombro}" fill="#17191d"/>
<path d="${caras}" fill="#262a2f"/>
<path d="${brillo}" stroke="#4d545c" stroke-width="3.2" fill="none"/>
<g clip-path="url(#soloGoma)"><rect width="${W}" height="${H}" filter="url(#grano)" opacity=".1"/></g>
<path d="${arco(BORDE + 5.4)}" stroke="#4a5159" stroke-width="2.2" fill="none"/>
<path d="${arco(BORDE + 7.2)}" stroke="#111316" stroke-width="2.6" fill="none"/>
<path d="${arco(R - 17.4)}" stroke="#414850" stroke-width="1.8" fill="none"/>
<path d="${arco(R - 18.2)}" stroke="#16181b" stroke-width="2.2" fill="none"/>
<path d="${franja(293, BORDE)}" fill="url(#aro)"/>
<path d="${arco(BORDE + 0.2)}" stroke="#0c0d0f" stroke-width="5" fill="none" opacity=".75"/>
<path d="${arco(293.3)}" stroke="#565f69" stroke-width="3.4" fill="none"/>
<g font-family="'DIN Alternate','DIN Condensed',sans-serif" font-weight="700" font-size="${LETRA}" letter-spacing="${SEP}">
<text fill="#0f1114" transform="translate(1.4 2)"><textPath href="#linea" startOffset="50%" text-anchor="middle" xml:space="preserve">29 x 2.25&#160;&#160;&#160;&#160;57-622</textPath></text>
<text id="t" fill="#d8dde2"><textPath href="#linea" startOffset="50%" text-anchor="middle" xml:space="preserve">29 x 2.25&#160;&#160;&#160;&#160;57-622</textPath></text>
</g>
</svg>`;
function n4(v) { return v.toFixed(4); }

const b = await chromium.launch({ executablePath: '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', headless: true });
const p = await (await b.newContext({ viewport: { width: W, height: H } })).newPage();
await p.setContent(`<body style="margin:0;background:#f4f6f9">${svg}</body>`);
await p.evaluate(() => document.fonts.ready);
const lugares = await p.evaluate(({ W, H }) => {
  const t = document.querySelector('#t textPath');
  const caja = (de, a) => {
    let x0 = 1e9, x1 = -1e9, y0 = 1e9;
    for (let i = de; i < a; i++) { const e = t.getExtentOfChar(i); x0 = Math.min(x0, e.x); x1 = Math.max(x1, e.x + e.width); }
    for (let i = de; i < a; i++) { const s = t.getStartPositionOfChar(i); y0 = Math.min(y0, s.y); }
    return { x: +(((x0 + x1) / 2 / W) * 100).toFixed(2), base: +((y0 / H) * 100).toFixed(2), ancho: +(((x1 - x0) / W) * 100).toFixed(2) };
  };
  return { largo: t.getNumberOfChars(), '29': caja(0, 2), '2.25': caja(5, 9), '57': caja(13, 15), '622': caja(16, 19) };
}, { W, H });
console.log(JSON.stringify(lugares, null, 1));
if (ver) await p.screenshot({ path: ver });
const webp = await p.evaluate(async ({ svg, W, H }) => {
  const img = new Image();
  img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg);
  await img.decode();
  const c = document.createElement('canvas'); c.width = W; c.height = H;
  c.getContext('2d').drawImage(img, 0, 0);
  return c.toDataURL('image/webp', 0.86);
}, { svg, W, H });
writeFileSync(salida, Buffer.from(webp.split(',')[1], 'base64'));
await b.close();
console.log(salida);
