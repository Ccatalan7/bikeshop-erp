import { assertEquals } from "jsr:@std/assert@1";
import {
  canonicalStoreOrigin,
  cleanStoreText,
  createSupplierStoreReader,
  parsePrestaShopSearch,
  parseShopifySuggest,
  parseVtexSearch,
  parseWooCommerceProducts,
  quantityFromStockText,
} from "./store_reader.ts";

// La forma real de la conexión pública de WooCommerce, recortada de lo que
// contestó una tienda de proveedor el 2026-12-12.
const wooProduct = {
  id: 41895,
  name: "LUBRICANTE CADENA MIXBAR ENDURO RACE 12ML CERAMIC TI02",
  sku: "IM09481",
  permalink:
    "https://droppbike.cl/producto/lubricante-cadena-mixbar-enduro-race-12ml-ceramic-ti02/",
  is_in_stock: true,
  low_stock_remaining: null,
  stock_availability: { text: "25 disponibles", class: "in-stock wd-style-default" },
  prices: { price: "4990", regular_price: "4990", currency_code: "CLP", currency_minor_unit: 0 },
};

type Route = (url: URL) => Response | Promise<Response>;

function fakeFetch(route: Route, calls: string[] = []): typeof fetch {
  return ((input: string | URL | Request) => {
    const url = new URL(
      typeof input === "string" ? input : input instanceof URL ? input : input.url,
    );
    calls.push(`${url.pathname}${url.search}`);
    return Promise.resolve(route(url));
  }) as typeof fetch;
}

function json(value: unknown, status = 200): Response {
  return new Response(JSON.stringify(value), {
    status,
    headers: { "content-type": "application/json" },
  });
}

function read(route: Route, knownMethod: string | null = null, calls: string[] = []) {
  return createSupplierStoreReader({ fetchImpl: fakeFetch(route, calls) }).read(
    // deno-lint-ignore no-explicit-any
    { origin: "https://droppbike.cl", query: "lubricante cadena", knownMethod: knownMethod as any },
    new AbortController().signal,
  );
}

Deno.test("only the public https origin of the supplier sheet is read", () => {
  assertEquals(
    canonicalStoreOrigin("https://www.comercialciclo.cl/"),
    "https://www.comercialciclo.cl",
  );
  assertEquals(canonicalStoreOrigin("droppbike.cl"), "https://droppbike.cl");
  assertEquals(canonicalStoreOrigin("http://www.rburgos.cl/sitio/ap"), "https://www.rburgos.cl");
  assertEquals(canonicalStoreOrigin("https://10.0.0.1/"), null);
  assertEquals(canonicalStoreOrigin("https://localhost:8443/"), null);
  assertEquals(canonicalStoreOrigin("https://user:pass@droppbike.cl/"), null);
  assertEquals(canonicalStoreOrigin("ftp://droppbike.cl/"), null);
  assertEquals(canonicalStoreOrigin("https://shop.internal/"), null);
  assertEquals(canonicalStoreOrigin(""), null);
  assertEquals(canonicalStoreOrigin(null), null);
});

Deno.test("store text loses its markup and keeps its words", () => {
  assertEquals(
    cleanStoreText("Eje &#8211; <b>68/118</b>&nbsp;mm &amp; caja"),
    "Eje – 68/118 mm & caja",
  );
  assertEquals(cleanStoreText("   "), null);
});

Deno.test("a number is stock only when the store writes it as stock", () => {
  assertEquals(quantityFromStockText("25 disponibles"), 25);
  assertEquals(quantityFromStockText("Quedan 3 unidades"), 3);
  assertEquals(quantityFromStockText("12 in stock"), 12);
  assertEquals(quantityFromStockText("Disponible"), null);
  assertEquals(quantityFromStockText("Modelo 2024"), null);
});

Deno.test("woocommerce gives the exact stock and price", () => {
  const offers = parseWooCommerceProducts([wooProduct], "https://droppbike.cl");
  assertEquals(offers, [{
    name: "LUBRICANTE CADENA MIXBAR ENDURO RACE 12ML CERAMIC TI02",
    sku: "IM09481",
    price: 4990,
    currency: "CLP",
    inStock: true,
    quantity: 25,
    url: "https://droppbike.cl/producto/lubricante-cadena-mixbar-enduro-race-12ml-ceramic-ti02/",
  }]);
  // Precio en centavos: la tienda dice cuántas cifras son decimales.
  const cents = parseWooCommerceProducts([{
    ...wooProduct,
    prices: { price: "1299", currency_code: "USD", currency_minor_unit: 2 },
  }], "https://droppbike.cl");
  assertEquals(cents?.[0].price, 12.99);
  // Un enlace a otro sitio no viaja.
  const foreign = parseWooCommerceProducts(
    [{ ...wooProduct, permalink: "https://evil.cl/x" }],
    "https://droppbike.cl",
  );
  assertEquals(foreign?.[0].url, null);
  assertEquals(parseWooCommerceProducts({ products: [] }, "https://droppbike.cl"), null);
});

Deno.test("shopify and vtex answer in their own shapes", () => {
  const shopify = parseShopifySuggest({
    resources: {
      results: {
        products: [{
          title: "Cadena KMC X11",
          price: "19990.00",
          available: false,
          url: "/products/kmc-x11",
        }],
      },
    },
  }, "https://tienda.cl");
  assertEquals(shopify, [{
    name: "Cadena KMC X11",
    sku: null,
    price: 19990,
    currency: null,
    inStock: false,
    quantity: null,
    url: "https://tienda.cl/products/kmc-x11",
  }]);
  const vtex = parseVtexSearch([{
    productName: "Motor sellado 68/118",
    link: "https://www.tienda.cl/motor/p",
    items: [{
      itemId: "77",
      referenceId: [{ Key: "RefId", Value: "BB-118" }],
      sellers: [{ commertialOffer: { Price: 8990, AvailableQuantity: 4, IsAvailable: true } }],
    }],
  }, {
    productName: "Motor virtual",
    items: [{
      itemId: "78",
      sellers: [{ commertialOffer: { Price: 1, AvailableQuantity: 99999, IsAvailable: true } }],
    }],
  }], "https://tienda.cl");
  assertEquals(vtex?.[0], {
    name: "Motor sellado 68/118",
    sku: "BB-118",
    price: 8990,
    currency: null,
    inStock: true,
    quantity: 4,
    url: "https://www.tienda.cl/motor/p",
  });
  // 99999 es el stock «infinito» de VTEX: disponible, sin cantidad inventada.
  assertEquals(vtex?.[1].quantity, null);
  assertEquals(vtex?.[1].inStock, true);
});

Deno.test("the reader detects woocommerce and reads it", async () => {
  const calls: string[] = [];
  const reading = await read(
    (url) =>
      url.pathname.startsWith("/wp-json/wc/store/v1/products")
        ? json([wooProduct])
        : new Response("", { status: 404 }),
    null,
    calls,
  );
  assertEquals(reading.method, "woocommerce_store_api");
  assertEquals(reading.status, "ok");
  assertEquals(reading.offers[0].quantity, 25);
  assertEquals(calls.length, 1);
});

Deno.test("a known method is tried first", async () => {
  const calls: string[] = [];
  const reading = await read(
    (url) =>
      url.pathname === "/search/suggest.json"
        ? json({
          resources: {
            results: {
              products: [{
                title: "Lubricante cadena",
                price: "4990.00",
                available: true,
                url: "/products/l",
              }],
            },
          },
        })
        : new Response("", { status: 404 }),
    "shopify_storefront",
    calls,
  );
  assertEquals(reading.method, "shopify_storefront");
  assertEquals(calls[0].startsWith("/search/suggest.json"), true);
  assertEquals(calls.length, 1);
});

Deno.test("cloudflare means the ERP browser, never out of stock", async () => {
  const calls: string[] = [];
  const reading = await read(
    () =>
      new Response(
        "<html><title>Just a moment...</title><div id='challenge-platform'></div></html>",
        {
          status: 403,
          headers: { "content-type": "text/html" },
        },
      ),
    null,
    calls,
  );
  assertEquals(reading, { method: "erp_browser", status: "blocked", offers: [] });
  assertEquals(calls.length, 1, "one closed door closes the site");
});

Deno.test("a login wall means the ERP browser", async () => {
  const reading = await read(() =>
    new Response("<form><input name='user'><input type='password' name='pass'></form>", {
      status: 200,
      headers: { "content-type": "text/html" },
    })
  );
  assertEquals(reading, { method: "erp_browser", status: "login_required", offers: [] });
  const redirected = await read(() =>
    new Response(null, { status: 302, headers: { location: "https://droppbike.cl/mi-cuenta/" } })
  );
  assertEquals(redirected.status, "login_required");
});

Deno.test("a store with no public connection says so", async () => {
  const calls: string[] = [];
  const reading = await read(() => new Response("not here", { status: 404 }), null, calls);
  assertEquals(reading, { method: "erp_browser", status: "no_public_catalog", offers: [] });
  assertEquals(
    calls,
    [
      "/wp-json/wc/store/v1/products?search=lubricante%20cadena&per_page=10",
      "/search/suggest.json?q=lubricante%20cadena&resources%5Btype%5D=product&resources%5Blimit%5D=10",
      "/api/catalog_system/pub/products/search?ft=lubricante%20cadena&_from=0&_to=9",
      "/index.php?controller=search&s=lubricante%20cadena&ajax=1&resultsPerPage=10",
      "/",
    ],
    "each public connection once, then the front page",
  );
});

Deno.test("a portal whose front page asks for a password is for the ERP browser", async () => {
  const reading = await read((url) =>
    url.pathname === "/"
      ? new Response("<form><input type='text' name='u'><input type=password name='p'></form>", {
        status: 200,
        headers: { "content-type": "text/html" },
      })
      : new Response('{"code":"rest_no_route"}', {
        status: 404,
        headers: { "content-type": "application/json" },
      })
  );
  assertEquals(reading, { method: "erp_browser", status: "login_required", offers: [] });
});

Deno.test("a front page that only links to its login is a portal for the ERP browser", async () => {
  const reading = await read((url) =>
    url.pathname === "/"
      ? new Response(
        "<html><a href='https://portal.ejemplo.cl/login/'>Ingresar</a><a href='/wp-login.php?redirect_to=x'>x</a></html>",
        { status: 200, headers: { "content-type": "text/html" } },
      )
      : new Response("nope", { status: 404 })
  );
  assertEquals(reading, { method: "erp_browser", status: "login_required", offers: [] });
});

Deno.test("a path that drops the connection after the site answered is not a site down", async () => {
  const fetchImpl = ((input: string | URL | Request) => {
    const url = new URL(
      typeof input === "string" ? input : input instanceof URL ? input : input.url,
    );
    if (url.pathname === "/search/suggest.json") return Promise.reject(new TypeError("reset"));
    return Promise.resolve(new Response("nope", { status: 404 }));
  }) as typeof fetch;
  const reading = await createSupplierStoreReader({ fetchImpl }).read(
    { origin: "https://mkr.cl", query: "cadena", knownMethod: null },
    new AbortController().signal,
  );
  assertEquals(reading, { method: "erp_browser", status: "no_public_catalog", offers: [] });
});

Deno.test("a site that does not answer is unreachable, keeping its method", async () => {
  const reading = await createSupplierStoreReader({
    fetchImpl: (() => Promise.reject(new TypeError("connection refused"))) as typeof fetch,
  }).read(
    { origin: "https://droppbike.cl", query: "cadena", knownMethod: "woocommerce_store_api" },
    new AbortController().signal,
  );
  assertEquals(reading, { method: "woocommerce_store_api", status: "unreachable", offers: [] });
});

Deno.test("a redirect to another site is not followed", async () => {
  const calls: string[] = [];
  const reading = await read(
    () =>
      new Response(null, { status: 301, headers: { location: "https://otro-sitio.cl/wp-json/x" } }),
    null,
    calls,
  );
  assertEquals(reading.status, "no_public_catalog");
  assertEquals(calls.every((call) => !call.includes("otro-sitio")), true);
});

Deno.test("when the whole phrase finds nothing, the words without numbers are tried once", async () => {
  const calls: string[] = [];
  const reading = await createSupplierStoreReader({
    fetchImpl: fakeFetch((url) => {
      if (!url.pathname.startsWith("/wp-json/wc/store/v1/products")) {
        return new Response("", { status: 404 });
      }
      return url.searchParams.get("search") === "motor sellado"
        ? json([{ ...wooProduct, name: "Motor sellado 68/118mm" }])
        : json([]);
    }, calls),
  }).read(
    { origin: "https://droppbike.cl", query: "motor sellado 118", knownMethod: null },
    new AbortController().signal,
  );
  assertEquals(reading.status, "ok");
  assertEquals(reading.offers[0].name, "Motor sellado 68/118mm");
  assertEquals(calls.length, 2);
});

Deno.test("a part is asked by its other names before giving up", async () => {
  // Los catálogos escriben «PIÑÓN» y el taller pregunta «cassette».
  const asked: string[] = [];
  const reader = createSupplierStoreReader({
    fetchImpl: fakeFetch((url) => {
      const search = url.searchParams.get("search") ?? "";
      asked.push(search);
      return json(search === "piñón 11v" ? [{ ...wooProduct, name: "PIÑÓN 11V 11-42" }] : []);
    }),
  });
  const input = {
    origin: "https://tienda.example.com",
    knownMethod: "woocommerce_store_api" as const,
    otherNames: ["piñón 11v", "freewheel 11v"],
  };
  const signal = new AbortController().signal;
  const found = await reader.read({ ...input, query: "cassette 11v" }, signal);
  assertEquals(found.status, "ok");
  assertEquals(found.offers[0].name, "PIÑÓN 11V 11-42");
  assertEquals(asked, ["cassette 11v", "piñón 11v"], "the next names were not needed");

  asked.length = 0;
  const none = await reader.read(
    { ...input, query: "cassette 13v", otherNames: ["piñón 13v"] },
    signal,
  );
  assertEquals(none.status, "no_matches");
  assertEquals(asked, ["cassette 13v", "piñón 13v", "cassette"], "numbers go last");
});

Deno.test("an oversized answer is unreadable, not parsed", async () => {
  const reading = await createSupplierStoreReader({
    maxBytes: 100,
    fetchImpl: fakeFetch((url) =>
      url.pathname.startsWith("/wp-json")
        ? json(Array(50).fill(wooProduct))
        : new Response("", { status: 404 })
    ),
  }).read(
    { origin: "https://droppbike.cl", query: "cadena", knownMethod: null },
    new AbortController().signal,
  );
  assertEquals(reading.status, "unreadable");
});

// La búsqueda de PrestaShop contestando datos: la forma de una tienda en
// marcha el 2026-12-13, recortada. Derman publica así su catálogo.
const prestaShopAnswer = {
  rendered_products: "<div>…</div>",
  products: [
    {
      id_product: "6875",
      name: "CAMARA ARO 700X25/35C F/V 60MM PANARACER",
      reference: "PANARACER-70025/35",
      price: "$7.900",
      price_amount: 7900,
      category_name: "Ciclismo",
      link: "https://derman.cl/ciclismo/6875-camara-aro-700.html",
      canonical_url: "https://derman.cl/ciclismo/6875-camara-aro-700.html",
      add_to_cart_url: "https://derman.cl/carrito?add=1&id_product=6875",
    },
    {
      id_product: "6876",
      name: "CAMARA ARO 700X18/25C",
      reference: "",
      price_amount: "6500",
      availability: "unavailable",
      add_to_cart_url: null,
    },
    { id_product: "6877", name: "CAMARA SIN SEÑAL", price_amount: 5000, add_to_cart_url: null },
    { id_product: "6878", name: "CAMARA CON CANTIDAD", price_amount: 5000, quantity: 3 },
  ],
  pagination: { total_items: "4", pages_count: 1 },
};

Deno.test("prestashop answers its search as data", () => {
  const offers = parsePrestaShopSearch(prestaShopAnswer, "https://derman.cl");
  assertEquals(offers?.[0], {
    name: "CAMARA ARO 700X25/35C F/V 60MM PANARACER",
    sku: "PANARACER-70025/35",
    price: 7900,
    currency: null,
    inStock: true,
    quantity: null,
    url: "https://derman.cl/ciclismo/6875-camara-aro-700.html",
  });
  assertEquals(offers?.[1].inStock, false, "the store itself says it is unavailable");
  assertEquals(offers?.[1].price, 6500);
  assertEquals(offers?.[1].sku, null);
  // Un mayorista en modo catálogo deja vacío el botón de comprar en todo:
  // eso no es «sin stock».
  assertEquals(offers?.[2].inStock, null);
  assertEquals(offers?.[3].quantity, 3);
  assertEquals(offers?.[3].inStock, true);
  assertEquals(parsePrestaShopSearch({ products: "x" }, "https://derman.cl"), null);
  assertEquals(parsePrestaShopSearch([wooProduct], "https://derman.cl"), null);
});

Deno.test("the reader detects prestashop after the other connections are absent", async () => {
  const calls: string[] = [];
  const reading = await read(
    (url) =>
      url.pathname === "/index.php" && url.searchParams.get("controller") === "search" &&
        url.searchParams.get("ajax") === "1"
        ? json(prestaShopAnswer)
        : new Response("", { status: 404 }),
    null,
    calls,
  );
  assertEquals(reading.method, "prestashop_search");
  assertEquals(reading.status, "ok");
  assertEquals(reading.offers.length, 4);
  assertEquals(calls.length, 4, "woocommerce, shopify and vtex were asked first");
  assertEquals(calls[3].startsWith("/index.php?controller=search&s=lubricante%20cadena"), true);

  const known: string[] = [];
  await read(
    (url) =>
      url.pathname === "/index.php" ? json(prestaShopAnswer) : new Response("", { status: 404 }),
    "prestashop_search",
    known,
  );
  assertEquals(known.length, 1, "once known, it is the only door knocked");
});

Deno.test("a prestashop store in maintenance did not answer: it is not a store without catalog", async () => {
  const reading = await read(
    () =>
      new Response("<html><body id='maintenance-page'>En mantenimiento</body></html>", {
        status: 503,
        headers: { "content-type": "text/html" },
      }),
    "prestashop_search",
  );
  assertEquals(reading.status, "unreachable");
  assertEquals(reading.method, "prestashop_search");
});
