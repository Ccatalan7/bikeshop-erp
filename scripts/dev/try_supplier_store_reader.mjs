// Prueba el lector de tiendas de proveedores contra una tienda publica real,
// en Chrome sin ventana, con el mismo archivo que inyecta la app
// (`assets/browser/supplier_store_reader.js`).
//
//   node scripts/dev/try_supplier_store_reader.mjs "<busqueda>" <https://tienda> [<https://otra>]
//
// Hace lo que hace la app (`SupplierStoreBrowserReader`): mira la portada,
// prueba la conexion de cada plataforma y, si ninguna contesta, abre el
// buscador de la tienda y lee la pagina de resultados. No inicia sesion ni
// envia nada: solo tiendas publicas.
//
// Pocas consultas: el 2026-12-13 una tienda empezo a rechazar las conexiones
// minutos despues de una docena de cargas de prueba, y no se supo si fue por
// eso o por una mantencion de la noche. Una busqueda por vez, y no se repite
// en fila contra el mismo sitio.
//
// Necesita `node_modules/playwright-core` (npm ci) y Google Chrome instalado.
import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
const { chromium } = await import(resolve(root, 'node_modules/playwright-core/index.mjs'));
const source = readFileSync(resolve(root, 'assets/browser/supplier_store_reader.js'), 'utf8');

const [query, ...sites] = process.argv.slice(2);
if (!query || sites.length === 0 || sites.some((site) => !site.startsWith('https://'))) {
  console.error('uso: node scripts/dev/try_supplier_store_reader.mjs "<busqueda>" <https://tienda> ...');
  process.exit(64);
}

const KINDS = ['woocommerce_store_api', 'shopify_storefront', 'vtex_catalog', 'prestashop_search'];

function short(offer) {
  const stock = offer.stockText ? ` [${offer.stockText.slice(0, 40)}]` : '';
  return `${offer.name.slice(0, 60)} | sku=${offer.sku} | $${offer.price} ${offer.priceNote || ''}` +
    ` | stock=${offer.inStock}/${offer.quantity}${stock}`;
}

const browser = await chromium.launch({ channel: 'chrome', headless: true });
const context = await browser.newContext({
  locale: 'es-CL',
  // El mismo agente que usa la app en macOS.
  userAgent:
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15',
});

try {
  for (const site of sites) {
    const page = await context.newPage();
    console.log(`\n=== ${site}`);
    try {
      await page.goto(site, { timeout: 25000, waitUntil: 'domcontentloaded' });
      await page.waitForTimeout(2000);
      await page.evaluate(source);
      let detected = await page.evaluate(() => globalThis.__vinabikeStoreReader.detect());
      if (detected.challenge) {
        await page.waitForTimeout(7000);
        await page.evaluate(source);
        detected = await page.evaluate(() => globalThis.__vinabikeStoreReader.detect());
      }
      console.log(
        `portada: proteccion=${detected.challenge} mantencion=${detected.maintenance}` +
          ` ingreso=${detected.hasLoginForm} plataformas=[${detected.platforms.join(', ')}]`,
      );
      // Sin iniciar sesion, una tienda donde el taller tiene cuenta debe
      // decir `signed_out`: lo que se lea ahi es el precio publico.
      console.log(`  sesion de la cuenta: ${detected.session} · su ingreso: ${detected.loginUrl}`);
      if (detected.challenge) {
        console.log('  blocked: la proteccion no se paso');
        continue;
      }

      let read = false;
      const order = [
        ...detected.platforms,
        ...KINDS.filter((kind) => !detected.platforms.includes(kind)),
      ];
      for (const kind of order) {
        const started = Date.now();
        const result = await page.evaluate(
          ([apiKind, apiQuery]) => globalThis.__vinabikeStoreReader.readApi(apiKind, apiQuery),
          [kind, query],
        );
        console.log(
          `  conexion ${kind}: ${result.outcome} (${result.offers.length}) ${Date.now() - started} ms`,
        );
        if (result.outcome === 'read') {
          for (const offer of result.offers.slice(0, 6)) console.log(`     ${short(offer)}`);
          read = true;
          break;
        }
        if (result.outcome === 'login') break;
      }
      if (read) continue;

      const search = detected.search;
      if (!search) {
        console.log('  unreadable: la portada no trae un buscador reconocible');
        continue;
      }
      const url = new URL(search.action);
      for (const [key, value] of Object.entries(search.extra)) url.searchParams.set(key, value);
      url.searchParams.set(search.param, query);
      console.log(`  buscador: ${url}`);
      await page.goto(url.toString(), { timeout: 25000, waitUntil: 'domcontentloaded' });
      // Como la app: una tienda que se dibuja con JavaScript tarda en mostrar
      // sus resultados, asi que se mira hasta cuatro veces.
      for (let look = 0; look < 4; look += 1) {
        await page.waitForTimeout(1500);
        await page.evaluate(source);
        const result = await page.evaluate(() => globalThis.__vinabikeStoreReader.readPage());
        if (result.offers.length || result.noResults || result.hasLoginForm || look === 3) {
          const status = result.offers.length
            ? 'ok (antes de filtrar por identidad)'
            : result.noResults
            ? 'no_matches'
            : result.hasLoginForm
            ? 'login_required'
            : 'unreadable';
          console.log(
            `  pagina: ${status} · metodo=${result.method} ofertas=${result.offers.length}` +
              ` sinResultados=${result.noResults} sesion=${result.session} texto=${result.textLength}`,
          );
          for (const offer of result.offers.slice(0, 8)) console.log(`     ${short(offer)}`);
          break;
        }
      }
    } catch (error) {
      console.log(`  unreachable: ${String(error).split('\n')[0].slice(0, 160)}`);
    } finally {
      await page.close();
    }
  }
} finally {
  await browser.close();
}
