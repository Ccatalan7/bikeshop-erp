// Las reglas del lector de tiendas que no miran la pagina
// (`assets/browser/supplier_store_reader.js`, R-81), sin navegador.
//
// Cada caso salio de una tienda real el 2026-12-13. Lo que si mira la pagina
// (tarjetas, tablas, el formulario del buscador) se prueba contra tiendas de
// verdad con `scripts/dev/try_supplier_store_reader.mjs`.
//
//   node test/scripts/supplier_store_reader_rules_test.mjs
//
// Lo corre tambien `test/unit/supplier_store_reader_asset_test.dart`.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
const source = readFileSync(resolve(root, 'assets/browser/supplier_store_reader.js'), 'utf8');

const BASE = 'https://tienda.proveedor.cl/';

function loadRules() {
  const sandbox = { URL, location: { href: BASE, hostname: 'tienda.proveedor.cl' } };
  vm.runInNewContext(source, sandbox, { filename: 'supplier_store_reader.js' });
  const reader = sandbox.__vinabikeStoreReader;
  assert.ok(reader && reader.rules, 'el lector no expone sus reglas');
  return reader.rules;
}

// Lo que sale del otro contexto no comparte prototipos con este.
const plain = (value) => JSON.parse(JSON.stringify(value));

const rules = loadRules();

test('una pagina sin resultados lo dice con una frase, no con un cero suelto', () => {
  for (
    const text of [
      'No hay resultados para "camara 29x".',
      'Se encontraron 0 resultados',
      '0 resultados',
      'No se encontraron productos',
      'Sin resultados para tu búsqueda',
      'No results found',
    ]
  ) {
    assert.equal(rules.saysNoResults(text), true, text);
  }
});

test('un precio que termina en cero delante de «Resultados» no es «0 resultados»', () => {
  // Una tienda con filtro de precio: la pagina tenia 16 productos.
  for (
    const text of [
      'Rango de Precio $ 37.731,00 $ 285.630,00 Resultados de búsqueda de \'llanta 29\' (16)',
      'Rango de Precio $ 0,00 $ 0,00 Resultados de búsqueda',
      '10 resultados',
      '120 resultados',
      'Resultados de búsqueda (8)',
    ]
  ) {
    assert.equal(rules.saysNoResults(text), false, text);
  }
});

test('un precio chileno se lee con su signo; una medida no es un precio', () => {
  assert.equal(rules.priceIn('$ 53.910'), 53910);
  assert.equal(rules.priceIn('$53.910'), 53910);
  assert.equal(rules.priceIn('CLP 12.990'), 12990);
  assert.equal(rules.priceIn('12.990 CLP'), 12990);
  assert.equal(rules.priceIn('$ 37.731,00'), 37731);
  assert.equal(rules.priceIn('$ 1.193.277'), 1193277);
  assert.equal(rules.priceIn('$990'), 990);
  assert.equal(rules.priceIn('Llanta 29 " 32h'), null);
  assert.equal(rules.priceIn('29 x 2.10'), null);
  assert.equal(rules.priceIn(''), null);
});

test('sin signo, una cifra es un precio sólo con el impuesto al lado', () => {
  // Un portal mayorista, medido el 2026-12-14 con la cuenta del taller.
  assert.equal(rules.priceIn('2.250+ IVA'), 2250);
  assert.equal(rules.priceIn('1.990 + IVA'), 1990);
  assert.equal(rules.priceIn('990+IVA'), 990);
  assert.equal(rules.priceIn('12.990 más IVA'), 12990);
  assert.equal(rules.priceIn('12.990 IVA incluido'), 12990);
  assert.equal(rules.priceIn('1.193.277 (IVA incl.)'), 1193277);
  // Un código, una medida y el porcentaje del impuesto no son precios.
  assert.equal(rules.priceIn('Código: 25153'), null);
  assert.equal(rules.priceIn('2.250'), null);
  assert.equal(rules.priceIn('19% IVA'), null);
  assert.equal(rules.priceIn('1/2x3/32x112L + IVA'), null);
  assert.equal(rules.priceIn('Incluye 19 + IVA'), null);
});

test('la base del precio sale de lo que dice la pagina', () => {
  assert.equal(rules.priceNoteIn('$ 2.350 + IVA'), '+ IVA');
  assert.equal(rules.priceNoteIn('Precio neto'), 'neto');
  assert.equal(rules.priceNoteIn('IVA incluido'), 'IVA incluido');
  assert.equal(rules.priceNoteIn('$ 2.350'), null);
});

test('el stock sale de las palabras que lo acompañan; un numero suelto no es stock', () => {
  assert.deepEqual(plain(rules.stockIn('Agotado')), { inStock: false, quantity: null });
  assert.deepEqual(plain(rules.stockIn('25 disponibles')), { inStock: true, quantity: 25 });
  assert.deepEqual(plain(rules.stockIn('Stock: 3')), { inStock: true, quantity: 3 });
  assert.deepEqual(plain(rules.stockIn('0 unidades')), { inStock: false, quantity: 0 });
  assert.deepEqual(plain(rules.stockIn('En stock')), { inStock: true, quantity: null });
  assert.deepEqual(plain(rules.stockIn('Envío a todo Chile')), { inStock: null, quantity: null });
  assert.deepEqual(plain(rules.stockIn('Aro 29')), { inStock: null, quantity: null });
});

test('en una tienda Odoo se busca en la tienda, no en todo el sitio', () => {
  const shop = { action: `${BASE}shop`, param: 'search', extra: {} };
  // El buscador de la portada devolvio una pagina de contenido, no productos.
  assert.deepEqual(
    plain(rules.odooShopChoice({
      isOdoo: true,
      action: `${BASE}website/search`,
      paths: ['/', '/shop/category/componentes-cadenas-79'],
      base: BASE,
    })),
    shop,
  );
  // Sin formulario en la portada, igual hay tienda.
  assert.deepEqual(
    plain(rules.odooShopChoice({ isOdoo: true, action: null, paths: ['/shop'], base: BASE })),
    shop,
  );
});

test('fuera de ese caso se respeta el buscador que trae la pagina', () => {
  const siteWide = `${BASE}website/search`;
  // No es Odoo.
  assert.equal(
    rules.odooShopChoice({ isOdoo: false, action: siteWide, paths: ['/shop'], base: BASE }),
    null,
  );
  // Odoo sin tienda: el buscador del sitio es lo unico que hay.
  assert.equal(
    rules.odooShopChoice({ isOdoo: true, action: siteWide, paths: ['/blog'], base: BASE }),
    null,
  );
  // El formulario ya es el de la tienda.
  assert.equal(
    rules.odooShopChoice({ isOdoo: true, action: `${BASE}shop`, paths: ['/shop'], base: BASE }),
    null,
  );
  // «/shopping» no es «/shop».
  assert.equal(
    rules.odooShopChoice({ isOdoo: true, action: siteWide, paths: ['/shopping'], base: BASE }),
    null,
  );
});

test('WooCommerce: el precio viene en unidades menores y el stock bajo es cantidad', () => {
  const offers = plain(rules.wooOffers([{
    name: 'Cámara 29 x 2.10 válvula presta',
    sku: 'CAM-29',
    prices: { price: '599000', currency_minor_unit: 2, currency_code: 'CLP' },
    is_in_stock: true,
    low_stock_remaining: 3,
    permalink: `${BASE}producto/camara-29`,
  }]));
  assert.equal(offers.length, 1);
  assert.equal(offers[0].price, 5990);
  assert.equal(offers[0].currency, 'CLP');
  assert.equal(offers[0].inStock, true);
  assert.equal(offers[0].quantity, 3);
  assert.equal(offers[0].url, `${BASE}producto/camara-29`);
  assert.equal(offers[0].priceNote, null);
  assert.equal(rules.wooOffers({ message: 'no es una lista' }), null);
});

test('WooCommerce: la base del precio sale de como lo escribe la tienda', () => {
  // Un mayorista escribe "(+ IVA)" junto al precio (medido el 2026-12-13).
  const offers = plain(rules.wooOffers([{
    name: 'Camara 700x28c butyl valvula francesa 60mm',
    sku: 'IM09125',
    prices: { price: '2491', currency_minor_unit: 0, currency_code: 'CLP' },
    price_html: '<span class="woocommerce-Price-amount amount">&#36;&nbsp;2.491</span> <small class="woocommerce-price-suffix">(+ IVA)</small>',
    is_in_stock: true,
  }]));
  assert.equal(offers[0].price, 2491);
  assert.equal(offers[0].priceNote, '+ IVA');
});

test('PrestaShop: el boton de comprar vacio no es «sin stock»', () => {
  // Un mayorista en modo catalogo deja vacio ese campo en todos sus productos.
  const catalogMode = plain(rules.prestaShopOffers({
    products: [{
      name: 'Cadena 9 velocidades',
      reference: 'CAD-9',
      price_amount: 5990,
      add_to_cart_url: '',
      availability: null,
      quantity: null,
      url: `${BASE}cadena-9v`,
    }],
  }));
  assert.equal(catalogMode.length, 1);
  assert.equal(catalogMode[0].inStock, null);
  assert.equal(catalogMode[0].price, 5990);

  const unavailable = plain(rules.prestaShopOffers({
    products: [{
      name: 'Cadena 10 velocidades',
      reference: 'CAD-10',
      price_amount: 7990,
      add_to_cart_url: '',
      availability: 'unavailable',
      quantity: null,
      url: `${BASE}cadena-10v`,
    }],
  }));
  assert.equal(unavailable[0].inStock, false);
});

// ── La sesion de la cuenta del taller (2026-12-13) ─────────────────────────
//
// El asistente mostro los precios publicos de un proveedor donde el taller
// compra con cuenta, sin decirlo. Lo que la pagina dice de la sesion decide
// de quien es el precio leido.

const noFacts = {
  odooLogged: null,
  isOdoo: false,
  wordpressLoggedIn: false,
  isWooCommerce: false,
  prestashopLogged: null,
  isPrestaShop: false,
  shopifyCustomer: null,
  isShopify: false,
  hasLogoutLink: false,
  loginLink: null,
  accountLink: null,
  hasLoginForm: false,
  base: BASE,
};

test('la plataforma dice si hay sesion: sin ella el precio es el publico', () => {
  // Medido en dos tiendas reales sin iniciar sesion: Odoo escribe
  // data-logged="false" y WooCommerce no pone la clase logged-in.
  assert.equal(rules.sessionChoice({ ...noFacts, isOdoo: true, odooLogged: false }), 'signed_out');
  assert.equal(rules.sessionChoice({ ...noFacts, isWooCommerce: true }), 'signed_out');
  assert.equal(rules.sessionChoice({ ...noFacts, isPrestaShop: true, prestashopLogged: false }), 'signed_out');
  assert.equal(rules.sessionChoice({ ...noFacts, isShopify: true, shopifyCustomer: false }), 'signed_out');

  assert.equal(rules.sessionChoice({ ...noFacts, isOdoo: true, odooLogged: true }), 'signed_in');
  assert.equal(
    rules.sessionChoice({ ...noFacts, isWooCommerce: true, wordpressLoggedIn: true }),
    'signed_in',
  );
  assert.equal(rules.sessionChoice({ ...noFacts, isPrestaShop: true, prestashopLogged: true }), 'signed_in');
  assert.equal(rules.sessionChoice({ ...noFacts, isShopify: true, shopifyCustomer: true }), 'signed_in');
});

test('sin plataforma conocida deciden los enlaces de la pagina', () => {
  assert.equal(rules.sessionChoice({ ...noFacts, hasLogoutLink: true }), 'signed_in');
  assert.equal(
    rules.sessionChoice({ ...noFacts, loginLink: `${BASE}login` }),
    'signed_out',
  );
  // Las dos cosas a la vez: quien puede salir, esta adentro.
  assert.equal(
    rules.sessionChoice({ ...noFacts, hasLogoutLink: true, loginLink: `${BASE}login` }),
    'signed_in',
  );
});

test('lo que la plataforma dice manda sobre un enlace', () => {
  // Un tema con «Cerrar sesion» escondido en el menu no cambia lo que Odoo dice.
  assert.equal(
    rules.sessionChoice({ ...noFacts, isOdoo: true, odooLogged: false, hasLogoutLink: true }),
    'signed_out',
  );
});

test('un enlace «Mi cuenta» esta con y sin sesion: no dice nada', () => {
  assert.equal(rules.sessionChoice({ ...noFacts, accountLink: `${BASE}mi-cuenta/` }), null);
  assert.equal(rules.sessionChoice(noFacts), null);
  assert.equal(rules.sessionChoice(null), null);
});

test('el ingreso es el enlace de la pagina, o la direccion de su plataforma', () => {
  assert.equal(
    rules.loginUrlChoice({ ...noFacts, isOdoo: true, loginLink: `${BASE}web/login?redirect=x` }),
    `${BASE}web/login?redirect=x`,
  );
  assert.equal(rules.loginUrlChoice({ ...noFacts, isOdoo: true }), `${BASE}web/login`);
  assert.equal(
    rules.loginUrlChoice({ ...noFacts, isWooCommerce: true, accountLink: `${BASE}mi-cuenta/` }),
    `${BASE}mi-cuenta/`,
  );
  assert.equal(rules.loginUrlChoice({ ...noFacts, isShopify: true }), `${BASE}account/login`);
  assert.equal(
    rules.loginUrlChoice({ ...noFacts, isPrestaShop: true }),
    `${BASE}index.php?controller=authentication`,
  );
  assert.equal(rules.loginUrlChoice(noFacts), null);
});

test('un portal cuya portada es el ingreso no tiene que enlazarlo', () => {
  // Comercial Ciclo, medido desde Chile el 2026-12-14: correo y contrasena en
  // la portada, y ningun enlace a «ingresar».
  const home = { ...noFacts, hasLoginForm: true };
  assert.equal(rules.sessionChoice(home), 'signed_out');
  assert.equal(rules.loginUrlChoice(home), BASE);
  // Un enlace de salida manda: un formulario escondido en el menu no cambia
  // que hay sesion. Y un enlace al ingreso, si existe, es el ingreso.
  assert.equal(rules.sessionChoice({ ...home, hasLogoutLink: true }), 'signed_in');
  assert.equal(
    rules.loginUrlChoice({ ...home, loginLink: `${BASE}login` }),
    `${BASE}login`,
  );
  assert.equal(rules.loginUrlChoice({ ...home, base: 'http://tienda.proveedor.cl/' }), null);
});

test('un formulario en la portada no prueba que no haya sesion', () => {
  // El mismo portal lo muestra tambien con la sesion iniciada: entrar de nuevo
  // en cada lectura fueron 18 ingresos en cinco minutos (2026-12-14).
  const home = { ...noFacts, hasLoginForm: true };
  assert.equal(rules.sessionIsGuess(home), true);
  for (
    const proof of [
      { loginLink: `${BASE}login` },
      { hasLogoutLink: true },
      { isOdoo: true, odooLogged: false },
      { isWooCommerce: true },
      { isPrestaShop: true, prestashopLogged: true },
    ]
  ) {
    assert.equal(rules.sessionIsGuess({ ...home, ...proof }), false, JSON.stringify(proof));
  }
  assert.equal(rules.sessionIsGuess(noFacts), false);
  assert.equal(rules.sessionIsGuess(null), false);
});

test('una pagina que pide la sesion lo dice, aunque no traiga el formulario', () => {
  for (
    const text of [
      'ATENCION: Usuario no esta autenticado, favor re-ingresar. Continuar',
      'Debe iniciar sesión para ver los precios',
      'Su sesión ha expirado',
      'Sesión caducada, vuelva a entrar',
      'You must be logged in to view this page',
    ]
  ) {
    assert.equal(rules.asksToSignIn(text), true, text);
  }
  for (
    const text of [
      'Cámara CST 29x1.90/2.35 $ 2.345',
      'Iniciar sesión Mi cuenta Carro de compras Cámaras 29',
      'No se encontraron productos',
      '',
      // Una pagina larga que lo nombra al pasar no es un muro.
      `Debe iniciar sesión para comentar. ${'Cámara 29 para MTB. '.repeat(400)}`,
    ]
  ) {
    assert.equal(rules.asksToSignIn(text), false, text.slice(0, 40));
  }
});

test('un ingreso conocido nunca sale por HTTP', () => {
  assert.equal(
    rules.loginUrlChoice({ ...noFacts, isOdoo: true, base: 'http://tienda.proveedor.cl/' }),
    null,
  );
});
