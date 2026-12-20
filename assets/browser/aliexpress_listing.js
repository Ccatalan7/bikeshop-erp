// Esta expresión se evalúa sólo en el documento principal. La WebView pide
// los datos de nuevo ante un cambio. El aviso de JS no trae datos ni órdenes.
((domains, notify) => {
  'use strict';
  if (window.top !== window || location.protocol !== 'https:' || location.port ||
      !domains.some(d => location.hostname === d || location.hostname.endsWith('.' + d))) return null;
  const id = location.pathname.match(/^\/(?:item|i)\/(\d{5,24})(?:\.html)?\/?$/i)?.[1];
  if (!id) return null;

  const text = (s, max = 200) => String(s ?? '').replace(/\s+/g, ' ').trim().slice(0, max);
  const visible = e => e && !e.closest('[hidden],[aria-hidden="true"],.slider-card-item') &&
    getComputedStyle(e).display !== 'none' && getComputedStyle(e).visibility !== 'hidden';
  const all = (selectors, root = document) => Array.from(root.querySelectorAll(selectors)).filter(visible);
  const first = (selectors, root) => all(selectors, root)[0];
  const content = (e, max) => text(e?.innerText || e?.textContent, max);
  const data = (e, attr) => text(e?.getAttribute(attr));
  const imageUrl = img => img?.getAttribute('data-zoom-image') || img?.getAttribute('data-origin') ||
    img?.getAttribute('data-src') || img?.currentSrc || img?.getAttribute('src');
  const canonical = raw => {
    if (typeof raw !== 'string' || !raw) return '';
    try {
      const url = new URL(raw, location.href);
      if (url.protocol !== 'https:' || url.port || url.username || url.password ||
          !/(?:^|\.)(alicdn\.com|aliexpress-media\.com)$/.test(url.hostname)) return '';
      return url.origin + url.pathname;
    } catch (_) { return ''; }
  };

  // Para leer el código impreso, si la galería contiene la misma foto
  // sin la reducción de la CDN, preferirla a la miniatura de la opción.
  // No inventar URLs quitando sufijos ni elegir la primera foto de otro SKU.
  const thumb = /(\.(?:jpe?g|png|webp))_[0-9]+x[0-9]+[^/]*$/i;
  const pictures = (chosen, p) => {
    if (chosen.incomplete) return [];
    const gallery = [
      ...all('[class*="slider--img"] img, [class*="magnifier"] img, [data-pl="product-gallery"] img').map(imageUrl),
      ...[].concat(p.image || []).map(i => i?.url || i),
    ].map(canonical).filter(Boolean);
    const selected = !chosen.variant ? gallery : chosen.pictures.map(canonical).filter(Boolean).map(src => {
      const original = src.replace(thumb,'$1');
      return gallery.includes(original) ? original : src;
    });
    return [...new Set(selected)].slice(0,3);
  };

  // No usar runParams, estado privado de la sesión ni el código de la página.
  const product = () => {
    for (const e of Array.from(document.querySelectorAll('script[type="application/ld+json"]')).slice(0, 10)) {
      try {
        if (e.textContent.length > 512000) continue;
        const parsed = JSON.parse(e.textContent);
        for (const p of [].concat(parsed?.['@graph'] ?? parsed)) {
          if (![].concat(p?.['@type']).includes('Product')) continue;
          const linked = String(p.url || '').match(/\/(?:item|i)\/(\d+)/)?.[1];
          if (!linked || linked === id) return p;
        }
      } catch (_) { /* otros bloques JSON-LD pueden estar incompletos */ }
    }
    return {};
  };

  const groupSelector = '[class*="sku-item--property"]';
  const optionSelector = '[data-sku-col]';
  const selected = e => ['aria-checked','aria-selected','aria-pressed','data-selected'].some(a => data(e,a) === 'true') ||
    /(?:^|\s|--)(?:selected|active|checked|skuItemActive|skuItemSelected)(?:--|\s|$)/i.test(e?.className || '');
  const variants = () => {
    const groups = all(groupSelector).filter(e => first(optionSelector, e) && !all(groupSelector, e).some(c => first(optionSelector, c)));
    const options = groups.length ? groups.map(e => all(optionSelector,e)) : [all(optionSelector)];
    if (!groups.length && !options[0].length && first(groupSelector)) return { incomplete:true, pictures:[] };
    const labels = [], tuples = [], pictures = [];
    let sku = '';
    for (const choices of options) {
      if (!choices.length) continue;
      const chosen = choices.filter(e => selected(e) || selected(e.parentElement) ||
        first('[aria-checked="true"],[aria-selected="true"]', e));
      if (chosen.length !== 1) return { incomplete: true, pictures: [] };
      const e = chosen[0], img = first('img',e);
      const label = data(img,'alt') || data(img,'title') || data(e,'title') || content(e) || data(e,'aria-label');
      if (!label) return { incomplete: true, pictures: [] };
      labels.push(label);
      pictures.push(imageUrl(img));
      const pair = data(e,'data-sku-col').match(/^(\d+)[-:](\d+)$/);
      if (pair) tuples.push(pair[1]+':'+pair[2]);
      const direct = data(e,'data-sku-id');
      if (options.length === 1 && /^\d{4,40}$/.test(direct)) sku = direct;
    }
    const variant = labels.join(', ');
    // Mismo orden y forma que immutableVariantKeyFromApiLine de Compras del día.
    const labelKey = variant.normalize('NFD').replace(/[\u0300-\u036f]/g,'')
      .toLowerCase().replace(/[^a-z0-9]+/g,'-').replace(/^-+|-+$/g,'').slice(0,120);
    const key = sku ? 'sku:'+sku : tuples.length && tuples.length === labels.length ?
      'props:'+tuples.sort().join('|') : variant ? labelKey : 'default';
    return { variant, sku, key, pictures, incomplete: !key || key.length > 240 };
  };

  const priceCurrency = /\b(?:USD|CLP|EUR|GBP|MXN|BRL|CAD|AUD|CNY|PEN|COP|ARS|JPY|RUB|INR)(?![a-z])|US\s*\$|CL\s*\$|MX\s*\$|R\$|€|£/i;
  function amount(input, fallbackCurrency) {
    const source = text(input);
    const unit = source.toUpperCase().match(priceCurrency)?.[0];
    const currency = ({'US$':'USD','CL$':'CLP','MX$':'MXN','R$':'BRL','€':'EUR','£':'GBP'})[unit?.replace(/\s/g,'')] ||
       unit || fallbackCurrency;
    const numbers = source.match(/\d[\d.,\s]*/g) || [];
    if (numbers.length !== 1 || !/^[A-Z]{3}$/.test(currency || '')) return null;
    let raw = numbers[0].replace(/\s/g,'').replace(/[.,]+$/,'');
    if (/^\d{1,3}([.,]\d{3})+$/.test(raw)) raw = raw.replace(/[.,]/g,'');
    else if (/[.,]\d{1,2}$/.test(raw)) {
      const at = Math.max(raw.lastIndexOf('.'), raw.lastIndexOf(','));
      raw = raw.slice(0,at).replace(/[.,]/g,'') + '.' + raw.slice(at+1);
    }
    const value = Number(raw);
    return Number.isFinite(value) && value >= 0 ? {value,currency} : null;
  }

  // Una lista de selectores devuelve los nodos en orden del documento.
  // El h1 del encabezado puede ser el logo y medir cero.
  function productTitle(p) {
    for (const selector of ['h1[data-pl="product-title"]', '[data-pl="product-title"] h1', 'h1[class*="title"]','h1']) {
      for (const node of all(selector)) {
        const title = content(node,400);
        if (title && !/^aliexpress$/i.test(title) && node.getBoundingClientRect?.().height !== 0) return title;
      }
    }
    return text(p.name,400);
  }

  function specifications(p) {
    const properties = Object.create(null);
    function add(key, raw) {
      const name = text(key,80), value = text(raw,240);
      if (name && value && !Object.prototype.hasOwnProperty.call(properties,name)) properties[name] = value;
    }
    for (const li of all('[class*="specification"] li, li[class*="specification--line"]').slice(0,50)) {
      // Una fila contiene varios pares. El texto de la lista puede estar cortado.
      const pairs = all(':scope > div[class*="specification--prop"]',li);
      if (pairs.length) {
        for (const pair of pairs) {
          const key = first('[class*="specification--title"]',pair);
          const value = first('[class*="specification--desc"]',pair);
          add(content(key), text(value?.getAttribute('title'),240) || content(value,240));
        }
      } else {
        const children = Array.from(li.children).map(c => content(c,240)).filter(Boolean);
        const parts = children.length >= 2 ? children : content(li,320).split(/\s*[:：]\s*/);
        add(parts.shift(), parts.join(' '));
      }
    }
    if (p.brand?.name && !properties.Brand) properties.Brand = text(p.brand.name,80);
    return properties;
  }

  function pricing(offer, chosen, offers) {
    const current = first('[class*="price--current"], [class*="price-default--current"], [data-pl="product-price"] [class*="current"], .product-price-value, [class*="price--priceText"]');
    // El descuento de bienvenida y el de una sola unidad no son repetibles.
    // Tampoco la oferta genérica de JSON-LD demuestra el precio normal.
    const notices = all('[data-pl="product-price"], [class*="price-default--"], [class*="quantity--info"], [class*="price--"]');
    const restricted = [current?.parentElement, ...notices].some(e =>
      /nuev[oa]s? (?:comprador(?:es)?|usuarios?)\b|new (?:shoppers?|users?|buyers?)\b|welcome deal|oferta de bienvenida|m[aá]x\.?\s*1\b.*(?:a este precio|at this price)/i.test(content(e,600)));
    const price = restricted ? first('[class*="price-default--original"], [class*="price--original"]') : current;
    const display = content(price);
    // La moneda puede estar en la oferta general aun si el precio varía
    // por opción. El signo $ solo no distingue CLP de USD.
    const meta = document.querySelector('meta[itemprop="priceCurrency"], meta[property="product:price:currency"]');
    const units = new Set(offers.map(o => o?.priceCurrency));
    const known = offer?.priceCurrency || (units.size === 1 ? offers[0]?.priceCurrency : '');
    const currency = (restricted && amount(content(current))?.currency) ||
      text((!meta?.closest?.('.slider-card-item') && meta?.content) || known,10).toUpperCase();
    const money = chosen.incomplete ? null : amount(display,currency) ||
      (!restricted && !display && offer ? amount(offer.price,offer.priceCurrency) : null);
    return {money,display};
  }

  function shipment(money) {
    // El rótulo «Envío» introduce tanto una tarifa como una fecha.
    const lines = all('.dynamic-shipping .dynamic-shipping-line').map(e => content(e));
    const free = /^(?:free shipping|shipping free|env[ií]o gratis|env[ií]o gratuito|frete gr[aá]tis)\b/i;
    const hasMoney = s => s.includes('$') || priceCurrency.test(s);
    const ship = lines.find(s => free.test(s) || (hasMoney(s) && /^(?:shipping|env[ií]o|frete)\b/i.test(s))) ||
      content(first('[class*="shipping--price"], [class*="shipping--shippingPrice"], [class*="delivery--shippingPrice"], [data-pl="shipping-fee"], [class*="shipping--freight"]'));
    const shippingMoney = amount(ship, money?.currency);
    const shipping = free.test(ship) ? (/\d/.test(ship) ? null : 0)
      : shippingMoney && shippingMoney.currency === money?.currency ? shippingMoney.value : null;
    const delivery = lines.find(s => !hasMoney(s) && /^(?:delivery|entrega|env[ií]o)\b.*\d/i.test(s)) ||
      content(first('[class*="delivery--date"], [class*="delivery--deliveryDate"], [class*="shipping--delivery"], [class*="shipping--time"], [data-pl="delivery-date"]'));
    return {shipping,delivery};
  }

  const read = () => {
    const p = product();
    const chosen = variants();
    const title = productTitle(p);
    const properties = specifications(p);
    const offers = [].concat(p.offers || []);
    const matching = chosen.sku && offers.find(o => String(o?.sku) === chosen.sku);
    const offer = matching || (!chosen.variant && offers.length === 1 && offers[0]?.['@type'] === 'Offer' ? offers[0] : null);
    const {money,display} = pricing(offer,chosen,offers);
    const {shipping,delivery} = shipment(money);
    const rating = Number(p.aggregateRating?.ratingValue);
    return {
      item_id:id, title, properties, variant:chosen.variant || '', variant_key:chosen.key || '',
      incomplete:chosen.incomplete, images:pictures(chosen,p),
      price:money?.value ?? null,currency:money?.currency || null,shipping,delivery,display,
      store:content(first('[class*="store-header--storeName"], [class*="store--name"], [class*="shop--name"],[data-pl="store-name"]')) || text(offer?.seller?.name || p.seller?.name),
      rating:rating > 0 && rating <= 5 ? rating : null,
      sold:content(first('[class*="reviewer--sold"], [class*="review--sold"], [class*="sold--"], [data-pl="product-sold"]')),
    };
  };

  // Aviso sin argumentos. Sólo cambios de la publicación, sin temporizador
  // periódico, y sin mover el foco ni elegir una variante por la persona.
  const observerKey = Symbol.for('vb.ali.publication');
  if (!window[observerKey] && typeof MutationObserver !== 'undefined') {
    let pending;
    const observer = new MutationObserver(records => {
      const useful = '[data-sku-col], [class*="sku-item--"], [class*="price"], [class*="specification"], [class*="delivery--"], [class*="shipping--"], .dynamic-shipping, [class*="quantity--info"], h1, [data-pl="product-gallery"]';
      if (!records.some(r => r.target.parentElement?.closest(useful) ||
          r.target.closest?.(useful) || Array.from(r.addedNodes).some(e => e.matches?.(useful) || e.querySelector?.(useful)))) return;
      clearTimeout(pending);
      pending = setTimeout(() => window.flutter_inappwebview?.callHandler(notify),250);
    });
    observer.observe(document.documentElement,{subtree:true,childList:true,characterData:true,attributes:true,
      attributeFilter:['class','src','title','aria-selected','aria-checked','aria-pressed','data-selected','data-sku-id','data-sku-col','aria-hidden','hidden']});
    window[observerKey] = observer;
  }
  return JSON.stringify(read());
})
