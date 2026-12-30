// Lo que el lector de tiendas SI mira en la pagina: las tarjetas de producto
// (`assets/browser/supplier_store_reader.js`, R-81), en un Chrome sin ventana
// y con paginas copiadas de la forma de las reales. Nada sale a la red.
//
//   node test/scripts/supplier_store_reader_page_test.mjs
//
// Las reglas que no miran la pagina estan en
// `supplier_store_reader_rules_test.mjs`. Lo corre tambien
// `test/unit/supplier_store_reader_asset_test.dart`, que se lo salta donde no
// hay `playwright-core` o Google Chrome (salida 77).
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import test, { after } from 'node:test';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
const playwright = resolve(root, 'node_modules/playwright-core/index.mjs');
const SKIPPED = 77;
if (!existsSync(playwright)) process.exit(SKIPPED);
const { chromium } = await import(playwright);
let browser;
try {
  browser = await chromium.launch({ channel: 'chrome', headless: true });
} catch (_) {
  process.exit(SKIPPED);
}
after(() => browser.close());

const source = readFileSync(resolve(root, 'assets/browser/supplier_store_reader.js'), 'utf8');
const SITE = 'https://tienda.proveedor.cl';

async function read(body, path = '/Buscar?palabra=cadena',
  ask = () => globalThis.__vinabikeStoreReader.readPage()) {
  const page = await browser.newPage();
  try {
    await page.route('**/*', (route) => (route.request().url() === `${SITE}${path}`
      ? route.fulfill({
        contentType: 'text/html; charset=utf-8',
        body: `<!doctype html><title>Resultados</title><body>${body}</body>`,
      })
      : route.abort()));
    await page.goto(`${SITE}${path}`, { waitUntil: 'domcontentloaded' });
    await page.evaluate(source);
    return await page.evaluate(ask);
  } finally {
    await page.close();
  }
}

const short = (reading) => reading.offers.map((offer) =>
  [offer.name, offer.sku, offer.price, offer.priceNote].join(' | '));

// Un portal mayorista, medido el 2026-12-14 con la sesion del taller: la misma
// lista dos veces, en grilla (el precio sin signo) y en lista (escondida, con
// signo). Cada tarjeta enlaza ademas a los favoritos y a la busqueda misma.
function gridCard({ id, name, price, before }) {
  return `<div class="col-sm-4"><div class="product-default">
    <figure><a href="/Ficha/${id}/producto"><img></a>
      <div class="label-group">${before ? '<div class="product-label">Oferta</div><div class="product-label">-25%</div>' : ''}</div>
      <div class="btn-icon-group"><a class="btn-add-cart" href="/Buscar"><i></i></a></div></figure>
    <div class="product-details">
      <a class="btn-icon-wish" href="/MisFavoritos"><i></i></a>
      <h3 class="product-title"><a href="/Ficha/${id}/producto">${name}</a></h3>
      ${before ? `<div class="product-title"><del class="old-price"><span>$ ${before}</span></del></div>` : ''}
      <div class="price-box"><span class="product-price">${price}+ IVA</span></div>
      <div class="product-title">Código: ${id}</div>
      <a class="btn-add-cart" href="/Buscar"><span>AGREGAR AL CARRO</span></a>
    </div></div></div>`;
}

function listRow({ id, name, price }) {
  return `<div class="product-default left-details">
    <figure><a href="/Ficha/${id}/producto"><img></a></figure>
    <div class="product-details">
      <h3 class="product-title"><a href="/Ficha/${id}/producto">${name}</a></h3>
      <p>Descripción del producto.</p>
      <div class="price-box"><span class="product-price">$${price} + IVA</span></div>
      <div class="category-list"><b>Código:</b>${id}</div>
      <a class="btn-add-cart" href="/Buscar"><span>AGREGAR AL CARRO</span></a>
      <a class="btn-icon-wish" href="/MisFavoritos"><i></i></a>
    </div></div>`;
}

const PRODUCTS = [
  { id: 25153, name: 'Cadena 1 Velocidad 1/2x3/32', price: '2.250', before: '2.995' },
  { id: 19297, name: 'Cadena 6 Velocidades 1/2x3/32', price: '2.490' },
  { id: 25148, name: 'Cadena 9 Velocidades 1/2x5/64', price: '7.790' },
];

test('un portal que escribe sus precios sin signo, con la lista dos veces', async () => {
  const reading = await read(`
    <div id="grilla">${PRODUCTS.map(gridCard).join('')}</div>
    <div id="lista" style="display:none">${PRODUCTS.map(listRow).join('')}</div>`);
  assert.equal(reading.method, 'page_cards');
  assert.deepEqual(short(reading), [
    // El vigente, no el tachado.
    'Cadena 1 Velocidad 1/2x3/32 | 25153 | 2250 | + IVA',
    'Cadena 6 Velocidades 1/2x3/32 | 19297 | 2490 | + IVA',
    'Cadena 9 Velocidades 1/2x5/64 | 25148 | 7790 | + IVA',
  ]);
  assert.equal(reading.more, false);
  assert.equal(reading.offers[0].url, `${SITE}/Ficha/25153/producto`);
});

test('lo que trae un codigo: una sola ficha, y se sabe cual es', async () => {
  // La lectura de cada dia (R-301) busca por codigo: la pagina trae una ficha.
  const reading = await read(`
    <div id="grilla">${gridCard(PRODUCTS[0])}</div>
    <div id="lista" style="display:none">${listRow(PRODUCTS[0])}</div>`,
  '/Buscar?txtBuscar=25153');
  assert.equal(reading.method, 'page_cards');
  assert.deepEqual(short(reading), ['Cadena 1 Velocidad 1/2x3/32 | 25153 | 2250 | + IVA']);
  // Un codigo que la tienda no tiene: dice que no hay, y no con que se leyo.
  const none = await read('<p>No se encontraron productos</p>', '/Buscar?txtBuscar=99999');
  assert.deepEqual([none.method, none.noResults, none.offers], [null, true, []]);
});

test('una lista larga se lee entera: lo que calza puede ir al final', async () => {
  const many = Array.from({ length: 120 }, (_, index) => ({
    id: 30000 + index,
    name: `Cámara modelo ${index}`,
    price: '1.990',
  }));
  const reading = await read(`
    <div id="grilla">${many.map(gridCard).join('')}</div>
    <div id="lista" style="display:none">${many.map(listRow).join('')}</div>`);
  assert.equal(reading.offers.length, 120);
  assert.equal(reading.more, false);
  assert.equal(reading.offers.at(-1).sku, '30119');
});

test('la lista que sigue en otra pagina lo dice, con su direccion', async () => {
  const grid = `<div id="grilla">${PRODUCTS.map(gridCard).join('')}</div>`;
  const next = async (pager) => {
    const reading = await read(`${grid}${pager}`, undefined, () => ({
      more: globalThis.__vinabikeStoreReader.readPage().more,
      next: globalThis.__vinabikeStoreReader.nextPage(),
    }));
    return [reading.more, reading.next.url?.replace(SITE, '') || null];
  };
  const second = '/Buscar?palabra=cadena&pagina=2';
  assert.deepEqual(await next(`<nav class="pagination"><a href="${second}">Siguiente</a></nav>`), [true, second]);
  assert.deepEqual(await next(`<ul class="page-numbers pagination"><li class="active"><span>1</span></li><li><a href="${second}">2</a></li></ul>`), [true, second]);
  assert.deepEqual(await next(`<link rel="next" href="${second}">`), [true, second]);
  // Una sola pagina, o la ultima.
  assert.deepEqual(await next('<ul class="pagination"><li class="active"><a href="#">1</a></li></ul>'), [false, null]);
  assert.deepEqual(await next(`<ul class="pagination"><li><a href="/Buscar?palabra=cadena&pagina=1">1</a></li><li class="active"><a href="#">2</a></li></ul>`), [false, null]);
  // Un contenedor que se llama «pagina» no es un paginador.
  assert.deepEqual(await next(`<div class="pagina-contenido pager-wrap"><p>${'Texto de la tienda. '.repeat(12)}</p><a href="/oferta">2</a></div>`), [false, null]);
  // La flecha de un carrusel no es la pagina siguiente.
  assert.deepEqual(await next('<div class="slider"><a href="/marcas">Siguiente</a></div>'), [false, null]);
});

test('una lista que pagina sin cambiar de direccion se avanza con su control', async () => {
  // La forma de una tienda real (Ant Design), medida el 2026-12-14: los
  // numeros son enlaces sin direccion.
  const pages = [PRODUCTS.slice(0, 2), PRODUCTS.slice(2)];
  const seen = await read(`
    <div id="grilla"></div>
    <ul class="ant-pagination">
      <li class="ant-pagination-prev ant-pagination-disabled"><button disabled></button></li>
      <li class="ant-pagination-item ant-pagination-item-1 ant-pagination-item-active"><a>1</a></li>
      <li class="ant-pagination-item ant-pagination-item-2"><a>2</a></li>
      <li class="ant-pagination-next"><button></button></li></ul>
    <script>
      const pages = ${JSON.stringify(pages.map((products) => products.map(gridCard).join('')))};
      const show = (index) => {
        document.getElementById('grilla').innerHTML = pages[index];
        document.querySelectorAll('.ant-pagination-item').forEach((item, at) =>
          item.classList.toggle('ant-pagination-item-active', at === index));
      };
      document.querySelectorAll('.ant-pagination-item').forEach((item, index) =>
        item.addEventListener('click', () => show(index)));
      show(0);
    </script>`, undefined, () => {
    const reader = globalThis.__vinabikeStoreReader;
    const out = [];
    for (let turn = 0; turn < 3; turn += 1) {
      const page = reader.readPage();
      out.push([page.offers.map((offer) => offer.sku).join(','), page.more]);
      out.push(reader.nextPage());
    }
    return out;
  });
  assert.deepEqual(seen.slice(0, 4), [
    ['25153,19297', true], { clicked: true }, ['25148', false], { end: true },
  ]);
});

test('con signo manda el signo: el impuesto compartido no elige el tachado', async () => {
  const card = (id, inner) => `<li class="product"><a href="/producto/${id}"><h2>Neumático modelo ${id}</h2></a>${inner}</li>`;
  const reading = await read(`<ul>
    ${card(1, '<p class="price"><b>$ 6.195</b> <del>$ 8.850</del> <small>+ IVA</small></p>')}
    ${card(2, '<p class="price"><del>$8.850</del> <ins>$6.195</ins> <small>IVA incluido</small></p>')}
    ${card(3, '<p class="price"><span>12.990</span> <small>+ IVA</small></p>')}
  </ul>`);
  assert.deepEqual(short(reading), [
    'Neumático modelo 1 |  | 6195 | + IVA',
    'Neumático modelo 2 |  | 6195 | IVA incluido',
    'Neumático modelo 3 |  | 12990 | + IVA',
  ]);
});

// La hoja de estilos de un mayorista real esconde la pagina entera hasta que
// termina de cargar (medido el 2026-12-14): su formulario de ingreso estaba y
// el lector no lo veia, o si, segun cuanto tardara.
const CURTAIN = `<style>body:not(.loaded)>:not(.loading-overlay),
  body:not(.loaded)>:not(.loading-overlay) *{visibility:hidden!important}</style>
  <div class="loading-overlay">Cargando</div>`;
const LOGIN = `<form action="INC_check.php" method="POST">
  <label>Ingrese Email</label><input type="email" name="Email_TXT" value="alguien@ejemplo.cl">
  <label>Ingrese Contraseña</label><input type="password" name="Clave_TXT" value="no-sale-de-aqui">
  <button>INGRESAR</button></form>`;
const BRANDS = '<main><h2>Nuestras marcas</h2><p>Bicicletas, accesorios y repuestos a nivel nacional.</p></main>';
const detect = () => {
  const seen = globalThis.__vinabikeStoreReader.detect();
  return [seen.revealed, seen.hasLoginForm, seen.session, seen.sessionIsGuess];
};

test('una pagina que su tema todavia esconde no pierde su ingreso', async () => {
  const home = `${CURTAIN}<div class="page-wrapper"><nav>${LOGIN}</nav>${BRANDS}</div>`;
  assert.deepEqual(await read(home, '/', detect), [false, true, 'signed_out', true]);
  assert.deepEqual(
    await read(`${home}<script>document.body.classList.add('loaded')</script>`, '/', detect),
    [true, true, 'signed_out', true],
  );
});

test('un ingreso escondido en una pagina a la vista no pide la sesion', async () => {
  for (const hide of ['visibility:hidden', 'display:none']) {
    const page = `<div class="page-wrapper">${BRANDS}<div style="${hide}">${LOGIN}</div></div>`;
    assert.deepEqual(await read(page, '/', detect), [true, false, null, false], hide);
  }
});

test('una lista que su tema todavia esconde tambien dice que sigue', async () => {
  // Sin esto la lista parecia completa, y lo que iba en la pagina 2 no estaba.
  const reading = await read(`${CURTAIN}<div class="page-wrapper">
    <div id="grilla">${PRODUCTS.map(gridCard).join('')}</div>
    <nav class="pagination"><a href="/Buscar?palabra=cadena&pagina=2">Siguiente</a></nav></div>`);
  assert.deepEqual([reading.revealed, reading.offers.length, reading.more], [false, 3, true]);
});

test('la muestra dice que campos pide la pagina, nunca lo escrito en ellos', async () => {
  const sample = await read(
    `<div class="page-wrapper"><nav>${LOGIN}</nav>${BRANDS}<input type="hidden" name="token" value="secreto"></div>`,
    '/', () => globalThis.__vinabikeStoreReader.samplePage(),
  );
  assert.deepEqual(sample.fields, ['email Email_TXT', 'password Clave_TXT']);
  assert.doesNotMatch(JSON.stringify(sample), /alguien@|no-sale-de-aqui|secreto/);
});

test('a la conexion de una tienda se le pide la lista corta o la completa', async () => {
  // Con 20 productos la lista de una palabra ancha quedaba a medias: «cámara»
  // traia 20 de 63 y las de aro 29 iban despues.
  const page = await browser.newPage();
  try {
    const asked = [];
    await page.route('**/*', (route) => {
      const url = new URL(route.request().url());
      if (url.pathname === '/') {
        return route.fulfill({ contentType: 'text/html', body: '<!doctype html><body>Tienda</body>' });
      }
      if (url.pathname !== '/wp-json/wc/store/v1/products') return route.abort();
      asked.push(url.searchParams.get('per_page'));
      const count = Math.min(Number(url.searchParams.get('per_page')), 63);
      return route.fulfill({
        contentType: 'application/json',
        body: JSON.stringify(Array.from({ length: count }, (_, index) => ({
          name: `Cámara ${index + 1}`, sku: String(index), is_in_stock: true,
          prices: { price: '1990', currency_minor_unit: 0, currency_code: 'CLP' },
          permalink: `${SITE}/producto/${index}`,
        }))),
      });
    });
    await page.goto(`${SITE}/`, { waitUntil: 'domcontentloaded' });
    await page.evaluate(source);
    const counts = [];
    for (const most of [undefined, 100, 5000, 0]) {
      const answer = await page.evaluate(
        (value) => globalThis.__vinabikeStoreReader.readApi('woocommerce_store_api', 'camara', value),
        most,
      );
      assert.equal(answer.outcome, 'read');
      counts.push(answer.offers.length);
    }
    assert.deepEqual(asked, ['20', '100', '100', '1']);
    assert.deepEqual(counts, [20, 63, 63, 1]);
  } finally {
    await page.close();
  }
});

test('por codigo se pide ese producto y nada mas', async () => {
  // La lectura de cada dia (R-301): una sola cosa, con su codigo exacto.
  const page = await browser.newPage();
  try {
    const asked = [];
    await page.route('**/*', (route) => {
      const url = new URL(route.request().url());
      if (url.pathname === '/') {
        return route.fulfill({ contentType: 'text/html', body: '<!doctype html><body>Tienda</body>' });
      }
      if (url.pathname !== '/wp-json/wc/store/v1/products') return route.abort();
      asked.push([url.searchParams.get('sku'), url.searchParams.get('search')]);
      return route.fulfill({ contentType: 'application/json', body: '[]' });
    });
    await page.goto(`${SITE}/`, { waitUntil: 'domcontentloaded' });
    await page.evaluate(source);
    for (const byCode of [true, undefined]) {
      const answer = await page.evaluate(
        (value) => globalThis.__vinabikeStoreReader.readApi('woocommerce_store_api', '118910-10 JA21001', undefined, value),
        byCode,
      );
      assert.equal(answer.outcome, 'read');
    }
    assert.deepEqual(asked, [['118910-10 JA21001', null], [null, '118910-10 JA21001']]);
  } finally {
    await page.close();
  }
});
