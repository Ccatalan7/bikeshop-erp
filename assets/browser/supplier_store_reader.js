(function () {
  'use strict';

  // Lector de la tienda de un proveedor, desde adentro de su propia pagina.
  //
  // Corre en el navegador sin ventana del ERP, que tiene la sesion del taller,
  // es un navegador de verdad y sale por la red del taller. Por eso puede leer
  // lo que el servidor no: un portal con clave, una tienda detras de una
  // proteccion y una que solo contesta desde Chile.
  //
  // Lee DATOS, de lo mas confiable a lo menos:
  //
  //   readApi   la conexion oficial de la plataforma (WooCommerce, Shopify,
  //             VTEX, PrestaShop), pedida desde la misma pagina: es lo que la
  //             tienda usa para dibujarse.
  //   readPage  la pagina de resultados que ya esta cargada: la ficha que la
  //             tienda publica para Google (JSON-LD), una tabla de resultados
  //             reconocida por sus encabezados, y al final las tarjetas de
  //             producto.
  //   nextPage  la pagina que sigue en esa lista.
  //   detect    que pagina es esta: una proteccion, una mantencion, un
  //             ingreso, y donde esta su buscador.
  //
  // Nunca decide. Devuelve hechos; distinguir "no tiene" de "no se pudo leer"
  // es una regla de negocio y vive en el ERP. No lee ni escribe cookies,
  // campos de clave ni almacenamiento.
  //
  // Los textos con tilde van con escapes: este archivo viaja como asset y se
  // inyecta como texto.

  const VERSION = '1.4.0';
  // Cuanto se pide a la conexion de una tienda: con la frase tal cual, los
  // primeros; con una palabra sola, la lista entera.
  const API_OFFERS = 20;
  const MAX_API_OFFERS = 100;
  // Una pagina de resultados se lee mas entera que una conexion: el ERP la
  // compara despues con lo pedido, y lo que calza puede ir al final.
  const MAX_PAGE_OFFERS = 200;
  const FETCH_TIMEOUT_MS = 9000;
  const HIDDEN_TAGS = new Set(['SCRIPT', 'STYLE', 'NOSCRIPT', 'TEMPLATE']);

  function entity(code) {
    if (!Number.isInteger(code) || code < 32 || code > 0x10ffff) return ' ';
    try {
      return String.fromCodePoint(code);
    } catch (_) {
      return ' ';
    }
  }

  function clean(value, max) {
    const text = String(value == null ? '' : value)
      .replace(/<[^>]*>/g, ' ')
      .replace(/&nbsp;/gi, ' ')
      .replace(/&amp;/gi, '&')
      .replace(/&quot;/gi, '"')
      .replace(/&#(\d{1,6});/g, (_, code) => entity(Number(code)))
      .replace(/&#x([0-9a-f]{1,6});/gi, (_, code) => entity(parseInt(code, 16)))
      .replace(/[\u0000-\u001f\u007f]/g, ' ')
      .replace(/\s+/g, ' ')
      .trim();
    return max && text.length > max ? text.slice(0, max) : text;
  }

  function norm(value) {
    return String(value || '')
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .toLowerCase()
      .replace(/\s+/g, ' ')
      .trim();
  }

  function textOf(node) {
    if (!node) return '';
    const doc = node.ownerDocument || document;
    let walker;
    try {
      walker = doc.createTreeWalker(node, NodeFilter.SHOW_TEXT, {
        acceptNode(candidate) {
          let parent = candidate.parentElement;
          while (parent && parent !== node.parentElement) {
            if (HIDDEN_TAGS.has(parent.tagName)) return NodeFilter.FILTER_REJECT;
            parent = parent.parentElement;
          }
          return NodeFilter.FILTER_ACCEPT;
        },
      });
    } catch (_) {
      return clean(node.textContent);
    }
    const parts = [];
    let current = walker.nextNode();
    while (current) {
      const value = String(current.nodeValue || '').replace(/\s+/g, ' ').trim();
      if (value) parts.push(value);
      current = walker.nextNode();
    }
    return parts.join(' ');
  }

  function visible(node) {
    if (!node || !node.getClientRects) return false;
    if (node.getClientRects().length === 0) return false;
    let style;
    try {
      style = (node.ownerDocument.defaultView || window).getComputedStyle(node);
    } catch (_) {
      return true;
    }
    if (style.display === 'none') return false;
    return style.visibility !== 'hidden' || stillHidden();
  }

  // Un tema puede esconder la pagina entera hasta que termina de cargar, y en
  // una ventana que nadie mira puede tardar mucho en mostrarla. Mientras dure,
  // "visibility" no dice nada de un control en particular. Medido el
  // 2026-12-14: un portal con el formulario de ingreso en su portada se leia
  // como si no lo tuviera, y la clave guardada no se llegaba a usar.
  function stillHidden() {
    const body = document.body;
    if (!body) return false;
    let hidden = false;
    for (const block of body.children) {
      if (HIDDEN_TAGS.has(block.tagName) || block.getClientRects().length === 0) continue;
      // La cortina misma, con o sin su "Cargando...", no es la pagina.
      if (String(block.textContent || '').trim().length < 60) continue;
      if (window.getComputedStyle(block).visibility !== 'hidden') return false;
      hidden = true;
    }
    return hidden;
  }

  // Un precio chileno: $12.990, $ 12.990, CLP 12.990, 12.990 CLP. El punto
  // agrupa miles. Una cifra suelta no es un precio, salvo que el impuesto
  // este escrito a su lado: un mayorista muestra "2.250+ IVA", sin signo.
  const PRICE = /(?:\$|CLP)\s*([0-9]{1,3}(?:[.,][0-9]{3})+|[0-9]{3,8})(?![0-9])|([0-9]{1,3}(?:\.[0-9]{3})+)\s*CLP|(?:^|[^0-9a-z.,\/-])([0-9]{1,3}(?:\.[0-9]{3})+|[0-9]{3,8})\s*(?:\+\s*IVA|m[a\u00e1]s\s+IVA|\(?IVA\s+incl)/i;
  const PRICE_SIGN = /\$|CLP/i;
  const PRICE_TAX = /\bIVA\b/i;

  function priceIn(text) {
    const match = PRICE.exec(String(text || ''));
    if (!match) return null;
    const digits = String(match[1] || match[2] || match[3]).replace(/[.,]/g, '');
    const amount = Number(digits);
    return Number.isFinite(amount) && amount > 0 && amount < 1e9 ? amount : null;
  }

  function priceNoteIn(text) {
    const value = norm(text);
    if (/\+\s*iva|mas iva|sin iva/.test(value)) return '+ IVA';
    if (/iva incl|con iva|c\/iva/.test(value)) return 'IVA incluido';
    if (/\bneto\b/.test(value)) return 'neto';
    return null;
  }

  const OUT_OF_STOCK = /agotado|sin stock|sin existencia|no disponible|fuera de stock|out of stock|sold out|sin unidades/;
  const STOCK_QUANTITY = /(\d{1,6})\s*(?:unidades?\s+)?(?:disponibles?|en stock|unidades?|in stock|available)\b|\bstock\s*:?\s*(\d{1,6})\b/;
  const IN_STOCK = /en stock|disponible|hay stock|in stock|entrega inmediata|stock disponible/;
  const STOCK_WORD = /stock|disponib|agotad|existencia|unidades/;

  // Lo que un texto dice del stock. La cantidad solo si esta escrita junto a
  // esas palabras: un numero suelto no es stock.
  function stockIn(text) {
    const value = norm(text);
    if (!value) return { inStock: null, quantity: null };
    if (OUT_OF_STOCK.test(value)) return { inStock: false, quantity: null };
    const quantity = STOCK_QUANTITY.exec(value);
    if (quantity) {
      const units = Number(quantity[1] || quantity[2]);
      if (Number.isSafeInteger(units)) return { inStock: units > 0, quantity: units };
    }
    if (IN_STOCK.test(value)) return { inStock: true, quantity: null };
    return { inStock: null, quantity: null };
  }

  function absoluteUrl(value) {
    if (!value) return null;
    try {
      const url = new URL(String(value), location.href);
      if (url.protocol !== 'https:' && url.protocol !== 'http:') return null;
      url.hash = '';
      const text = url.toString();
      return text.length <= 300 ? text : null;
    } catch (_) {
      return null;
    }
  }

  function offer(fields) {
    const name = clean(fields.name, 140);
    if (!name) return null;
    const sku = clean(fields.sku, 64);
    const price = typeof fields.price === 'number' && Number.isFinite(fields.price) &&
      fields.price >= 0 && fields.price < 1e9
      ? Math.round(fields.price * 100) / 100
      : null;
    const quantity = typeof fields.quantity === 'number' &&
      Number.isSafeInteger(fields.quantity) && fields.quantity >= 0 && fields.quantity < 1e6
      ? fields.quantity
      : null;
    return {
      name,
      sku: sku && !/[<>]/.test(sku) ? sku : null,
      price,
      currency: /^[A-Z]{3}$/.test(String(fields.currency || '')) ? fields.currency : null,
      inStock: typeof fields.inStock === 'boolean' ? fields.inStock : null,
      quantity,
      url: absoluteUrl(fields.url),
      brand: clean(fields.brand, 60) || null,
      priceNote: clean(fields.priceNote, 40) || null,
      stockText: clean(fields.stockText, 80) || null,
    };
  }

  // ---------------------------------------------------------------- detect

  const SEARCH_NAMES = [
    'q', 's', 'search', 'query', 'buscar', 'busqueda', 'txtbuscar', 'keyword',
    'keywords', 'term', 'search_query', 'searchterm', 'texto', 'palabra', 'k',
    'ft', 'criterio',
  ];

  function searchForm() {
    const candidates = [];
    for (const form of document.querySelectorAll('form')) {
      if (form.querySelector('input[type="password"]')) continue;
      const fields = [...form.querySelectorAll('input')].filter((field) =>
        !field.disabled && ['search', 'text', ''].includes((field.type || '').toLowerCase()));
      const field = fields.find((candidate) => candidate.type === 'search') ||
        fields.find((candidate) => SEARCH_NAMES.includes(norm(candidate.name))) ||
        (form.getAttribute('role') === 'search' ? fields[0] : null) ||
        (/search|buscar|busqueda/.test(norm(`${form.className} ${form.id} ${form.getAttribute('action') || ''}`))
          ? fields[0]
          : null);
      if (!field || !field.name) continue;
      const method = (form.getAttribute('method') || 'get').toLowerCase();
      if (method !== 'get') continue;
      const action = absoluteUrl(form.getAttribute('action') || location.href);
      if (!action) continue;
      let sameSite = false;
      try {
        sameSite = new URL(action).hostname.replace(/^www\./, '') ===
          location.hostname.replace(/^www\./, '');
      } catch (_) {
        sameSite = false;
      }
      if (!sameSite) continue;
      const extra = {};
      for (const hidden of form.querySelectorAll('input[type="hidden"]')) {
        // Solo parametros de navegacion: nunca un token ni un campo de sesion.
        if (!hidden.name || /token|nonce|csrf|session|auth|key/i.test(hidden.name)) continue;
        if (String(hidden.value || '').length > 60) continue;
        extra[hidden.name] = String(hidden.value || '');
      }
      candidates.push({
        action,
        param: field.name,
        extra,
        score: (field.type === 'search' ? 2 : 0) + (visible(field) ? 1 : 0),
      });
    }
    candidates.sort((left, right) => right.score - left.score);
    const best = candidates[0];
    // Odoo: el buscador de la portada (/website/search) busca en todo el
    // sitio y devuelve paginas ademas de productos. El de la tienda es
    // /shop?search=, que solo trae productos y dice cuando no hay ninguno.
    const shop = odooShopSearch(best ? best.action : null);
    if (shop) return shop;
    return best ? { action: best.action, param: best.param, extra: best.extra } : null;
  }

  function odooShopSearch(action) {
    const generator = norm(
      [...document.querySelectorAll('meta[name="generator"]')]
        .map((meta) => meta.getAttribute('content') || '').join(' '),
    );
    const root = document.documentElement;
    const shopPaths = [];
    for (const link of document.querySelectorAll('a[href]')) {
      try {
        const url = new URL(link.getAttribute('href') || '', location.href);
        if (url.hostname === location.hostname) shopPaths.push(url.pathname);
      } catch (_) {
        // Un enlace que no es una direccion no cuenta.
      }
      if (shopPaths.length >= 400) break;
    }
    return odooShopChoice({
      isOdoo: /odoo/.test(generator) || (!!root && root.hasAttribute('data-website-id')),
      action,
      paths: shopPaths,
      base: String(location.href),
    });
  }

  // La decision, sin pagina: que buscador usar en una tienda Odoo.
  function odooShopChoice(facts) {
    if (!facts || !facts.isOdoo) return null;
    let siteWide = facts.action === null || facts.action === undefined;
    if (!siteWide) {
      try {
        siteWide = /^\/website\/search\/?$/.test(new URL(facts.action, facts.base).pathname);
      } catch (_) {
        siteWide = false;
      }
    }
    if (!siteWide) return null;
    const hasShop = Array.isArray(facts.paths) &&
      facts.paths.some((path) => /^\/shop(\/|$)/.test(String(path)));
    if (!hasShop) return null;
    try {
      return { action: new URL('/shop', facts.base).toString(), param: 'search', extra: {} };
    } catch (_) {
      return null;
    }
  }

  function platformHints() {
    const hints = [];
    const html = document.documentElement ? document.documentElement.outerHTML.slice(0, 200000) : '';
    const generator = norm(
      [...document.querySelectorAll('meta[name="generator"]')]
        .map((meta) => meta.getAttribute('content') || '').join(' '),
    );
    if (/woocommerce/.test(generator) || /wp-content\/plugins\/woocommerce|wc-ajax=|woocommerce-/.test(html)) {
      hints.push('woocommerce_store_api');
    }
    if (window.Shopify || /cdn\.shopify\.com|shopify-section/.test(html)) {
      hints.push('shopify_storefront');
    }
    if (window.vtex || window.vtexjs || /vteximg|vtexassets|io\.vtex/.test(html)) {
      hints.push('vtex_catalog');
    }
    if (window.prestashop || /prestashop/.test(generator) || /\/modules\/ps_|id="js-product-list"/.test(html)) {
      hints.push('prestashop_search');
    }
    return hints;
  }

  function loginForm() {
    for (const field of document.querySelectorAll('input[type="password"]')) {
      if (!field.disabled && visible(field)) return true;
    }
    return false;
  }

  // ------------------------------------------------- la sesion de la cuenta
  //
  // Donde el taller compra con cuenta, el precio que importa es el de la
  // cuenta. Una tienda leida sin esa sesion muestra el precio publico, y eso
  // hay que decirlo: aqui se mira lo que la pagina misma dice de la sesion.

  const LOGOUT_PATH = /logout|log-out|cerrar-sesion|cerrarsesion|signout|sign-out|mylogout/;
  const LOGOUT_TEXT = /^(cerrar sesion|cerrar la sesion|salir|logout|log out|sign out|desconectar|desconectarse)$/;
  const LOGIN_PATH = /\/web\/login|\/login|iniciar-sesion|inicio-sesion|iniciarsesion|\/signin|\/sign-in|controller=authentication|\/autenticacion/;
  const LOGIN_TEXT = /^(iniciar sesion|inicia sesion|ingresar|ingresa|acceder|accede|entrar|identificarse|identificate|login|log in|sign in|acceso clientes|acceso mayoristas)$/;
  const ACCOUNT_PATH = /\/my-account|\/mi-cuenta|\/micuenta|\/account\/?$|\/cuenta\/?$|\/customer\/account/;

  function sessionFacts() {
    const root = document.documentElement;
    const body = document.body;
    const odoo = root ? root.getAttribute('data-logged') : null;
    let prestashop = null;
    try {
      const customer = window.prestashop && window.prestashop.customer;
      if (customer && typeof customer.is_logged === 'boolean') prestashop = customer.is_logged;
    } catch (_) {
      prestashop = null;
    }
    let shopify = null;
    try {
      if (window.Shopify) shopify = !!(window.__st && window.__st.cid);
    } catch (_) {
      shopify = null;
    }
    let hasLogoutLink = false;
    let loginLink = null;
    let accountLink = null;
    let seen = 0;
    for (const link of document.querySelectorAll('a[href]')) {
      seen += 1;
      if (seen > 800) break;
      let url;
      try {
        url = new URL(link.getAttribute('href') || '', location.href);
      } catch (_) {
        continue;
      }
      if (url.hostname !== location.hostname) continue;
      const path = norm(`${url.pathname}${url.search}`);
      const text = norm(link.textContent).slice(0, 40);
      if (LOGOUT_PATH.test(path) || LOGOUT_TEXT.test(text)) {
        hasLogoutLink = true;
      } else if (url.protocol === 'https:') {
        url.hash = '';
        if (!loginLink && (LOGIN_PATH.test(path) || LOGIN_TEXT.test(text))) {
          loginLink = url.toString();
        } else if (!accountLink && ACCOUNT_PATH.test(path)) {
          accountLink = url.toString();
        }
      }
    }
    const platforms = platformHints();
    const generator = norm(
      [...document.querySelectorAll('meta[name="generator"]')]
        .map((meta) => meta.getAttribute('content') || '').join(' '),
    );
    return {
      odooLogged: odoo === 'true' ? true : odoo === 'false' ? false : null,
      isOdoo: /odoo/.test(generator) || (!!root && root.hasAttribute('data-website-id')),
      wordpressLoggedIn: !!body && body.classList.contains('logged-in'),
      isWooCommerce: platforms.includes('woocommerce_store_api'),
      prestashopLogged: prestashop,
      isPrestaShop: platforms.includes('prestashop_search'),
      shopifyCustomer: shopify,
      isShopify: platforms.includes('shopify_storefront'),
      hasLogoutLink,
      loginLink,
      accountLink,
      hasLoginForm: loginForm(),
      base: String(location.href),
    };
  }

  // La decision, sin pagina. Lo que la plataforma dice de la sesion manda
  // sobre los enlaces: un enlace "Mi cuenta" esta con y sin sesion.
  function sessionChoice(facts) {
    if (!facts) return null;
    if (
      facts.odooLogged === true || facts.prestashopLogged === true ||
      facts.shopifyCustomer === true || facts.wordpressLoggedIn === true
    ) {
      return 'signed_in';
    }
    if (
      facts.odooLogged === false || facts.prestashopLogged === false ||
      facts.shopifyCustomer === false || facts.isWooCommerce === true
    ) {
      return 'signed_out';
    }
    if (facts.hasLogoutLink === true) return 'signed_in';
    // Un portal cuya portada es el ingreso no enlaza ninguno: lo tiene puesto.
    if (facts.loginLink || facts.hasLoginForm === true) return 'signed_out';
    return null;
  }

  // La portada de algunos portales es el ingreso, con sesion y sin ella: que
  // traiga el formulario no prueba que no haya una. Lo dice su pagina de
  // resultados. Entrar de nuevo en cada lectura es lento y gasta la clave
  // (medido el 2026-12-14: 18 ingresos en cinco minutos a un mismo portal).
  function sessionIsGuess(facts) {
    return sessionChoice(facts) === 'signed_out' &&
      sessionChoice({ ...facts, hasLoginForm: false }) === null;
  }

  // Donde se inicia sesion en este sitio: su propio enlace, o la direccion
  // conocida de la plataforma. Siempre en el mismo sitio y por HTTPS.
  function loginUrlChoice(facts) {
    if (!facts) return null;
    const known = (path) => {
      try {
        const url = new URL(path, facts.base);
        return url.protocol === 'https:' ? url.toString() : null;
      } catch (_) {
        return null;
      }
    };
    if (facts.loginLink) return facts.loginLink;
    if (facts.isOdoo) return known('/web/login');
    if (facts.accountLink) return facts.accountLink;
    if (facts.isShopify) return known('/account/login');
    if (facts.isPrestaShop) return known('/index.php?controller=authentication');
    // La pagina misma es el ingreso (Comercial Ciclo, 2026-12-14).
    if (facts.hasLoginForm === true) return known('');
    return null;
  }

  // Un portal que en vez de resultados muestra "no esta autenticado" contesto
  // pidiendo la sesion, aunque esa pagina no traiga el formulario.
  const ASKS_TO_SIGN_IN = /no (?:esta|se encuentra) (?:autenticad|identificad|registrad|logead)|(?:debe|debes|necesita|necesitas|tiene que|favor(?: de)?) (?:re-?ingresar|iniciar (?:su |tu |la )?sesion|identificarse|autenticarse|loguearse|logearse)|(?:su |tu |la )?sesion (?:ha |a )?(?:expir|caduc|vencid|terminad|finalizad)|inicie (?:su )?sesion para|must (?:be logged|log|sign) in|session (?:has )?expired/;

  function asksToSignIn(text) {
    const value = norm(String(text || ''));
    return value.length < 6000 && ASKS_TO_SIGN_IN.test(value);
  }

  // La muestra de una pagina que no se entendio: su armazon, para arreglar el
  // lector de un portal que solo se ve con la clave del taller. Sin valores,
  // sin guiones, con los correos tapados y los textos cortados.
  const SAMPLE_SKIP = new Set([
    'SCRIPT', 'STYLE', 'NOSCRIPT', 'TEMPLATE', 'SVG', 'IFRAME', 'HEADER',
    'FOOTER', 'NAV', 'INPUT', 'TEXTAREA', 'SELECT', 'LINK', 'META',
  ]);
  const SAMPLE_CHARS = 9000;
  const SAMPLE_CHILDREN = 8;

  function sampleText(value) {
    return clean(String(value || '').replace(/[^\s@<>]+@[^\s@<>]+/g, '(correo)'), 60) || '';
  }

  // Donde estan los precios, si hay: lo demas de la pagina no ayuda.
  function sampleRoot() {
    const body = document.body;
    if (!body) return null;
    const walker = document.createTreeWalker(body, NodeFilter.SHOW_TEXT);
    let first = null;
    let last = null;
    let node = walker.nextNode();
    for (let seen = 0; node && seen < 20000; seen += 1) {
      if (priceIn(node.nodeValue) !== null) {
        if (!first) first = node;
        last = node;
      }
      node = walker.nextNode();
    }
    if (first && last && first !== last) {
      const range = document.createRange();
      range.setStart(first, 0);
      range.setEnd(last, 0);
      const common = range.commonAncestorContainer;
      const element = common.nodeType === 1 ? common : common.parentElement;
      if (element) return element;
    }
    return document.querySelector('main, [role="main"], #main, #content, #contenido') || body;
  }

  function samplePage() {
    const root = sampleRoot();
    const parts = [];
    let left = SAMPLE_CHARS;
    const add = (text) => {
      if (left <= 0 || !text) return;
      parts.push(text.slice(0, left));
      left -= text.length;
    };
    const walk = (node, depth) => {
      if (left <= 0 || depth > 16) return;
      if (node.nodeType === 3) {
        add(sampleText(node.nodeValue));
        return;
      }
      if (node.nodeType !== 1 || SAMPLE_SKIP.has(node.tagName.toUpperCase())) return;
      const tag = node.tagName.toLowerCase();
      const classes = String(node.getAttribute('class') || '').trim().split(/\s+/)
        .filter(Boolean).slice(0, 4).map((name) => `.${name}`).join('');
      let link = '';
      if (tag === 'a') {
        const url = absoluteUrl(node.getAttribute('href'));
        if (url) link = ` ${new URL(url).pathname.slice(0, 60)}`;
      }
      add(`<${tag}${node.id ? `#${node.id}` : ''}${classes}${link}>`);
      let elements = 0;
      for (const child of node.childNodes) {
        if (child.nodeType === 1) {
          elements += 1;
          if (elements > SAMPLE_CHILDREN) continue;
        }
        walk(child, depth + 1);
      }
      if (elements > SAMPLE_CHILDREN) add(`(+${elements - SAMPLE_CHILDREN})`);
      add('</>');
    };
    if (root) walk(root, 0);
    return {
      version: VERSION,
      path: String(location.pathname).slice(0, 200),
      title: clean(document.title, 120),
      revealed: !stillHidden(),
      tables: document.querySelectorAll('table').length,
      forms: document.querySelectorAll('form').length,
      // Que campos pide la pagina y si se ven, nunca lo que tengan escrito: un
      // ingreso que el lector no reconoce se arregla sabiendo esto.
      fields: [...document.querySelectorAll('input, select, textarea')]
        .filter((field) => field.type !== 'hidden')
        .slice(0, 12)
        .map((field) => [
          field.type || field.tagName.toLowerCase(),
          clean(field.name || field.id, 40),
          visible(field) ? null : '(no se ve)',
        ].filter(Boolean).join(' ')),
      textLength: document.body ? textOf(document.body).length : 0,
      html: parts.join(''),
    };
  }

  function detect() {
    const title = document.title || '';
    const body = document.body;
    const bodyText = body ? textOf(body).slice(0, 6000) : '';
    const head = norm(`${title} ${bodyText.slice(0, 1500)}`);
    // Una pagina de proteccion es casi vacia: su titulo o su unico texto lo
    // dice. Un formulario con verificacion dentro de una pagina normal no lo es.
    const sparse = bodyText.length < 2000;
    const challenge = (sparse &&
      /just a moment|un momento|attention required|verifying you are human|verificando que eres humano|checking your browser|comprobando su navegador/.test(head)) ||
      (sparse && !!document.querySelector(
        '#challenge-form, #challenge-running, #cf-challenge-running, .cf-browser-verification, iframe[src*="challenges.cloudflare.com"], [id^="cf-chl"]',
      ));
    const facts = sessionFacts();
    const maintenance = (!!body && /maintenance/i.test(`${body.id} ${body.className}`)) ||
      (bodyText.length < 1500 &&
        /en mantenimiento|en mantencion|modo mantenimiento|sitio en construccion|volveremos pronto|under maintenance|estamos trabajando/.test(head));
    return {
      version: VERSION,
      url: String(location.href),
      title: clean(title, 120),
      challenge,
      maintenance,
      hasLoginForm: loginForm(),
      platforms: platformHints(),
      search: searchForm(),
      session: sessionChoice(facts),
      sessionIsGuess: sessionIsGuess(facts),
      loginUrl: loginUrlChoice(facts),
      revealed: !stillHidden(),
      textLength: bodyText.length,
    };
  }

  // --------------------------------------------------------------- readApi

  function record(value) {
    return value !== null && typeof value === 'object' && !Array.isArray(value) ? value : null;
  }

  function wooOffers(value) {
    if (!Array.isArray(value)) return null;
    const offers = [];
    for (const raw of value) {
      const product = record(raw);
      if (!product) continue;
      const prices = record(product.prices);
      const minor = prices && Number.isInteger(prices.currency_minor_unit)
        ? Math.min(Math.max(prices.currency_minor_unit, 0), 4)
        : 0;
      const rawPrice = prices ? Number(prices.price) : NaN;
      const availability = record(product.stock_availability);
      const low = product.low_stock_remaining;
      const stock = stockIn(availability ? availability.text : '');
      const item = offer({
        name: product.name,
        sku: product.sku,
        price: Number.isFinite(rawPrice) ? rawPrice / Math.pow(10, minor) : null,
        currency: prices ? prices.currency_code : null,
        inStock: typeof product.is_in_stock === 'boolean' ? product.is_in_stock : stock.inStock,
        quantity: typeof low === 'number' ? low : stock.quantity,
        url: product.permalink,
        // El precio como lo escribe la tienda: un mayorista pone "(+ IVA)" al
        // lado (medido el 2026-12-13). Sin eso, el precio viaja sin su base.
        priceNote: priceNoteIn(String(product.price_html || '').replace(/<[^>]*>/g, ' ')),
      });
      if (item) offers.push(item);
      if (offers.length >= MAX_API_OFFERS) break;
    }
    return offers;
  }

  function shopifyOffers(value) {
    const root = record(value);
    const resources = root ? record(root.resources) : null;
    const results = resources ? record(resources.results) : null;
    const products = results ? results.products : null;
    if (!Array.isArray(products)) return null;
    const offers = [];
    for (const raw of products) {
      const product = record(raw);
      if (!product) continue;
      const price = Number(product.price);
      const item = offer({
        name: product.title,
        price: Number.isFinite(price) ? price : null,
        inStock: typeof product.available === 'boolean' ? product.available : null,
        url: product.url,
        brand: product.vendor,
      });
      if (item) offers.push(item);
      if (offers.length >= MAX_API_OFFERS) break;
    }
    return offers;
  }

  function vtexOffers(value) {
    if (!Array.isArray(value)) return null;
    const offers = [];
    for (const raw of value) {
      const product = record(raw);
      if (!product || typeof product.productName !== 'string') continue;
      const sku = Array.isArray(product.items) ? record(product.items[0]) : null;
      const seller = sku && Array.isArray(sku.sellers) ? record(sku.sellers[0]) : null;
      const commercial = seller ? record(seller.commertialOffer) : null;
      const available = commercial ? commercial.AvailableQuantity : null;
      const references = sku && Array.isArray(sku.referenceId) ? sku.referenceId : [];
      const reference = record(references[0]);
      const item = offer({
        name: product.productName,
        sku: reference ? reference.Value : sku ? sku.itemId : null,
        price: commercial && typeof commercial.Price === 'number' ? commercial.Price : null,
        inStock: commercial && typeof commercial.IsAvailable === 'boolean'
          ? commercial.IsAvailable
          : typeof available === 'number' ? available > 0 : null,
        // 99999 es el stock "infinito" de VTEX: disponible, sin cantidad.
        quantity: typeof available === 'number' && available < 9999 ? available : null,
        url: product.link,
        brand: product.brand,
      });
      if (item) offers.push(item);
      if (offers.length >= MAX_API_OFFERS) break;
    }
    return offers;
  }

  function prestaShopOffers(value) {
    const root = record(value);
    const products = root ? root.products : null;
    if (!Array.isArray(products)) return null;
    const offers = [];
    for (const raw of products) {
      const product = record(raw);
      if (!product) continue;
      const amount = Number(product.price_amount);
      const availability = typeof product.availability === 'string' ? product.availability : null;
      const quantity = typeof product.quantity === 'number' ? product.quantity : null;
      // Un mayorista en modo catalogo deja vacio el boton de comprar en todo:
      // eso no es "sin stock".
      const canBeAdded = typeof product.add_to_cart_url === 'string' &&
        product.add_to_cart_url.trim().length > 0;
      const item = offer({
        name: product.name,
        sku: product.reference,
        price: Number.isFinite(amount) && product.price_amount !== null && product.price_amount !== ''
          ? amount
          : null,
        inStock: availability === 'unavailable'
          ? false
          : availability === 'available' || availability === 'last_remaining_items'
            ? true
            : quantity !== null ? quantity > 0 : canBeAdded ? true : null,
        quantity,
        url: product.canonical_url || product.link || product.url,
        brand: product.manufacturer_name,
        stockText: product.availability_message,
      });
      if (item) offers.push(item);
      if (offers.length >= MAX_API_OFFERS) break;
    }
    return offers;
  }

  const API = {
    woocommerce_store_api: {
      path: (query, most, byCode) => `/wp-json/wc/store/v1/products?${byCode ? 'sku' : 'search'}=${encodeURIComponent(query)}&per_page=${most}`,
      parse: wooOffers,
    },
    shopify_storefront: {
      path: (query) => `/search/suggest.json?q=${encodeURIComponent(query)}&resources%5Btype%5D=product&resources%5Blimit%5D=10`,
      parse: shopifyOffers,
    },
    vtex_catalog: {
      // VTEX corta en 50.
      path: (query, most) => `/api/catalog_system/pub/products/search?ft=${encodeURIComponent(query)}&_from=0&_to=${Math.min(most, 50) - 1}`,
      parse: vtexOffers,
    },
    prestashop_search: {
      path: (query, most) => `/index.php?controller=search&s=${encodeURIComponent(query)}&ajax=1&resultsPerPage=${most}`,
      parse: prestaShopOffers,
    },
  };

  // La conexion de la plataforma, pedida desde la pagina: viaja con la sesion
  // y la proteccion que la pagina ya paso. `outcome`:
  //   read    contesto con la forma de esa plataforma (con o sin productos)
  //   absent  esa plataforma no es la de esta tienda
  //   login   pide iniciar sesion
  //   failed  no contesto o contesto algo ilegible
  // Con `byCode`, lo buscado es el codigo exacto de un producto.
  async function readApi(kind, query, most, byCode) {
    const api = API[kind];
    const wanted = clean(query, 120);
    const count = Number.isInteger(most)
      ? Math.min(Math.max(most, 1), MAX_API_OFFERS)
      : API_OFFERS;
    if (!api || wanted.length < 2) return { outcome: 'absent', kind, offers: [] };
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), FETCH_TIMEOUT_MS);
    try {
      const response = await fetch(api.path(wanted, count, byCode === true), {
        method: 'GET',
        credentials: 'include',
        // Sin cache: "revisa ahora" no contesta con una respuesta guardada,
        // y la misma direccion contesta otro precio segun la sesion.
        cache: 'no-store',
        headers: { accept: 'application/json, text/plain;q=0.9, */*;q=0.1' },
        signal: controller.signal,
      });
      if (response.status === 401 || response.status === 403) {
        // Una ruta que esta tienda no tiene tambien contesta 403: solo es un
        // ingreso si lo que vuelve es un formulario de clave.
        const refused = await response.text().catch(() => '');
        return {
          outcome: /<input[^>]+type\s*=\s*["']?password/i.test(refused.slice(0, 200000))
            ? 'login'
            : 'absent',
          kind,
          offers: [],
          httpStatus: response.status,
        };
      }
      if (response.status >= 500) {
        return { outcome: 'failed', kind, offers: [], httpStatus: response.status };
      }
      if (response.status !== 200) {
        return { outcome: 'absent', kind, offers: [], httpStatus: response.status };
      }
      const body = await response.text();
      if (body.length > 3000000) return { outcome: 'failed', kind, offers: [] };
      if (!/^\s*[\[{]/.test(body)) {
        return {
          outcome: /<input[^>]+type\s*=\s*["']?password/i.test(body.slice(0, 200000)) &&
            /login|ingres|iniciar|acceso|signin/i.test(String(response.url || ''))
            ? 'login'
            : 'absent',
          kind,
          offers: [],
        };
      }
      let value;
      try {
        value = JSON.parse(body);
      } catch (_) {
        return { outcome: 'failed', kind, offers: [] };
      }
      const offers = api.parse(value);
      // Datos que no tienen la forma de esa plataforma: no es esa plataforma.
      if (offers === null) return { outcome: 'absent', kind, offers: [] };
      return { outcome: 'read', kind, offers };
    } catch (_) {
      return { outcome: 'failed', kind, offers: [] };
    } finally {
      clearTimeout(timer);
    }
  }

  // -------------------------------------------------------------- readPage

  function ldTypes(node) {
    const type = node['@type'];
    return Array.isArray(type) ? type.map(String) : type ? [String(type)] : [];
  }

  function ldProduct(node) {
    let offers = node.offers;
    if (Array.isArray(offers)) offers = offers[0];
    const data = record(offers) || {};
    const rawPrice = data.price != null ? data.price : data.lowPrice;
    const price = Number(String(rawPrice == null ? '' : rawPrice).replace(',', '.'));
    const availability = String(data.availability || '');
    const brand = record(node.brand) ? node.brand.name : node.brand;
    return offer({
      name: node.name,
      sku: node.sku || node.mpn,
      price: rawPrice != null && rawPrice !== '' && Number.isFinite(price) ? price : null,
      currency: data.priceCurrency,
      inStock: /OutOfStock|SoldOut|Discontinued/i.test(availability)
        ? false
        : /InStock|LimitedAvailability|OnlineOnly|InStoreOnly/i.test(availability) ? true : null,
      url: node.url || data.url,
      brand,
    });
  }

  // La ficha que la tienda publica para Google: es dato, no texto de pantalla.
  function ldOffers() {
    const offers = [];
    const seen = new Set();
    const walk = (node, depth) => {
      if (depth > 6 || node == null) return;
      if (Array.isArray(node)) {
        for (const entry of node) walk(entry, depth + 1);
        return;
      }
      if (typeof node !== 'object') return;
      if (ldTypes(node).includes('Product') && node.name) {
        const item = ldProduct(node);
        if (item && (item.price !== null || item.inStock !== null)) {
          const key = `${norm(item.name)}|${item.url || ''}`;
          if (!seen.has(key)) {
            seen.add(key);
            offers.push(item);
          }
        }
      }
      for (const key of ['@graph', 'itemListElement', 'item', 'mainEntity', 'hasVariant']) {
        if (node[key] != null) walk(node[key], depth + 1);
      }
    };
    for (const script of document.querySelectorAll('script[type="application/ld+json"]')) {
      let data;
      try {
        data = JSON.parse(script.textContent || '');
      } catch (_) {
        continue;
      }
      walk(data, 0);
      if (offers.length >= MAX_PAGE_OFFERS) break;
    }
    return offers.slice(0, MAX_PAGE_OFFERS);
  }

  const TABLE_ROLES = {
    name: ['descripcion', 'producto', 'nombre', 'articulo', 'detalle', 'glosa', 'item'],
    code: ['codigo', 'cod', 'sku', 'referencia', 'ref', 'modelo', 'nro parte', 'n parte'],
    price: ['precio', 'valor', 'neto', 'unitario', 'p unit'],
    stock: ['stock', 'disponible', 'disponibilidad', 'existencia', 'saldo', 'cantidad'],
    brand: ['marca'],
  };

  function headerOf(cell) {
    return norm(textOf(cell)).replace(/[^a-z0-9 ]/g, ' ').replace(/\s+/g, ' ').trim();
  }

  // Una tabla de resultados reconocida por sus encabezados. Sin columna de
  // nombre y otra de precio, stock o codigo, es una tabla de maqueta.
  function tableOffers() {
    const offers = [];
    for (const table of document.querySelectorAll('table')) {
      let headerCells = [...table.querySelectorAll('thead th, thead td')];
      let headerRow = null;
      if (!headerCells.length) {
        headerRow = table.querySelector('tr');
        headerCells = headerRow ? [...headerRow.children] : [];
      }
      const headers = headerCells.map(headerOf);
      if (headers.length < 2) continue;
      const indexOf = (role) => headers.findIndex((header) => header.length <= 30 &&
        TABLE_ROLES[role].some((word) => header === word || header.split(' ').includes(word)));
      const nameIndex = indexOf('name');
      const priceIndex = indexOf('price');
      const stockIndex = indexOf('stock');
      const codeIndex = indexOf('code');
      if (nameIndex < 0 || (priceIndex < 0 && stockIndex < 0 && codeIndex < 0)) continue;
      const brandIndex = indexOf('brand');
      const note = priceIndex >= 0 ? priceNoteIn(headers[priceIndex]) : null;
      for (const row of table.querySelectorAll('tr')) {
        if (row === headerRow || row.closest('thead')) continue;
        const cells = [...row.children].filter((cell) =>
          cell.tagName === 'TD' || cell.tagName === 'TH');
        if (cells.length <= nameIndex) continue;
        const name = textOf(cells[nameIndex]);
        if (!name || headerOf(cells[nameIndex]) === headers[nameIndex]) continue;
        const priceText = priceIndex >= 0 && cells[priceIndex] ? textOf(cells[priceIndex]) : '';
        const digits = priceText.replace(/[^0-9]/g, '');
        const stockText = stockIndex >= 0 && cells[stockIndex] ? textOf(cells[stockIndex]) : '';
        const plain = /^\s*(\d{1,6})\s*$/.exec(stockText);
        const stock = plain
          ? { inStock: Number(plain[1]) > 0, quantity: Number(plain[1]) }
          : stockIn(stockText);
        const link = cells[nameIndex].querySelector('a[href]') || row.querySelector('a[href]');
        const item = offer({
          name,
          sku: codeIndex >= 0 && cells[codeIndex] ? textOf(cells[codeIndex]) : null,
          price: priceIn(priceText) || (digits && digits.length <= 9 ? Number(digits) : null),
          currency: priceText.includes('$') ? 'CLP' : null,
          inStock: stock.inStock,
          quantity: stock.quantity,
          url: link ? link.getAttribute('href') : null,
          brand: brandIndex >= 0 && cells[brandIndex] ? textOf(cells[brandIndex]) : null,
          priceNote: note || priceNoteIn(priceText),
          stockText: stock.inStock === null && STOCK_WORD.test(norm(stockText)) ? stockText : null,
        });
        if (item) offers.push(item);
        if (offers.length >= MAX_PAGE_OFFERS) return offers;
      }
    }
    return offers;
  }

  function isStruck(node, card) {
    let current = node;
    while (current && current !== card.parentElement) {
      if (['DEL', 'S', 'STRIKE'].includes(current.tagName)) return true;
      const label = norm(`${current.className && current.className.baseVal != null ? current.className.baseVal : current.className} ${current.id}`);
      if (/\bold\b|regular|antes|tachado|was-price|price-old|compare|list-price|precio-normal/.test(label)) {
        return true;
      }
      try {
        const style = (current.ownerDocument.defaultView || window).getComputedStyle(current);
        if (String(style.textDecorationLine || style.textDecoration || '').includes('line-through')) {
          return true;
        }
      } catch (_) {
        // Sin estilo calculado se decide por etiqueta y clase.
      }
      current = current.parentElement;
    }
    return false;
  }

  // Un enlace a la misma pagina de resultados no es un producto: en muchas
  // tiendas el boton "agregar al carro" es un <a> que apunta a la busqueda.
  function isThisPage(url) {
    const bare = (value) => String(value || '').replace(/\/+$/, '');
    const here = String(location.href).split('#')[0];
    return bare(url) === bare(here) || bare(url) === bare(here.split('?')[0]);
  }

  // Los productos a los que enlaza un pedazo de la pagina. Con [most] se deja
  // de mirar al encontrar esa cantidad: para saber si es UNO bastan dos.
  function productLinks(node, most) {
    const hrefs = new Set();
    // Una tarjeta puede SER el enlace: el resultado entero dentro de un <a>.
    const anchors = node.matches && node.matches('a[href]')
      ? [node, ...node.querySelectorAll('a[href]')]
      : [...node.querySelectorAll('a[href]')];
    for (const link of anchors) {
      const href = link.getAttribute('href') || '';
      if (!href || href.startsWith('#') || /^(javascript|mailto|tel):/i.test(href)) continue;
      if (/add-to-cart|add_to_cart|carrito|cart|wishlist|favorit|compare|login|mi-cuenta|my-account/i.test(href)) {
        continue;
      }
      const url = absoluteUrl(href);
      if (!url || isThisPage(url)) continue;
      hrefs.add(url.split('?')[0]);
      if (most && hrefs.size >= most) break;
    }
    return hrefs;
  }

  // Los precios de una pagina, como elementos: el signo y la cifra suelen
  // venir en nodos distintos ("$ " y "53.910"), asi que se sube desde el nodo
  // del signo hasta el elemento mas chico cuyo texto ya es un precio. Sin
  // signo se parte del impuesto ("2.250+ IVA"), y solo donde no hay ninguno:
  // de un precio con signo se encargan los nodos de su signo.
  function priceElements(root) {
    const found = [];
    const seen = new Set();
    const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, {
      acceptNode(candidate) {
        let parent = candidate.parentElement;
        while (parent && parent !== root.parentElement) {
          if (HIDDEN_TAGS.has(parent.tagName)) return NodeFilter.FILTER_REJECT;
          parent = parent.parentElement;
        }
        const value = String(candidate.nodeValue || '');
        return PRICE_SIGN.test(value) || PRICE_TAX.test(value)
          ? NodeFilter.FILTER_ACCEPT
          : NodeFilter.FILTER_SKIP;
      },
    });
    let node = walker.nextNode();
    while (node && found.length < MAX_PAGE_OFFERS * 6) {
      const signed = PRICE_SIGN.test(String(node.nodeValue || ''));
      let element = node.parentElement;
      for (let hops = 0; element && hops < 3; hops++) {
        const text = textOf(element);
        if (text.length > 90) break;
        if (!signed && PRICE_SIGN.test(text)) break;
        // El ultimo precio del texto: "Antes $8.850 Ahora $6.195".
        let amount = null;
        const all = new RegExp(PRICE.source, 'gi');
        let match = all.exec(text);
        while (match) {
          const value = priceIn(match[0]);
          if (value !== null) amount = value;
          match = all.exec(text);
        }
        if (amount !== null) {
          if (!seen.has(element)) {
            seen.add(element);
            found.push({ element, amount, text });
          }
          break;
        }
        element = element.parentElement;
      }
      node = walker.nextNode();
    }
    return found;
  }

  const INLINE_TAGS = new Set([
    'SPAN', 'B', 'I', 'EM', 'STRONG', 'A', 'SMALL', 'MARK', 'U', 'SUP', 'SUB', 'FONT', 'BR',
  ]);
  const BADGE = /^(oferta|ofertas|nuevo|new|sale|destacado|agotado|envio gratis|-?\d+ ?%)$/;

  // La primera linea de texto de una tarjeta que no es un precio ni una
  // etiqueta: en una tarjeta sin titulo marcado, ese es el nombre.
  function firstLine(card) {
    for (const element of card.querySelectorAll('*')) {
      if (HIDDEN_TAGS.has(element.tagName) || element.tagName === 'BUTTON') continue;
      if ([...element.children].some((child) => !INLINE_TAGS.has(child.tagName))) continue;
      const value = textOf(element);
      if (value.length < 6 || value.length > 160) continue;
      if (PRICE.test(value) || !/[a-zA-Z]{3}/.test(value) || BADGE.test(norm(value))) continue;
      return value;
    }
    return '';
  }

  // Las tarjetas de producto: el contenedor mas grande que rodea un precio y
  // enlaza a UN solo producto. Es el ultimo recurso de esta pagina, despues de
  // la ficha para Google y de las tablas.
  function cardOffers() {
    const body = document.body;
    if (!body) return [];
    const prices = priceElements(body);
    const cards = [];
    const taken = new Set();
    for (const price of prices) {
      // El contenedor mas chico con un enlace a un producto...
      let card = price.element.closest('a[href]') || price.element;
      let links = productLinks(card, 2);
      while (links.size === 0 && card.parentElement && card.parentElement !== body) {
        card = card.parentElement;
        links = productLinks(card, 2);
      }
      if (links.size !== 1) continue;
      // ...y de ahi hacia arriba mientras siga siendo un solo producto.
      while (card.parentElement && card.parentElement !== body) {
        const parent = card.parentElement;
        if (productLinks(parent, 2).size !== 1) break;
        if (textOf(parent).length > 900) break;
        card = parent;
      }
      if (taken.has(card)) continue;
      taken.add(card);
      cards.push(card);
      if (cards.length >= MAX_PAGE_OFFERS * 2) break;
    }
    const offers = [];
    // La misma pagina suele traer sus productos dos veces, en grilla y en
    // lista, con una de las dos escondida.
    const listed = new Set();
    for (const card of cards) {
      const cardText = textOf(card);
      if (cardText.length > 900) continue;
      const heading = card.querySelector(
        'h1, h2, h3, h4, h5, h6, [itemprop="name"], [class*="title" i], [class*="name" i], [class*="nombre" i], [class*="titulo" i]',
      );
      const anchors = card.matches('a[href]')
        ? [card, ...card.querySelectorAll('a[href]')]
        : [...card.querySelectorAll('a[href]')];
      let name = heading ? textOf(heading) : '';
      if (!name || PRICE.test(name) || name.length < 3 || name.length > 160) {
        name = anchors.map((link) => textOf(link) || link.getAttribute('title') || '')
          .filter((value) => value && value.length <= 160 && !PRICE.test(value))
          .sort((left, right) => right.length - left.length)[0] || '';
      }
      if (!name) name = firstLine(card);
      if (!name) {
        const image = card.querySelector('img[alt]');
        name = image ? image.getAttribute('alt') || '' : '';
      }
      if (clean(name).length < 3) continue;
      // El precio vigente: el ultimo que no esta tachado.
      let price = null;
      let priceText = '';
      for (const candidate of prices) {
        if (!card.contains(candidate.element)) continue;
        if (isStruck(candidate.element, card)) continue;
        price = candidate.amount;
        priceText = candidate.text;
      }
      const classes = norm(card.className && card.className.baseVal != null
        ? card.className.baseVal
        : card.className);
      const withoutName = cardText.replace(name, ' ');
      const stock = /outofstock|out-of-stock|sold-out|agotado/.test(classes)
        ? { inStock: false, quantity: null }
        : stockIn(withoutName);
      const skuNode = card.querySelector('[class*="sku" i], [itemprop="sku"]');
      const skuMatch = /(?:sku|c[o\u00f3]d(?:igo)?\.?|ref(?:erencia)?\.?)\s*:?\s*([A-Za-z0-9][A-Za-z0-9._\/-]{2,30})/i
        .exec(withoutName);
      const stockSentence = stock.inStock === null
        ? (withoutName.split(/[.|\u00b7\n]/).find((part) => STOCK_WORD.test(norm(part))) || '')
        : '';
      const wanted = [...productLinks(card)][0];
      const link = anchors.find((anchor) =>
        (absoluteUrl(anchor.getAttribute('href')) || '').split('?')[0] === wanted);
      const item = offer({
        name,
        sku: skuNode ? textOf(skuNode).replace(/^\s*sku\s*:?\s*/i, '') : skuMatch ? skuMatch[1] : null,
        price,
        currency: price !== null ? 'CLP' : null,
        inStock: stock.inStock === null && /\binstock\b|in-stock/.test(classes) ? true : stock.inStock,
        quantity: stock.quantity,
        url: link ? link.getAttribute('href') : null,
        priceNote: priceNoteIn(`${priceText} ${withoutName}`),
        stockText: stockSentence,
      });
      if (!item || (item.price === null && item.inStock === null)) continue;
      const key = `${item.url}|${item.name}|${item.price}`;
      if (item.url && listed.has(key)) continue;
      listed.add(key);
      offers.push(item);
      if (offers.length >= MAX_PAGE_OFFERS) break;
    }
    return offers;
  }

  // Los controles de paginas de una lista. "pagina" es tambien el nombre que
  // muchos sitios en espanol le dan al contenedor de todo: uno con mucho texto
  // no es un paginador, y dentro de uno los numeros no son otro.
  const PAGERS = ['paginat', 'paginac', 'paginad', 'pager', 'page-numbers']
    .map((word) => `[class*="${word}" i], [id*="${word}" i]`)
    .concat('[aria-label*="pagina" i]', '[aria-label*="p\u00e1gina" i]')
    .join(', ');

  function pagers() {
    const small = [...document.querySelectorAll(PAGERS)]
      .filter((node) => textOf(node).length <= 160);
    return small.filter((node) => !small.some((other) =>
      other !== node && other.contains(node)));
  }

  // La pagina que sigue en una lista de resultados: su direccion o, donde la
  // tienda pagina sin cambiar de direccion, el control que la muestra. Null si
  // la lista termina aqui.
  function nextPageControl() {
    const here = absoluteUrl(location.href);
    const step = (node) => {
      const link = node.matches('a, button') ? node : node.querySelector('a, button') || node;
      if (link.disabled || link.getAttribute('aria-disabled') === 'true') return null;
      const href = link.getAttribute('href') || '';
      if (!href || href.startsWith('#') || /^javascript:/i.test(href)) return { element: link };
      const url = absoluteUrl(href);
      return url && url !== here ? { url } : null;
    };
    const rel = document.querySelector('link[rel~="next"][href], a[rel~="next"][href]');
    const declared = rel ? absoluteUrl(rel.getAttribute('href')) : null;
    if (declared && declared !== here) return { url: declared };
    for (const list of pagers()) {
      const items = [...list.querySelectorAll('a, button, li, span')].filter(visible);
      // El numero que sigue al vigente; sin vigente marcado, el 2.
      const current = items.find((node) => node.getAttribute('aria-current') ||
        /(^|[ _-])(active|activa|activo|current|selected|actual)([ _-]|$)/i.test(String(node.className || '')));
      const at = current ? Number(textOf(current)) : 1;
      const wanted = String((Number.isInteger(at) && at > 0 ? at : 1) + 1);
      const numbered = items.find((node) => textOf(node) === wanted);
      const found = numbered ? step(numbered) : null;
      if (found) return found;
      const worded = items.find((node) => /^(siguiente|proxima|next)( |$)/.test(
        norm(`${textOf(node)} ${node.getAttribute('aria-label') || ''}`)));
      const next = worded ? step(worded) : null;
      if (next) return next;
    }
    return null;
  }

  // Avanza una lista de resultados: entrega la direccion que hay que cargar, o
  // aprieta el control y dice que lo hizo.
  function nextPage() {
    const next = nextPageControl();
    if (!next) return { end: true };
    if (next.url) return { url: next.url };
    next.element.click();
    return { clicked: true };
  }

  // "0 resultados" pide que el cero no sea el final de otro numero: una
  // tienda con filtro de precio escribe "$ 285.630,00 Resultados de busqueda".
  const NO_RESULTS = /no se encontr|sin resultados|no hay resultados|(?:^|[^0-9.,])0 resultados|no hay productos|no encontramos|ningun producto|no se han encontrado|no existen productos|no results|nothing found|no products/;

  function saysNoResults(text) {
    return NO_RESULTS.test(norm(String(text || '').slice(0, 20000)));
  }

  function readPage() {
    const body = document.body;
    const bodyText = body ? textOf(body) : '';
    const data = ldOffers();
    const tables = data.length ? [] : tableOffers();
    const cards = data.length || tables.length ? [] : cardOffers();
    const offers = data.length ? data : tables.length ? tables : cards;
    return {
      version: VERSION,
      url: String(location.href),
      title: clean(document.title, 120),
      method: data.length ? 'page_data' : tables.length ? 'page_table' : cards.length ? 'page_cards' : null,
      offers,
      more: offers.length >= MAX_PAGE_OFFERS || (offers.length > 0 && nextPageControl() !== null),
      noResults: saysNoResults(bodyText),
      hasLoginForm: loginForm(),
      asksToSignIn: offers.length === 0 && asksToSignIn(bodyText),
      // La sesion vista en la misma pagina de donde salen los precios.
      session: sessionChoice(sessionFacts()),
      revealed: !stillHidden(),
      textLength: bodyText.length,
    };
  }

  // `rules` son las reglas que no miran la pagina: las prueba
  // test/scripts/supplier_store_reader_rules_test.mjs sin navegador.
  const rules = {
    priceIn,
    priceNoteIn,
    stockIn,
    saysNoResults,
    odooShopChoice,
    sessionChoice,
    sessionIsGuess,
    loginUrlChoice,
    asksToSignIn,
    wooOffers,
    shopifyOffers,
    vtexOffers,
    prestaShopOffers,
  };
  globalThis.__vinabikeStoreReader = { version: VERSION, detect, readApi, readPage, nextPage, samplePage, rules };
  return { ready: true, version: VERSION };
})();
