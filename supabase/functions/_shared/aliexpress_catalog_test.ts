import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  money,
  readAliExpress,
  readFreight,
  type ReadingList,
  readOrder,
  readProduct,
  readTracking,
  shapeOf,
} from "./aliexpress_catalog.ts";

const place = { country: "CL", currency: "CLP", language: "es_ES" };
const app = { key: "1", secret: "s" };

/** Con la forma de su documentación (1790), en pesos y con dos variantes. */
function product(over: Record<string, unknown> = {}) {
  return {
    rsp_code: 200,
    rsp_msg: "Call succeeds",
    result: {
      ae_item_sku_info_dtos: {
        ae_item_sku_info_d_t_o: [
          {
            sku_id: "111",
            sku_attr: "14:29#160mm 2 piezas",
            sku_price: "8500",
            offer_sale_price: "6800",
            currency_code: "CLP",
            price_include_tax: "true",
            sku_available_stock: 57,
            wholesale_price_tiers: {
              wholesale_price_tier: [{ min_quantity: "3", wholesale_price: '"6500"' }],
            },
            ae_sku_property_dtos: {
              ae_sku_property_d_t_o: [{
                sku_property_name: "Color",
                sku_property_value: "Negro",
                property_value_definition_name: "160mm 2 piezas",
                sku_image: "https://ae01.alicdn.com/kf/uno.jpg",
              }],
            },
          },
          {
            sku_id: "222",
            offer_sale_price: "7200",
            currency_code: "CLP",
            sku_available_stock: "4",
            ae_sku_property_dtos: [{ sku_property_name: "Color", sku_property_value: "180mm" }],
          },
        ],
      },
      ae_multimedia_info_dto: {
        image_urls: "https://ae01.alicdn.com/kf/a.jpg;https://ae01.alicdn.com/kf/b.jpg",
      },
      ae_item_base_info_dto: {
        subject: "Disco de freno  G3",
        product_status_type: "onSelling",
        avg_evaluation_rating: "4.8",
        sales_count: "1000+",
      },
      ae_item_properties: {
        ae_item_property: [{ attr_name: "Marca", attr_value: "TANKE" }, {
          attr_name: "",
          attr_value: "x",
        }],
      },
      ae_store_info: { store_id: 9, store_name: "TANKE Store" },
      ...over,
    },
  };
}
const freight = (options: unknown[]) => ({
  result: {
    msg: "Call succeeds",
    code: 200,
    success: true,
    delivery_options: { delivery_option_d_t_o: options },
  },
});

Deno.test("un monto se lee en su moneda y lo que no se entiende no es cero", () => {
  const cases: [unknown, string, number | null][] = [
    ["CLP3,500", "CLP", 3500],
    ["$ 3.500", "CLP", 3500],
    ["3500.00", "CLP", 3500],
    ["1365.5", "CLP", 1365.5],
    ["12.990", "CLP", 12990],
    ["US $172.71", "USD", 172.71],
    ['"5.78"', "USD", 5.78],
    ["1,234.56", "USD", 1234.56],
    ["1.234,56", "EUR", 1234.56],
    ["1,234", "USD", 1234],
    [0, "CLP", 0],
    ["", "CLP", null],
    ["gratis", "CLP", null],
    [null, "CLP", null],
    ["-5", "CLP", null],
  ];
  for (const [value, currency, expected] of cases) {
    assertEquals(money(value, currency), expected, String(value));
  }
});

Deno.test("la variante de siempre trae su precio, stock y las otras para elegir", () => {
  const [quote] = readProduct(product(), [{ item_id: "9", sku_id: "111", packs: 2 }], place);
  assertEquals(
    [
      quote.state,
      quote.price,
      quote.list_price,
      quote.price_has_tax,
      quote.stock,
      quote.variant,
      quote.photo_url,
      quote.store,
    ],
    [
      "ok",
      6800,
      8500,
      true,
      57,
      "Color: 160mm 2 piezas",
      "https://ae01.alicdn.com/kf/uno.jpg",
      "TANKE Store",
    ],
  );
  assertEquals(quote.title, "Disco de freno G3");
  assertEquals(quote.properties, { Marca: "TANKE" });
  assertEquals(quote.others, [{ sku_id: "222", variant: "Color: 180mm", price: 7200, stock: 4 }]);
  // Llevando tres rige el tramo; el de dos no.
  assertEquals(
    readProduct(product(), [{ item_id: "9", sku_id: "111", packs: 3 }], place)[0].price,
    6500,
  );
});

Deno.test("dice por qué no se puede volver a comprar", () => {
  const want = [{ item_id: "9", sku_id: "111", packs: 1 }];
  assertEquals(readProduct({ rsp_code: "605" }, want, place)[0].state, "item_gone");
  assertEquals(readProduct({ rsp_code: "602" }, want, place)[0].state, "not_shipped");
  assertEquals(
    readProduct(product(), [{ item_id: "9", sku_id: "333", packs: 1 }], place)[0].state,
    "sku_gone",
  );
  assertEquals(
    readProduct(product(), [{ item_id: "9", sku_id: "222", packs: 5 }], place)[0].state,
    "out_of_stock",
  );
  assertEquals(
    readProduct(
      product({ ae_item_base_info_dto: { product_status_type: "offline" } }),
      want,
      place,
    )[0].state,
    "item_gone",
  );
});

Deno.test("el envío más barato a Chile, y entre iguales el que llega antes", () => {
  const option = {
    code: "CAINIAO_STANDARD",
    company: "AliExpress standard shipping",
    shipping_fee_currency: "CLP",
    shipping_fee_cent: "2990",
    shipping_fee_format: "CLP2,990",
    free_shipping: false,
    mayHavePFS: false,
    min_delivery_days: 17,
    max_delivery_days: 34,
    ddpIncludeVATTax: "true",
  };
  const choice = { ...option, code: "CHOICE", free_shipping: true, max_delivery_days: 20 };
  const slow = { ...choice, code: "LENTO", max_delivery_days: 40 };
  const best = readFreight(freight([option, slow, choice]), place)!;
  assertEquals([best.shipping, best.shipping_code, best.days_min, best.days_max], [
    0,
    "CHOICE",
    17,
    20,
  ]);
  // Gratis desde un monto: se cobra, y se dice desde cuánto no.
  const over = readFreight(
    freight([{ ...option, mayHavePFS: true, free_shipping_threshold: "10000" }]),
    place,
  )!;
  assertEquals([over.shipping, over.free_over], [2990, 10000]);
  assertEquals(
    readFreight(freight([{ ...option, mayHavePFS: true, free_shipping_threshold: "0" }]), place)!
      .shipping,
    0,
  );
  // Si «cent» viniera en centavos, manda lo escrito.
  assertEquals(
    readFreight(freight([{ ...option, shipping_fee_cent: "299000" }]), place)!.shipping,
    2990,
  );
  assertEquals(
    readFreight({
      result: { msg: "DELIVERY_NOT_AVAILABLE_TO_YOUR_ADDRESS", code: 505, success: false },
    }, place),
    { state: "not_shipped" },
  );
});

Deno.test("un pedido hecho a mano se lee línea por línea", () => {
  const order = readOrder("8200000000000001", {
    result: {
      gmt_create: "2026-08-12 21:00:03",
      order_status: "FINISH",
      logistics_status: "BUYER_ACCEPT_GOODS",
      store_info: { store_id: 1, store_name: "TANKE Store" },
      user_order_amount: { amount: "40242", currency_code: "CLP" },
      child_order_list: {
        aeop_child_order_info: [{
          product_id: 1005008550283218,
          sku_id: "12000045667017391",
          product_name: "Disco",
          product_count: 5,
          actual_fee: { amount: "40242", currency_code: "CLP" },
          actual_shipping_fee: { amount: "0", currency_code: "CLP" },
          actual_tax_fee: { amount: "6425", currency_code: "CLP" },
        }],
      },
    },
  });
  assertEquals([order.status, order.total, order.currency, order.store], [
    "FINISH",
    40242,
    "CLP",
    "TANKE Store",
  ]);
  const [line] = order.lines as Record<string, unknown>[];
  assertEquals([line.item_id, line.sku_id, line.packs, line.paid, line.tax, line.shipping], [
    "1005008550283218",
    "12000045667017391",
    5,
    40242,
    6425,
    0,
  ]);
  const [parcel] = readTracking({
    result: {
      ret: true,
      data: {
        tracking_detail_line_list: {
          tracking_detail: [{
            mail_no: "LP00",
            carrier_name: "AliExpress standard shipping",
            eta_time_stamps: 1740273780000,
            detail_node_list: {
              detail_node: [
                { time_stamp: 1739900000000, tracking_name: "Salió" },
                { time_stamp: 1739928180000, tracking_name: "En Chile" },
              ],
            },
            package_item_list: {
              package_item: [{ item_id: 1005, quantity: 1, sku_desc: "Color:Negro" }],
            },
          }],
        },
      },
    },
  });
  assertEquals((parcel.last as { text: string }).text, "En Chile");
  assertEquals(parcel.eta, new Date(1740273780000).toISOString());
});

const envelope = (method: string, body: unknown) => ({
  [`${method.replaceAll(".", "_")}_response`]: body,
});
function answers(reply: (method: string, form: URLSearchParams, turn: number) => unknown) {
  const asked: string[] = [];
  const request = ((_url: string | URL | Request, init?: RequestInit) => {
    const form = new URLSearchParams(String(init?.body));
    const method = form.get("method")!;
    asked.push(method);
    const turn = asked.filter((entry) => entry === method).length;
    return Promise.resolve(new Response(JSON.stringify(reply(method, form, turn))));
  }) as typeof fetch;
  return { asked, request };
}
const list = (over: Partial<ReadingList> = {}): ReadingList => ({
  ...place,
  run: "r",
  variants: [
    { item_id: "9", sku_id: "111", packs: 2 },
    { item_id: "9", sku_id: "222", packs: 1 },
  ],
  orders: ["8200000000000001"],
  ...over,
});
const quick = { pause: () => Promise.resolve() };

Deno.test("una publicación se pide una vez aunque se quieran dos variantes", async () => {
  const kept: Record<string, unknown>[] = [];
  const { asked, request } = answers((method, form) => {
    if (method === "aliexpress.ds.product.get") {
      assertEquals([form.get("ship_to_country"), form.get("target_currency")], ["CL", "CLP"]);
      return envelope(method, product());
    }
    if (method === "aliexpress.ds.freight.query") {
      const query = JSON.parse(form.get("queryDeliveryReq")!);
      assertEquals([query.shipToCountry, query.productId, query.currency], ["CL", "9", "CLP"]);
      return envelope(
        method,
        freight([{
          code: "X",
          shipping_fee_currency: "CLP",
          shipping_fee_cent: "0",
          free_shipping: true,
        }]),
      );
    }
    return envelope(method, { result: { order_status: "FINISH" } });
  });
  const tally = await readAliExpress(
    list(),
    app,
    "uso",
    (quotes, orders) => {
      kept.push(...quotes as Record<string, unknown>[], ...orders as Record<string, unknown>[]);
      return Promise.resolve();
    },
    request,
    quick,
  );
  assertEquals(tally, { quotes: 2, orders: 1, failed: 0, error: null });
  assertEquals(asked.filter((method) => method === "aliexpress.ds.product.get").length, 1);
  assertEquals(kept.map((row) => row.state ?? row.status), ["ok", "ok", "FINISH"]);
  assertEquals(kept[0].shipping, 0);
});

Deno.test("la forma de una respuesta no dice qué trae", async () => {
  assertEquals(
    shapeOf({
      result: {
        price: "3500",
        rate: 4.8,
        currency: "CLP",
        free: "true",
        name: "Pastillas de freno",
        phone: "987654321",
        order_id: 8200000000000001,
        lines: [{ sku: "12000" }, { sku: "12001" }],
        none: null,
      },
    }),
    {
      result: {
        price: "3500",
        rate: 4.8,
        currency: "CLP",
        free: "true",
        name: "string:18",
        phone: "string:9",
        order_id: "number:16",
        lines: [{ sku: "12000" }, 2],
        none: null,
      },
    },
  );
  const looked: string[] = [];
  const { request } = answers((method) =>
    envelope(method, method === "aliexpress.ds.product.get" ? product() : { rsp_code: 605 })
  );
  await readAliExpress(
    list({
      orders: [],
      variants: [{ item_id: "9", sku_id: "111", packs: 1 }, {
        item_id: "8",
        sku_id: "111",
        packs: 1,
      }],
    }),
    app,
    "uso",
    () => Promise.resolve(),
    request,
    { ...quick, look: (method) => looked.push(method) },
  );
  assertEquals(looked.length, new Set(looked).size, "una vez por método");
  assert(looked.includes("aliexpress.ds.product.get"));
});

Deno.test("un tropiezo se repite una vez; sin el envío queda el precio y se dice", async () => {
  const kept: Record<string, unknown>[] = [];
  const { asked, request } = answers((method, _form, turn) => {
    if (method === "aliexpress.ds.product.get") {
      return turn === 1
        ? { type: "SYSTEM", code: "ApiCallLimit", message: "x", request_id: "r" }
        : envelope(method, product());
    }
    return {
      error_response: {
        code: "15",
        sub_code: "isv.invalid-parameter",
        sub_msg: "x",
        request_id: "r",
      },
    };
  });
  const tally = await readAliExpress(
    list({ orders: [], variants: [{ item_id: "9", sku_id: "111", packs: 1 }] }),
    app,
    "uso",
    (quotes) => {
      kept.push(...quotes as Record<string, unknown>[]);
      return Promise.resolve();
    },
    request,
    quick,
  );
  assertEquals(asked, [
    "aliexpress.ds.product.get",
    "aliexpress.ds.product.get",
    "aliexpress.ds.freight.query",
  ]);
  assertEquals([kept[0].state, kept[0].price, kept[0].shipping, kept[0].error], [
    "ok",
    6800,
    undefined,
    "isv.invalid-parameter",
  ]);
  assertEquals(tally.error, "isv.invalid-parameter");
});

Deno.test("sin autorización deja de preguntar y anota cada una", async () => {
  const kept: Record<string, unknown>[] = [];
  const { asked, request } = answers(() => ({
    type: "ISV",
    code: "IllegalAccessToken",
    message: "x",
    request_id: "r",
  }));
  const variants = ["1", "2", "3", "4", "5"].map((item_id) => ({ item_id, sku_id: "1", packs: 1 }));
  const tally = await readAliExpress(
    list({ variants }),
    app,
    "uso",
    (quotes, orders) => {
      kept.push(...quotes as Record<string, unknown>[], ...orders as Record<string, unknown>[]);
      return Promise.resolve();
    },
    request,
    quick,
  );
  assert(asked.length <= 3, `preguntó ${asked.length} veces`);
  assertEquals(kept.length, 6);
  assertEquals(kept.every((row) => row.error), true);
  assertEquals(tally.error, "IllegalAccessToken");
});
