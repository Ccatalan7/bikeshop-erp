// node --test test/browser/aliexpress_listing_test.cjs
// Página sintética sin red, cookies, control de navegación ni clicks disponibles.
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { test } = require('node:test');
const { runInNewContext } = require('node:vm');
const reader = readFileSync('assets/browser/aliexpress_listing.js','utf8');
const item = 'https://es.aliexpress.com/item/123456789.html?tracking=demo';

function node(value = '', attributes = {}, find = () => []) {
  return {
    textContent: value, innerText: value, className: attributes.class || '',
    getAttribute: name => attributes[name] || null,
    closest: () => null, querySelectorAll: find, children: [],
  };
}

function option(label, key, active, source, sku) {
  const img = node('', {alt:label,src:source});
  return node(label, {'data-sku-col':key, 'data-sku-id':sku,
    class:active?'sku-item--selected--123':'sku-item--image--123'},
    selector => selector === 'img' ? [img] : []);
}

function read({url=item, frame=false, choices, price, fee, gallery, product, currency, find = () => null} = {}) {
  const window = {};
  window.top = frame ? {} : window;
  const groups = choices?.map(items => node('',{}, selector => selector==='[data-sku-col]' ? items : []));
  const document = {
    querySelector: selector => currency && selector.includes('priceCurrency') ? {content:currency} : null,
    querySelectorAll: selector => {
      const found = find(selector);
      if (found != null) return found;
      if (selector.startsWith('script')) return product ? [node(JSON.stringify(product))] : [];
      if (selector==='[class*="sku-item--property"]') return groups || [];
      if (selector==='[data-sku-col]') return choices?.flat() || [];
      if (selector.includes('product-title')) return [node('Disco 160 o 180 mm')];
      if (selector.includes('specification')) {
        const li=node(); li.children=[node('Fijación'),node('6 pernos')];
        return [li,node('Material: acero')];
      }
      if (selector.includes('slider--img')) return gallery ? [node('',{src:gallery})] : [];
      if (selector.includes('price--current')) return price ? [node(price)] : [];
      if (selector.includes('shipping--price')) return fee ? [node(fee)] : [];
      if (selector.includes('delivery--date')) return [node('Dec. 28 - Jan. 05 (84.3% ≤ 16 days)')];
      if (selector.includes('product-sold')) return [node('88 vendidos')];
      return [];
    },
  };
  const result = runInNewContext(reader+"(['aliexpress.com','aliexpress.us'],'notify')",{
    URL, location:new URL(url), window, document, getComputedStyle: () => ({}),
  });
  return result && JSON.parse(result);
}

test('Sólo página de producto sobre HTTPS en el documento principal',() => {
  assert.equal(read({frame:true}),null);
  for (const url of [
    'https://aliexpress.com.ejemplo.invalid/item/123456789.html',
    'https://es.aliexpress.com:9876/item/123456789.html',
    'http://es.aliexpress.com/item/123456789.html',
    'https://es.aliexpress.com/orders', 'https://a.aliexpress.com/_eJemplo',
  ]) assert.equal(read({url}),null);
});

test('Lee sólo la opción marcada, nunca la galería de otras variantes',() => {
  const options = [
    option('160-B065 1pc','14-2',true,'https://a.alicdn.com/img/uno.jpg?track=demo'),
    option('180-B089 2pc','14-3',false,'https://a.alicdn.com/img/dos.jpg'),
  ];
  const page=read({choices:[options],price:'CLP $4.250',fee:'Envío gratis',
    gallery:'https://a.alicdn.com/img/galeria.jpg',
    product:{'@type':'Product',image:'https://a.alicdn.com/img/otra.jpg',aggregateRating:{ratingValue:'4.8'}}});
  assert.equal(page.title,'Disco 160 o 180 mm');
  assert.deepEqual(page.properties,{'Fijación':'6 pernos',Material:'acero'});
  assert.equal(page.variant,'160-B065 1pc');
  assert.equal(page.variant_key,'props:14:2');
  assert.deepEqual(page.images,['https://a.alicdn.com/img/uno.jpg']);
  assert.equal(page.price,4250);
  assert.equal(page.shipping,0);
  assert.equal(page.currency,'CLP');
  assert.equal(page.rating,4.8);
  assert.equal(page.sold,'88 vendidos');
  assert.equal(page.delivery,'Dec. 28 - Jan. 05 (84.3% ≤ 16 days)');
  options.reverse();
  options[0].className='active';
  options[1].className='';
  const other=read({choices:[options],price:'US $6.49',fee:'Shipping: US $1.5'});
  assert.equal(other.variant_key,'props:14:3');
  assert.equal(other.price,6.49);
  assert.equal(other.shipping,1.5);
  assert.deepEqual(other.images,['https://a.alicdn.com/img/dos.jpg']);
});

test('Elección incompleta no equivale a un artículo sin variantes',() => {
  const sku = option('160','14-2',true,'https://img.alicdn.com/example.jpg','123456');
  for (const choices of [[[]],[[sku],[option('Mate','23-4',false)]],[[sku,sku]]]) {
    const page=read({choices,price:'US $6.50',product:{'@type':'Product',image:'https://a.alicdn.com/no.jpg'}});
    assert.equal(page.incomplete,true);
    assert.equal(page.price,null);
    assert.deepEqual(page.images,[]);
  }
  assert.equal(read({choices:[[sku]]}).variant_key,'sku:123456');
  assert.equal(read({choices:[[sku],[option('Mate','23-4',true)]]}).variant_key,'props:14:2|23:4');
});

test('Oferta única o exacta. Rango, otra variante o moneda distinta quedan sin leer',() => {
  const product={'@type':'Product',offers:{'@type':'Offer',price:'6.50',priceCurrency:'USD',seller:{name:'Tienda de prueba'}}};
  const page=read({product,fee:'Shipping CLP $900'});
  assert.equal(page.variant_key,'default');
  assert.equal(page.price,6.5);
  assert.equal(page.currency,'USD');
  assert.equal(page.shipping,null);
  assert.equal(page.store,'Tienda de prueba');
  assert.equal(read({product,price:'US $1.45 - 6.50'}).price,null);
  assert.equal(read({price:'$123'}).price,null);
  const choices=[[option('160','14-1',true,'https://otro.invalid/foto','135791')]];
  assert.equal(read({choices,product}).price,null);
  product.offers.sku='135791';
  assert.equal(read({choices,product}).price,6.50);
  assert.deepEqual(read({choices,product}).images,[]);
});

test('Sólo reemplaza una miniatura por la foto original de la misma opción',() => {
  const photo='https://a.alicdn.com/img/disco.jpg';
  const thumb=photo+'_60x60.jpg_.webp';
  const choices=[[option('160','14-1',true,thumb)]];
  assert.deepEqual(read({choices,gallery:photo}).images,[photo]);
  assert.deepEqual(read({choices,gallery:'https://a.alicdn.com/img/otro.jpg'}).images,[thumb]);
});

test('El h1 del producto manda y una fila puede contener dos propiedades independientes',() => {
  function property(name, value, full) {
    return node(name + ' ' + value, {}, selector => {
      if (selector.includes('specification--title')) return [node(name)];
      if (selector.includes('specification--desc')) return [node(value,{title:full})];
      return [];
    });
  }
  const pairs = [
    property('Size', '140mm/16...', '140mm/160mm/180mm'),
    property('Use', 'City...','City, Mountain, Road'),
  ];
  const li = node('', {}, selector => selector.includes('specification--prop') ? pairs : []);
  li.children = pairs;
  const logo = node('AliExpress');
  logo.getBoundingClientRect = () => ({height:0});
  const heading = node('Rotor Line 140/160/180');
  const page = read({find:selector => {
    if (selector === 'h1[data-pl="product-title"]') return [heading];
    if (selector.includes('h1')) return [logo,heading];
    if (selector.includes('specification')) return [li];
  }});
  assert.equal(page.title,heading.innerText);
  assert.deepEqual(page.properties,{Size:'140mm/160mm/180mm',Use:'City, Mountain, Road'});
  const fallback = read({find:selector => selector==='h1' ? [logo,heading] : []});
  assert.equal(fallback.title,heading.innerText);
});

function listing({current,original,badge,limit,lines = [],...rest}) {
  const price = node(current);
  price.parentElement = node([current,badge,original].filter(Boolean).join(' '));
  function suggested(value) {
    const element = node(value);
    element.closest = selector => selector.includes('.slider-card-item') ? {} : null;
    return element;
  }
  return read({...rest, find:selector => {
    if (selector.includes('price-default--current')) return [suggested('USD 1'),price];
    if (selector.includes('price-default--original')) return original ? [node(original)] : [];
    if (selector.includes('quantity--info')) return [suggested('Welcome deal'),node(limit)];
    if (selector.includes('dynamic-shipping-line')) return [
      suggested('Free shipping'),suggested('Delivery: Jan. 09 - Jan. 11'),...lines.map(s => node(s)),
    ];
    if (selector.includes('shipping--price')) return [suggested('Envío gratis')];
    if (selector.includes('delivery--date')) return [suggested('Delivery: Jan. 09 - Jan. 11')];
  }});
}

test('La página usa la selección marcada aunque sku_id pida otra y el envío no sale de las recomendaciones',() => {
  const delivery = 'Delivery: Dec. 23 - Jan. 03 (90.3% ≤ 20 days)';
  const page = listing({
    url:'https://www.aliexpress.us/item/3256800000000001.html?sku_id=987654',
    choices:[[option('MX-140MM','14-51',false),option('MX-180MM','14-55',true)]],
    current:'US $11.40',original:'US $19.50',
    lines:['Shipping: US $2.40',delivery,'Pick up nearby'],
  });
  assert.equal(page.item_id,'3256800000000001');
  assert.equal(page.variant,'MX-180MM');
  assert.equal(page.variant_key,'props:14:55');
  assert.equal(page.price,11.4);
  assert.equal(page.shipping,2.4);
  assert.equal(page.delivery,delivery);
  const other = listing({current:'US $13.00'});
  assert.equal(other.shipping,null);
  assert.equal(other.delivery,'');
});

test('Envío gratis, fecha chilena y precio normal aunque haya descuento de bienvenida',() => {
  const delivery = 'Envío: 28 de DIC. - 04 de ENE.';
  for (const notice of [{badge:'-$4.580 · Nuevo comprador'},{limit:'Máx. 1 uds./comprador a este precio'}]) {
    const page=listing({...notice, currency:'CLP',current:'$3.100',original:'$7.680',
      lines:['Envío gratis',delivery,'Retiro en un punto']});
    assert.equal(page.price,7680);
    assert.equal(page.display,'$7.680');
    assert.equal(page.shipping,0);
    assert.equal(page.delivery,delivery);
  }
  assert.equal(listing({current:'CLP $8.000',lines:[delivery]}).shipping,null);
  assert.equal(listing({current:'USD 20',lines:['Free shipping over USD 40']}).shipping,null);
});

test('El precio para nuevos usuarios no se rellena desde el precio actual ni desde JSON-LD',() => {
  const product={'@type':'Product',offers:{'@type':'Offer',price:'2.30',priceCurrency:'USD'}};
  for (const notice of [{badge:'New shoppers save $8.57'},{badge:'Welcome deal'},{limit:'Max. 1 pcs/shopper at this price'}]) {
    const args={...notice, product,current:'US $2.30'};
    assert.equal(listing({...args,original:'$10.87'}).price,10.87);
    assert.equal(listing(args).price,null);
    assert.equal(listing({...args,original:'$10.87 - $12.15'}).price,null);
  }
});

test('La oferta general puede decir la moneda y no el precio de la opción elegida',() => {
  const choices=[[option('170 mm','14-4',true)]];
  const product={'@type':'Product',offers:{'@type':'AggregateOffer',priceCurrency:'CLP',lowPrice:'1234'}};
  const offer={choices,product,badge:'Nuevo comprador',current:'$2.900',original:'$6.900',
    lines:['Retiro en un punto. Ahorra $700']};
  assert.equal(listing(offer).price,6900);
  assert.equal(listing(offer).shipping,null);
  assert.equal(listing({...offer,original:null}).price,null);
  assert.equal(listing({...offer,product:null}).price,null);
});
