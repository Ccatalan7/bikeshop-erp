// Leer por la vía oficial lo que el taller ya compró en AliExpress
// (20261228080000): la variante de siempre con su precio, stock y envío a
// Chile, y los pedidos cuyo número conoce el ERP.
//
// La base dice qué leer y guarda lo leído. Aquí no se decide si conviene ni se
// compra nada. Un número que no se entiende queda sin responder: nunca cero.

import {
  type AliExpressApp,
  AliExpressError,
  aliExpressList,
  callAliExpress,
} from "./aliexpress_client.ts";

type Fetch = typeof fetch;
type Row = Record<string, unknown>;

export type Wanted = { item_id: string; sku_id: string; packs: number };
export type Place = { country: string; currency: string; language: string };

const words = (value: unknown, max = 500): string | null => {
  const text = typeof value === "string" || typeof value === "number"
    ? String(value).replace(/\s+/g, " ").trim()
    : "";
  return text && text !== "null" ? text.slice(0, max) : null;
};
const whole = (value: unknown): number | null => {
  const text = words(value);
  if (text === null || !/^\d{1,9}$/.test(text)) return null;
  return Number(text);
};
const yes = (value: unknown): boolean | null =>
  value === true || value === "true" ? true : value === false || value === "false" ? false : null;

/**
 * «5.78», «"5.78"», «US $172.71», «CLP3,500», «$ 3.500». El peso chileno no
 * tiene decimales: ahí todo separador es de miles, salvo un «.00» final.
 */
export function money(value: unknown, currency: string): number | null {
  const text = words(value);
  if (text === null) return null;
  const digits = text.replace(/[^\d.,-]/g, "");
  if (!/\d/.test(digits) || digits.includes("-")) return null;
  let plain: string;
  if (["CLP", "JPY", "KRW"].includes(currency)) {
    plain = digits.replace(
      /[.,]\d{1,2}$/,
      (tail) => /^[.,]0{1,2}$/.test(tail) ? "" : `D${tail.slice(1)}`,
    );
    plain = plain.replace(/[.,]/g, "").replace("D", ".");
  } else {
    const last = Math.max(digits.lastIndexOf("."), digits.lastIndexOf(","));
    const decimals = last >= 0 && digits.length - last - 1 <= 2;
    plain = decimals
      ? digits.slice(0, last).replace(/[.,]/g, "") + "." + digits.slice(last + 1)
      : digits.replace(/[.,]/g, "");
  }
  const amount = Number(plain);
  return Number.isFinite(amount) && amount >= 0 && amount < 1e9 ? amount : null;
}

/** «Color: Negro; Tamaño: 160 mm», como se eligió en la publicación. */
function variantOf(sku: Row): string | null {
  return words(
    aliExpressList(sku.ae_sku_property_dtos).map((entry) => {
      const name = words(entry.sku_property_name, 60);
      const value = words(entry.property_value_definition_name, 120) ??
        words(entry.sku_property_value, 120);
      return value ? (name ? `${name}: ${value}` : value) : null;
    }).filter(Boolean).join("; "),
    300,
  );
}

function photoOf(sku: Row, product: Row): string | null {
  const own = aliExpressList(sku.ae_sku_property_dtos).map((entry) => words(entry.sku_image, 1000))
    .find(Boolean);
  const media = product.ae_multimedia_info_dto as Row | undefined;
  const first = words(media?.image_urls, 5000)?.split(";")[0] ?? null;
  const url = own ?? first;
  return url && /^https:\/\/[a-z0-9.-]+\.(alicdn|aliexpress-media)\.com\//i.test(url) ? url : null;
}

/** El precio de una variante para esa cantidad: el de oferta, o el tramo si baja. */
function priceOf(sku: Row, packs: number, currency: string) {
  const list = money(sku.sku_price, currency);
  const sale = money(sku.offer_sale_price, currency) ?? list;
  const tiers = aliExpressList(sku.wholesale_price_tiers)
    .filter((tier) => (whole(tier.min_quantity) ?? Infinity) <= packs)
    .map((tier) => money(tier.wholesale_price, currency))
    .filter((amount): amount is number => amount !== null && amount > 0);
  const best = Math.min(...[sale, ...tiers].filter((amount): amount is number => !!amount));
  return { price: Number.isFinite(best) ? best : null, list };
}

export type Quote = Row & Wanted & { state: string | null };

/** La publicación, leída una vez, para cada variante que se pidió de ella. */
export function readProduct(envelope: Row, wanted: Wanted[], place: Place): Quote[] {
  const code = words(envelope.rsp_code) ?? "200";
  const product = envelope.result as Row | undefined;
  const base = (product?.ae_item_base_info_dto ?? {}) as Row;
  // 605: la sacaron. 602: no la venden a Chile.
  if (code === "605" || code === "602") {
    return wanted.map((want) => ({ ...want, state: code === "605" ? "item_gone" : "not_shipped" }));
  }
  if (code !== "200" || !product) throw new AliExpressError(`product_${code}`.slice(0, 60));
  const skus = aliExpressList(product.ae_item_sku_info_dtos);
  if (skus.length === 0) throw new AliExpressError("product_without_variants");
  const store = (product.ae_store_info ?? {}) as Row;
  const selling = (words(base.product_status_type) ?? "onSelling") === "onSelling";
  const properties = Object.fromEntries(
    aliExpressList(product.ae_item_properties).slice(0, 60).map((entry) => [
      words(entry.attr_name, 80),
      words(entry.attr_value, 240),
    ]).filter((pair): pair is [string, string] => Boolean(pair[0] && pair[1])),
  );
  return wanted.map((want) => {
    const sku = skus.find((entry) => words(entry.sku_id) === want.sku_id);
    const currency = words((sku ?? skus[0]).currency_code, 3) ?? place.currency;
    const shared = {
      ...want,
      title: words(base.subject),
      store: words(store.store_name, 200),
      store_id: words(store.store_id, 40),
      rating: money(base.avg_evaluation_rating, "USD"),
      sold: words(base.sales_count, 40),
      currency,
      properties,
      // Las demás, por si la de siempre no está: qué dicen y a cuánto.
      others: skus.filter((entry) => entry !== sku).slice(0, 40).map((entry) => ({
        sku_id: words(entry.sku_id, 40),
        variant: variantOf(entry),
        price: priceOf(entry, want.packs, currency).price,
        stock: whole(entry.sku_available_stock),
      })),
    };
    if (!selling) return { ...shared, state: "item_gone" };
    if (!sku) return { ...shared, state: "sku_gone", photo_url: photoOf({}, product) };
    const stock = whole(sku.sku_available_stock);
    const { price, list } = priceOf(sku, want.packs, currency);
    return {
      ...shared,
      state: stock !== null && stock < want.packs ? "out_of_stock" : "ok",
      variant: variantOf(sku),
      photo_url: photoOf(sku, product),
      price,
      list_price: list,
      price_has_tax: yes(sku.price_include_tax),
      stock,
      max_per_order: whole(sku.buy_amount_limit_set_by_promotion),
      sku_attr: words(sku.sku_attr),
    };
  });
}

/** El envío más barato a Chile; entre iguales, el que llega antes. */
export function readFreight(envelope: Row, place: Place): Row | null {
  const result = (envelope.result ?? {}) as Row;
  const message = words(result.msg) ?? "";
  if (yes(result.success) !== true) {
    if (/NOT_AVAILABLE|NOT_SUPPORT|NO_DELIVERY/i.test(message)) return { state: "not_shipped" };
    throw new AliExpressError(`freight_${words(result.code) ?? "unknown"}`.slice(0, 60), message);
  }
  const options = aliExpressList(result.delivery_options).map((option) => {
    const currency = words(option.shipping_fee_currency, 3) ?? place.currency;
    const threshold = money(option.free_shipping_threshold, currency);
    const free = yes(option.free_shipping) === true ||
      (yes(option.mayHavePFS) === true && threshold === 0);
    const written = money(option.shipping_fee_format, currency);
    const fee = money(option.shipping_fee_cent, currency);
    // `shipping_fee_cent` viene en la moneda, no en centavos (su ejemplo dice
    // 172.71 = US $172.71). Si alguna vez no calza, manda lo escrito.
    const amount = written !== null && fee !== null && Math.abs(fee - written) > 1
      ? written
      : fee ?? written;
    return {
      shipping: free ? 0 : amount,
      shipping_has_tax: yes(option.ddpIncludeVATTax),
      shipping_code: words(option.code, 120),
      shipping_name: words(option.company, 200),
      free_over: !free && yes(option.mayHavePFS) === true && threshold ? threshold : null,
      days_min: whole(option.min_delivery_days),
      days_max: whole(option.max_delivery_days) ?? whole(option.guaranteed_delivery_days),
      shipping_currency: currency,
    };
  }).filter((option) => option.shipping !== null);
  if (options.length === 0) return { state: "not_shipped" };
  options.sort((a, b) => a.shipping! - b.shipping! || (a.days_max ?? 999) - (b.days_max ?? 999));
  return options[0];
}

/** Un pedido por su número: en qué va y cuánto costó cada línea. */
export function readOrder(orderId: string, envelope: Row): Row {
  const order = envelope.result as Row | undefined;
  if (!order || !words(order.order_status)) throw new AliExpressError("order_unreadable");
  const paid = (order.user_order_amount ?? order.order_amount ?? {}) as Row;
  const store = (order.store_info ?? {}) as Row;
  const amount = (value: unknown) => {
    const entry = (value ?? {}) as Row;
    return money(entry.amount, words(entry.currency_code, 3) ?? "USD");
  };
  return {
    order_id: orderId,
    status: words(order.order_status, 60),
    logistics_status: words(order.logistics_status, 60),
    created_text: words(order.gmt_create, 40),
    paid_text: words(order.order_paidtime_string, 40),
    currency: words(paid.currency_code, 3),
    total: amount(paid),
    store: words(store.store_name, 200),
    store_id: words(store.store_id, 40),
    lines: aliExpressList(order.child_order_list).slice(0, 100).map((line) => ({
      item_id: words(line.product_id, 30),
      sku_id: words(line.sku_id, 40),
      name: words(line.product_name, 300),
      packs: whole(line.product_count),
      price: amount(line.product_price),
      sale: amount(line.sale_fee),
      discount: amount(line.sale_discount_fee),
      shipping: amount(line.actual_shipping_fee),
      tax: amount(line.actual_tax_fee),
      paid: amount(line.actual_fee),
      ended: words(line.end_reason, 60),
    })),
  };
}

/** Los bultos de un pedido, con lo último que dijo el transporte. */
export function readTracking(envelope: Row): Row[] {
  const result = (envelope.result ?? {}) as Row;
  const data = (result.data ?? {}) as Row;
  return aliExpressList(data.tracking_detail_line_list).slice(0, 20).map((parcel) => {
    const moment = (value: unknown) => {
      const at = Number(value);
      return Number.isFinite(at) && at > 1e12 && at < 5e12 ? new Date(at).toISOString() : null;
    };
    const steps = aliExpressList(parcel.detail_node_list)
      .map((step) => ({
        at: moment(step.time_stamp),
        text: words(step.tracking_name, 160) ?? words(step.tracking_detail_desc, 160),
      }))
      .filter((step) => step.at)
      .sort((a, b) => b.at!.localeCompare(a.at!));
    return {
      number: words(parcel.mail_no, 80),
      carrier: words(parcel.carrier_name, 120),
      eta: moment(parcel.eta_time_stamps),
      last: steps[0] ?? null,
      items: aliExpressList(parcel.package_item_list).slice(0, 50).map((entry) => ({
        item_id: words(entry.item_id, 30),
        packs: whole(entry.quantity),
        variant: words(entry.sku_desc, 200),
      })),
    };
  });
}

/**
 * La forma de una respuesta, sin lo que dice: sus claves, los tipos y sólo
 * cifras cortas, monedas y sí o no. AliExpress cambia sus respuestas sin
 * avisar, y con esto se corrige un lector sin guardar ninguna.
 */
export function shapeOf(value: unknown, depth = 8): unknown {
  if (Array.isArray(value)) return value.length ? [shapeOf(value[0], depth - 1), value.length] : [];
  if (value !== null && typeof value === "object") {
    return depth <= 0 ? "{}" : Object.fromEntries(
      Object.entries(value).slice(0, 80).map(([key, entry]) => [key, shapeOf(entry, depth - 1)]),
    );
  }
  if (value === null || typeof value === "boolean") return value;
  const text = String(value);
  return /^-?\d{1,6}([.,]\d{1,4})?$|^(true|false)$|^[A-Z]{3}$/.test(text)
    ? value
    : `${typeof value}:${text.length}`;
}

/** De a pocas a la vez, en orden, sin que una falla detenga a las otras. */
async function each<T>(entries: T[], width: number, work: (entry: T) => Promise<void>) {
  const queue = [...entries];
  await Promise.all(Array.from({ length: Math.min(width, queue.length) }, async () => {
    for (let entry = queue.shift(); entry !== undefined; entry = queue.shift()) await work(entry);
  }));
}

export type ReadingList = Place & { run: string; variants: Wanted[]; orders: string[] };

/**
 * La lectura entera. `keep` guarda por partes: si se corta, queda lo que
 * alcanzó. Sólo se leen datos, así que un tropiezo se repite una vez.
 */
export async function readAliExpress(
  list: ReadingList,
  app: AliExpressApp,
  accessToken: string,
  keep: (quotes: Row[], orders: Row[]) => Promise<void>,
  request: Fetch = fetch,
  {
    deadline = Date.now() + 110_000,
    pause = (ms: number) => new Promise((go) => setTimeout(go, ms)),
    look = (_method: string, _shape: unknown) => {},
  } = {},
): Promise<{ quotes: number; orders: number; failed: number; error: string | null }> {
  const tally = { quotes: 0, orders: 0, failed: 0, error: null as string | null };
  let stopped = false;
  const seen = new Set<string>();
  const ask = async (method: string, params: Record<string, string>) => {
    if (stopped || Date.now() > deadline) throw new AliExpressError("out_of_time");
    let answer: Row;
    try {
      answer = await callAliExpress(method, params, app, accessToken, request);
    } catch (error) {
      if (!(error instanceof AliExpressError) || !error.temporary) throw error;
      await pause(1_500);
      answer = await callAliExpress(method, params, app, accessToken, request);
    }
    if (!seen.has(method)) {
      seen.add(method);
      look(method, shapeOf(answer));
    }
    return answer;
  };
  const failure = (error: unknown): string => {
    const code = error instanceof AliExpressError ? error.code : "unreadable";
    tally.failed += 1;
    tally.error ??= code;
    // Sin autorización no sirve seguir preguntando.
    if (error instanceof AliExpressError && error.reconnect) stopped = true;
    return code;
  };

  const items = new Map<string, Wanted[]>();
  for (const want of list.variants) {
    items.set(want.item_id, [...(items.get(want.item_id) ?? []), want]);
  }
  await each([...items], 3, async ([itemId, wanted]) => {
    let quotes: Quote[];
    try {
      quotes = readProduct(
        await ask("aliexpress.ds.product.get", {
          product_id: itemId,
          ship_to_country: list.country,
          target_currency: list.currency,
          target_language: list.language,
        }),
        wanted,
        list,
      );
    } catch (error) {
      const code = failure(error);
      await keep(wanted.map((want) => ({ ...want, state: null, error: code })), []);
      return;
    }
    for (const quote of quotes) {
      if (quote.state !== "ok" && quote.state !== "out_of_stock") continue;
      try {
        const freight = readFreight(
          await ask("aliexpress.ds.freight.query", {
            queryDeliveryReq: JSON.stringify({
              quantity: quote.packs,
              shipToCountry: list.country,
              productId: itemId,
              selectedSkuId: quote.sku_id,
              language: list.language,
              locale: list.language,
              currency: list.currency,
            }),
          }),
          list,
        );
        const { state, shipping_currency: currency, ...shipping } = freight ?? {};
        // Un envío en otra moneda no se suma al precio.
        if (currency && currency !== quote.currency) throw new AliExpressError("freight_currency");
        Object.assign(quote, shipping, state ? { state } : {});
      } catch (error) {
        // El precio vale igual; sin el envío no hay costo puesto en Chile.
        quote.error = failure(error);
      }
    }
    tally.quotes += quotes.length;
    await keep(quotes, []);
  });

  await each(list.orders, 3, async (orderId) => {
    try {
      const order = readOrder(
        orderId,
        await ask("aliexpress.trade.ds.order.get", {
          single_order_query: JSON.stringify({ order_id: orderId }),
        }),
      );
      try {
        order.packages = readTracking(
          await ask("aliexpress.ds.order.tracking.get", {
            ae_order_id: orderId,
            language: "en_US",
          }),
        );
      } catch (_) {
        // Un pedido sin despachar no tiene seguimiento: el pedido vale igual.
        order.packages = [];
      }
      tally.orders += 1;
      await keep([], [order]);
    } catch (error) {
      await keep([], [{ order_id: orderId, error: failure(error) }]);
    }
  });
  return tally;
}
