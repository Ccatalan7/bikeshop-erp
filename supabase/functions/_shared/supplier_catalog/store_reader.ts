/// El stock que un proveedor publica en su propia tienda (R-81, 2026-12-13).
///
/// Lee los DATOS de la tienda, no el texto de la pantalla: la conexión pública
/// oficial de WooCommerce, Shopify, VTEX o PrestaShop, que es lo que la tienda
/// misma usa para dibujar su página y mantiene correcto porque vende con eso.
/// Droppbike publica así «25 disponibles» y el precio exacto, sin clave.
///
/// Lo que no se puede leer desde un servidor se dice, no se adivina:
/// - un portal con clave es `login_required`;
/// - una tienda detrás de Cloudflare (Belda, medido el 2026-12-12) es
///   `blocked`.
/// Los dos se marcan `erp_browser`: los lee el navegador del ERP, que tiene la
/// sesión y es un navegador de verdad. Ninguno de los dos es «sin stock».
///
/// Sólo se habla con el origen HTTPS del sitio guardado en la ficha del
/// proveedor (o su variante con/sin «www»), nunca con una dirección que diga
/// una página o el modelo.

export const publicStoreMethods = [
  "woocommerce_store_api",
  "shopify_storefront",
  "vtex_catalog",
  "prestashop_search",
] as const;
export type PublicStoreMethod = (typeof publicStoreMethods)[number];
export type SupplierStoreMethod = PublicStoreMethod | "erp_browser" | "none";

export type SupplierStoreStatus =
  | "ok"
  | "no_matches"
  | "blocked"
  | "login_required"
  | "unreachable"
  | "unreadable"
  | "no_public_catalog";

export interface SupplierStoreOffer {
  name: string;
  sku: string | null;
  price: number | null;
  currency: string | null;
  inStock: boolean | null;
  quantity: number | null;
  url: string | null;
}

export interface SupplierStoreReading {
  method: SupplierStoreMethod;
  status: SupplierStoreStatus;
  offers: SupplierStoreOffer[];
}

export interface SupplierStoreReadInput {
  origin: string;
  query: string;
  knownMethod: SupplierStoreMethod | null;
  /// La misma pregunta con los otros nombres de la pieza, para cuando con el
  /// suyo no hay nada: «cassette» es «piñón» en casi todos los catálogos.
  otherNames?: readonly string[];
}

export interface SupplierStoreReader {
  read(input: SupplierStoreReadInput, signal: AbortSignal): Promise<SupplierStoreReading>;
}

export const MAX_STORE_OFFERS = 8;

const LOGIN_PATH = /(login|ingres|iniciar|signin|sign-in|my-account|mi-cuenta|acceso)/i;

const USER_AGENT =
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/537.36 (KHTML, like Gecko) " +
  "Chrome/124 Safari/537.36";

export function isPublicStoreMethod(value: unknown): value is PublicStoreMethod {
  return typeof value === "string" &&
    (publicStoreMethods as readonly string[]).includes(value);
}

/// El origen HTTPS del sitio de la ficha, o null si no es un nombre público.
export function canonicalStoreOrigin(website: unknown): string | null {
  if (typeof website !== "string") return null;
  let raw = website.trim();
  if (!raw || raw.length > 300) return null;
  if (!/^[a-z][a-z0-9+.-]*:\/\//i.test(raw)) raw = `https://${raw}`;
  let url: URL;
  try {
    url = new URL(raw);
  } catch (_) {
    return null;
  }
  if (url.protocol !== "https:" && url.protocol !== "http:") return null;
  if (url.username || url.password) return null;
  if (url.port && url.port !== "443" && url.port !== "80") return null;
  const host = url.hostname.toLowerCase().replace(/\.$/, "");
  if (!/^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$/.test(host)) {
    return null;
  }
  const labels = host.split(".");
  const tld = labels[labels.length - 1];
  if (!/^[a-z]{2,24}$/.test(tld)) return null;
  if (
    host === "localhost" ||
    ["localhost", "local", "internal", "invalid", "test", "example", "lan", "home"].includes(tld)
  ) {
    return null;
  }
  return `https://${host}`;
}

function sameSite(candidateHost: string, originHost: string): boolean {
  const strip = (host: string) => host.toLowerCase().replace(/^www\./, "");
  return strip(candidateHost) === strip(originHost);
}

/// El texto de una tienda: sin etiquetas, con sus entidades y en una línea.
export function cleanStoreText(value: unknown, maxLength = 140): string | null {
  if (typeof value !== "string") return null;
  const named: Record<string, string> = {
    amp: "&",
    lt: "<",
    gt: ">",
    quot: '"',
    apos: "'",
    nbsp: " ",
    ndash: "–",
    mdash: "—",
    times: "×",
    deg: "°",
  };
  const text = withoutControlCharacters(value)
    .replace(/<[^>]*>/g, " ")
    .replace(/&#(\d{1,6});/g, (_, code) => safeCodePoint(Number(code)))
    .replace(/&#x([0-9a-f]{1,6});/gi, (_, code) => safeCodePoint(parseInt(code, 16)))
    .replace(/&([a-z]+);/gi, (match, name) => named[name.toLowerCase()] ?? match)
    .replace(/\s+/g, " ")
    .trim();
  if (!text) return null;
  return text.length > maxLength ? `${text.slice(0, maxLength - 1)}…` : text;
}

function isControlCode(code: number): boolean {
  return code < 32 || code === 127;
}

function hasControlCharacter(text: string): boolean {
  for (let index = 0; index < text.length; index++) {
    if (isControlCode(text.charCodeAt(index))) return true;
  }
  return false;
}

/// Un salto de línea o un carácter de control de una tienda no llega al
/// modelo: se vuelve espacio.
function withoutControlCharacters(text: string): string {
  let clean = "";
  for (let index = 0; index < text.length; index++) {
    clean += isControlCode(text.charCodeAt(index)) ? " " : text[index];
  }
  return clean;
}

function safeCodePoint(code: number): string {
  if (!Number.isInteger(code) || code < 32 || code > 0x10ffff) return " ";
  try {
    return String.fromCodePoint(code);
  } catch (_) {
    return " ";
  }
}

function cleanCode(value: unknown): string | null {
  if (typeof value !== "string" && typeof value !== "number") return null;
  const text = String(value).trim();
  if (!text || text.length > 64 || /[<>]/.test(text) || hasControlCharacter(text)) return null;
  return text;
}

/// «25 disponibles», «Quedan 3 unidades», «12 in stock»: la cantidad sólo si
/// la tienda la escribe junto a esas palabras. Un número suelto no es stock.
export function quantityFromStockText(value: unknown): number | null {
  const text = cleanStoreText(value, 200);
  if (!text) return null;
  const match = text.match(
    /(\d{1,6})\s*(?:unidades?\s+)?(?:disponibles?|en stock|unidades?|in stock|available)\b/i,
  );
  if (!match) return null;
  const quantity = Number(match[1]);
  return Number.isSafeInteger(quantity) && quantity >= 0 ? quantity : null;
}

function finitePrice(value: number): number | null {
  return Number.isFinite(value) && value >= 0 && value < 1e9 ? Math.round(value * 100) / 100 : null;
}

function storeUrl(value: unknown, origin: string): string | null {
  if (typeof value !== "string" || !value.trim() || value.length > 500) return null;
  let url: URL;
  try {
    url = new URL(value.trim(), origin);
  } catch (_) {
    return null;
  }
  if (url.protocol !== "https:" || !sameSite(url.hostname, new URL(origin).hostname)) return null;
  url.hash = "";
  const text = url.toString();
  return text.length <= 300 ? text : null;
}

type FetchOutcome =
  | { kind: "json"; value: unknown }
  | { kind: "absent" }
  | { kind: "blocked" }
  | { kind: "login" }
  | { kind: "unreachable" }
  | { kind: "unreadable" };

interface ReaderContext {
  fetchImpl: typeof fetch;
  origin: string;
  timeoutMs: number;
  maxBytes: number;
  signal: AbortSignal;
}

async function readBounded(response: Response, maxBytes: number): Promise<string | null> {
  if (!response.body) return "";
  const reader = response.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel();
        return null;
      }
      chunks.push(value);
    }
  } catch (_) {
    return null;
  }
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return new TextDecoder().decode(bytes);
}

function looksBlocked(status: number, text: string, headers: Headers): boolean {
  if (headers.get("cf-mitigated")?.toLowerCase() === "challenge") return true;
  if (![403, 429, 503].includes(status)) return false;
  return /just a moment|cf-chl|attention required|cf-browser-verification|challenge-platform|captcha|sucuri|imunify|bot protection/i
    .test(text.slice(0, 20_000));
}

function looksLikeLogin(text: string): boolean {
  return /<input[^>]+type\s*=\s*["']?password/i.test(text.slice(0, 200_000));
}

async function fetchStoreJson(context: ReaderContext, pathAndQuery: string): Promise<FetchOutcome> {
  const originHost = new URL(context.origin).hostname;
  let url = `${context.origin}${pathAndQuery}`;
  for (let hop = 0; hop < 3; hop++) {
    let response: Response;
    try {
      response = await context.fetchImpl(url, {
        method: "GET",
        redirect: "manual",
        headers: {
          accept: "application/json, text/plain;q=0.9, */*;q=0.1",
          "accept-language": "es-CL,es;q=0.9",
          "user-agent": USER_AGENT,
        },
        signal: AbortSignal.any([context.signal, AbortSignal.timeout(context.timeoutMs)]),
      });
    } catch (_) {
      return { kind: "unreachable" };
    }
    if (response.status >= 300 && response.status < 400) {
      const location = response.headers.get("location");
      await response.body?.cancel().catch(() => {});
      if (!location) return { kind: "absent" };
      let next: URL;
      try {
        next = new URL(location, url);
      } catch (_) {
        return { kind: "absent" };
      }
      if (next.protocol !== "https:" || !sameSite(next.hostname, originHost)) {
        return { kind: "absent" };
      }
      if (LOGIN_PATH.test(next.pathname)) {
        return { kind: "login" };
      }
      url = next.toString();
      continue;
    }
    const text = await readBounded(response, context.maxBytes);
    if (text === null) return { kind: "unreadable" };
    if (looksBlocked(response.status, text, response.headers)) return { kind: "blocked" };
    if (response.status === 401 || response.status === 403) {
      return looksLikeLogin(text) ? { kind: "login" } : { kind: "absent" };
    }
    if (response.status >= 500) return { kind: "unreachable" };
    if (response.status !== 200 && response.status !== 206) return { kind: "absent" };
    const contentType = response.headers.get("content-type") ?? "";
    if (/json/i.test(contentType) || /^\s*[\[{]/.test(text)) {
      try {
        return { kind: "json", value: JSON.parse(text) };
      } catch (_) {
        return { kind: "unreadable" };
      }
    }
    return looksLikeLogin(text) ? { kind: "login" } : { kind: "absent" };
  }
  return { kind: "absent" };
}

/// La portada de un sitio sin conexión pública: si pide clave (un campo de
/// contraseña, o un enlace a su página de ingreso como RBX, que no muestra
/// productos sin sesión) es un portal para el navegador del ERP.
async function classifyFrontPage(
  context: ReaderContext,
): Promise<"login" | "blocked" | "unreachable" | "open"> {
  let response: Response;
  try {
    response = await context.fetchImpl(`${context.origin}/`, {
      method: "GET",
      redirect: "manual",
      headers: {
        accept: "text/html,application/xhtml+xml;q=0.9,*/*;q=0.1",
        "accept-language": "es-CL,es;q=0.9",
        "user-agent": USER_AGENT,
      },
      signal: AbortSignal.any([context.signal, AbortSignal.timeout(context.timeoutMs)]),
    });
  } catch (_) {
    return "unreachable";
  }
  if (response.status >= 300 && response.status < 400) {
    const location = response.headers.get("location") ?? "";
    await response.body?.cancel().catch(() => {});
    return LOGIN_PATH.test(location) ? "login" : "open";
  }
  const text = await readBounded(response, context.maxBytes);
  if (text === null) return "open";
  if (looksBlocked(response.status, text, response.headers)) return "blocked";
  if (looksLikeLogin(text)) return "login";
  return /href\s*=\s*["'][^"']*(?:\/login\/?["'?#]|wp-login\.php|\/mi-cuenta|\/my-account|\/ingresar|\/acceso)/i
      .test(text.slice(0, 400_000))
    ? "login"
    : "open";
}

type MethodOutcome =
  | { kind: "read"; offers: SupplierStoreOffer[] }
  | Exclude<FetchOutcome, { kind: "json" }>;

function record(value: unknown): Record<string, unknown> | null {
  return value !== null && typeof value === "object" && !Array.isArray(value)
    ? value as Record<string, unknown>
    : null;
}

export function parseWooCommerceProducts(
  value: unknown,
  origin: string,
): SupplierStoreOffer[] | null {
  if (!Array.isArray(value)) return null;
  const offers: SupplierStoreOffer[] = [];
  for (const raw of value) {
    const product = record(raw);
    if (!product) continue;
    const name = cleanStoreText(product.name);
    if (!name) continue;
    const prices = record(product.prices);
    const minorUnit = prices && Number.isInteger(prices.currency_minor_unit)
      ? Math.min(Math.max(prices.currency_minor_unit as number, 0), 4)
      : 0;
    const rawPrice = prices ? Number(prices.price) : NaN;
    const currency = prices && typeof prices.currency_code === "string" &&
        /^[A-Z]{3}$/.test(prices.currency_code)
      ? prices.currency_code
      : null;
    const availability = record(product.stock_availability);
    const lowStock = product.low_stock_remaining;
    offers.push({
      name,
      sku: cleanCode(product.sku),
      price: Number.isFinite(rawPrice) ? finitePrice(rawPrice / 10 ** minorUnit) : null,
      currency,
      inStock: typeof product.is_in_stock === "boolean" ? product.is_in_stock : null,
      quantity: typeof lowStock === "number" && Number.isSafeInteger(lowStock) && lowStock >= 0
        ? lowStock
        : quantityFromStockText(availability?.text),
      url: storeUrl(product.permalink, origin),
    });
    if (offers.length >= MAX_STORE_OFFERS) break;
  }
  return offers;
}

export function parseShopifySuggest(value: unknown, origin: string): SupplierStoreOffer[] | null {
  const resources = record(record(value)?.resources);
  const results = record(resources?.results);
  const products = results?.products;
  if (!Array.isArray(products)) return null;
  const offers: SupplierStoreOffer[] = [];
  for (const raw of products) {
    const product = record(raw);
    if (!product) continue;
    const name = cleanStoreText(product.title);
    if (!name) continue;
    const price = Number(product.price);
    offers.push({
      name,
      sku: null,
      price: Number.isFinite(price) ? finitePrice(price) : null,
      currency: null,
      inStock: typeof product.available === "boolean" ? product.available : null,
      quantity: null,
      url: storeUrl(product.url, origin),
    });
    if (offers.length >= MAX_STORE_OFFERS) break;
  }
  return offers;
}

export function parseVtexSearch(value: unknown, origin: string): SupplierStoreOffer[] | null {
  if (!Array.isArray(value)) return null;
  const offers: SupplierStoreOffer[] = [];
  for (const raw of value) {
    const product = record(raw);
    if (!product) continue;
    const name = cleanStoreText(product.productName);
    if (!name) continue;
    const item = Array.isArray(product.items) ? record(product.items[0]) : null;
    const seller = item && Array.isArray(item.sellers) ? record(item.sellers[0]) : null;
    const offer = record(seller?.commertialOffer);
    const available = offer?.AvailableQuantity;
    const quantity = typeof available === "number" && Number.isSafeInteger(available) &&
        available >= 0 && available < 9999
      ? available
      : null;
    const referenceIds = item && Array.isArray(item.referenceId) ? item.referenceId : [];
    const reference = record(referenceIds[0]);
    const price = typeof offer?.Price === "number" ? finitePrice(offer.Price) : null;
    offers.push({
      name,
      sku: cleanCode(reference?.Value) ?? cleanCode(item?.itemId),
      price,
      currency: null,
      inStock: typeof offer?.IsAvailable === "boolean"
        ? offer.IsAvailable
        : typeof available === "number"
        ? available > 0
        : null,
      quantity,
      url: storeUrl(product.link, origin),
    });
    if (offers.length >= MAX_STORE_OFFERS) break;
  }
  return offers;
}

/// La búsqueda de PrestaShop contestando datos (`ajax=1`): es la misma que
/// usa su página para dibujar los resultados. Derman la publica así; la forma
/// se comprobó además con una tienda PrestaShop en marcha el 2026-12-13.
///
/// No trae cuántas unidades hay. `add_to_cart_url` vacío NO se lee como «sin
/// stock»: un mayorista en modo catálogo lo deja vacío en todo.
export function parsePrestaShopSearch(value: unknown, origin: string): SupplierStoreOffer[] | null {
  const products = record(value)?.products;
  if (!Array.isArray(products)) return null;
  const offers: SupplierStoreOffer[] = [];
  for (const raw of products) {
    const product = record(raw);
    if (!product) continue;
    const name = cleanStoreText(product.name);
    if (!name) continue;
    const amount = typeof product.price_amount === "number"
      ? product.price_amount
      : typeof product.price_amount === "string"
      ? Number(product.price_amount)
      : NaN;
    const availability = typeof product.availability === "string" ? product.availability : null;
    const rawQuantity = product.quantity;
    const quantity = typeof rawQuantity === "number" && Number.isSafeInteger(rawQuantity) &&
        rawQuantity >= 0 && rawQuantity < 100_000
      ? rawQuantity
      : null;
    const canBeAdded = typeof product.add_to_cart_url === "string" &&
      product.add_to_cart_url.trim().length > 0;
    offers.push({
      name,
      sku: cleanCode(product.reference),
      price: Number.isFinite(amount) ? finitePrice(amount) : null,
      currency: null,
      inStock: availability === "unavailable"
        ? false
        : availability === "available" || availability === "last_remaining_items"
        ? true
        : quantity !== null
        ? quantity > 0
        : canBeAdded
        ? true
        : null,
      quantity,
      url: storeUrl(product.canonical_url, origin) ?? storeUrl(product.link, origin) ??
        storeUrl(product.url, origin),
    });
    if (offers.length >= MAX_STORE_OFFERS) break;
  }
  return offers;
}

async function readWithMethod(
  context: ReaderContext,
  method: PublicStoreMethod,
  query: string,
): Promise<MethodOutcome> {
  const q = encodeURIComponent(query);
  const path = method === "woocommerce_store_api"
    ? `/wp-json/wc/store/v1/products?search=${q}&per_page=10`
    : method === "shopify_storefront"
    ? `/search/suggest.json?q=${q}&resources%5Btype%5D=product&resources%5Blimit%5D=10`
    : method === "vtex_catalog"
    ? `/api/catalog_system/pub/products/search?ft=${q}&_from=0&_to=9`
    : `/index.php?controller=search&s=${q}&ajax=1&resultsPerPage=10`;
  const outcome = await fetchStoreJson(context, path);
  if (outcome.kind !== "json") return outcome;
  const offers = method === "woocommerce_store_api"
    ? parseWooCommerceProducts(outcome.value, context.origin)
    : method === "shopify_storefront"
    ? parseShopifySuggest(outcome.value, context.origin)
    : method === "vtex_catalog"
    ? parseVtexSearch(outcome.value, context.origin)
    : parsePrestaShopSearch(outcome.value, context.origin);
  // JSON que no tiene la forma de esa tienda: no es esa plataforma.
  return offers === null ? { kind: "absent" } : { kind: "read", offers };
}

/// La búsqueda de una tienda suele no calzar «68/118mm» con «118»: si la frase
/// entera no trae nada, se prueba una vez sin las palabras con números. Lo que
/// vuelva así lo juzga el asistente con la regla de identidad.
function relaxedQuery(query: string): string | null {
  const words = query.split(/\s+/).filter((word) => word && !/\d/.test(word));
  const relaxed = words.join(" ").trim();
  return relaxed.length >= 2 && relaxed !== query.trim() ? relaxed : null;
}

export function createSupplierStoreReader(
  options: { fetchImpl?: typeof fetch; timeoutMs?: number; maxBytes?: number } = {},
): SupplierStoreReader {
  const fetchImpl = options.fetchImpl ?? fetch;
  const timeoutMs = options.timeoutMs ?? 6_000;
  const maxBytes = options.maxBytes ?? 1_500_000;
  return {
    async read(input, signal) {
      const origin = canonicalStoreOrigin(input.origin);
      const query = input.query.trim();
      if (!origin || query.length < 2) {
        return { method: "none", status: "no_public_catalog", offers: [] };
      }
      const context: ReaderContext = { fetchImpl, origin, timeoutMs, maxBytes, signal };
      const order: PublicStoreMethod[] = [];
      if (isPublicStoreMethod(input.knownMethod)) order.push(input.knownMethod);
      for (const method of publicStoreMethods) if (!order.includes(method)) order.push(method);

      let sawUnreadable = false;
      // Si el sitio ya contestó una vez, una conexión cortada en otra ruta es
      // esa ruta bloqueada, no el sitio caído (mkr.cl corta `/products.json`
      // y contesta lo demás, 2026-12-13).
      let contacted = false;
      for (const method of order) {
        const outcome = await readWithMethod(context, method, query);
        if (outcome.kind === "read") {
          let offers = outcome.offers;
          const relaxed = relaxedQuery(query);
          for (const phrase of [...(input.otherNames ?? []), ...(relaxed ? [relaxed] : [])]) {
            if (offers.length > 0) break;
            const next = await readWithMethod(context, method, phrase);
            if (next.kind === "read") offers = next.offers;
          }
          return { method, status: offers.length > 0 ? "ok" : "no_matches", offers };
        }
        // Cloudflare o una clave cierran todas las puertas del sitio: seguir
        // probando sólo gasta tiempo.
        if (outcome.kind === "blocked") {
          return { method: "erp_browser", status: "blocked", offers: [] };
        }
        if (outcome.kind === "login") {
          return { method: "erp_browser", status: "login_required", offers: [] };
        }
        if (outcome.kind === "unreachable") {
          if (contacted) continue;
          return {
            method: isPublicStoreMethod(input.knownMethod) ? input.knownMethod : "none",
            status: "unreachable",
            offers: [],
          };
        }
        contacted = true;
        if (outcome.kind === "unreadable") sawUnreadable = true;
      }
      if (sawUnreadable) {
        return {
          method: isPublicStoreMethod(input.knownMethod) ? input.knownMethod : "none",
          status: "unreadable",
          offers: [],
        };
      }
      // Sin conexión pública: la portada dice si es un portal con clave (RBX)
      // o una tienda protegida, que sí se pueden leer desde el navegador del
      // ERP, o una página sin catálogo que leer.
      const front = await classifyFrontPage(context);
      if (front === "login") {
        return { method: "erp_browser", status: "login_required", offers: [] };
      }
      if (front === "blocked") {
        return { method: "erp_browser", status: "blocked", offers: [] };
      }
      if (front === "unreachable" && !contacted) {
        return { method: "none", status: "unreachable", offers: [] };
      }
      // Una tienda que se dibuja con JavaScript (TeknoBike en Wix) no tiene
      // una conexión que el servidor sepa leer, pero el navegador del ERP sí
      // la ve: ése es su camino.
      return { method: "erp_browser", status: "no_public_catalog", offers: [] };
    },
  };
}
