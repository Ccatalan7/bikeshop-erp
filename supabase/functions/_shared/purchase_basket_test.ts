import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { type Basket, bestBasket, type Coupon, type Need, type Way } from "./purchase_basket.ts";

const rules = { tax: 1.19, budget: null, holding: 0.03, months: 4 };
const coupon = { code: "CLNY02", over: 15_000, off: 2_000 };

function way(id: string, list: number, changes: Partial<Way> = {}): Way {
  return {
    id,
    list,
    units: 1,
    shipping: 0,
    freeOver: null,
    parcel: null,
    worry: 0,
    ...changes,
  };
}

function need(key: string, ways: Way[], changes: Partial<Need> = {}): Need {
  return { key, ways, wanted: 1, monthly: 1, skip: 0, must: true, ...changes };
}

Deno.test("discos y pastillas: $14.900 o $15.100 netos", () => {
  const { best, apart } = bestBasket(
    [
      need("discos", [way("G3", 9_639)]),
      need("pastillas", [way("5900", 7_021), way("6100", 7_259)]),
      need("otro", [way("900", 1_071)]),
    ],
    [coupon],
    rules,
  );
  assertEquals(apart.ways.pastillas, "5900");
  assertEquals(apart.pay, 17_731);
  assertEquals(best.ways.pastillas, "6100");
  assertEquals(best.list, 17_969);
  assertEquals(best.coupon, coupon);
  assertEquals(best.pay, 15_589);
  assertEquals(apart.pay - best.pay, 2_142);
});

Deno.test("un paquete más grande alcanza el cupón aunque no roten los dos pares extra", () => {
  const { best, apart } = bestBasket(
    [
      need("B01", [
        way("8 pares", 15_000, { units: 8 }),
        way("10 pares", 16_000, { units: 10 }),
      ], { wanted: 8, monthly: 0 }),
      need("otro", [way("a", 2_000)]),
    ],
    [coupon, { code: "menor", over: 10_000, off: 500 }],
    rules,
  );
  assertEquals(apart.ways.B01, "8 pares");
  assertEquals(best.ways.B01, "10 pares");
  assertEquals(best.coupon, coupon);
  assertEquals(best.spare, 0);
  assertEquals(best.pay, 15_620);
});

Deno.test("el margen del 0,1 % rige sólo para el cupón, sin contar el despacho", () => {
  const offer = { code: "neto", over: 1_003, off: 100 };
  const price = (list: number) =>
    bestBasket(
      [
        need("x", [way("a", list, { shipping: 200, freeOver: 1_003 })]),
      ],
      [offer],
      rules,
    ).best;
  // Con $1.193 se redondea a favor del despacho. El cupón exige $1.194,76357.
  assertEquals(price(1_193).coupon, null);
  assertEquals(price(1_193).shipping, 0);
  assertEquals(price(1_192).coupon, null);
  assertEquals(price(1_192).pay, 1_392);
  assertEquals(price(1_194).coupon, null);
  assertEquals(price(1_195).coupon, offer);
  assertEquals(price(1_195).pay, 1_076);
});

Deno.test("un peso bajo el margen cambia el carro incluso si alcanzaba el mínimo anterior", () => {
  const big = { ...coupon, over: 100_000 };
  const needs = [need("piola", [way("justa", 119_118), way("otra", 119_119)])];
  const result = bestBasket(needs, [big], rules);
  assertEquals(result.best.ways.piola, "otra");
  assertEquals(result.best.pay, 116_739);
  assertEquals(result, bruteForce(needs, [big], null));
});

Deno.test("un solo despacho por grupo, con mínimo común y tarifas distintas", () => {
  const shared = { parcel: "tienda", freeOver: 9_000 };
  const a = need("a", [way("a", 5_000, { ...shared, shipping: 2_000 })]);
  const b = need("b", [way("b", 5_710, { ...shared, shipping: 3_000 })]);
  const { best, apart } = bestBasket([a, b], [], rules);
  assertEquals(apart.shipping, 5_000);
  assertEquals(best.shipping, 0);
  const c = need("c", [way("c", 4_000, { ...shared, shipping: 2_500 })]);
  assertEquals(bestBasket([a, c], [], rules).best.shipping, 2_500);
  const d = need("d", [way("d", 6_000, { parcel: "tienda", shipping: 800 })]);
  assertEquals(bestBasket([b, d], [], rules).best.shipping, 800);
});

Deno.test("dos subtotales iguales pueden dejar distintos mínimos de despacho", () => {
  const shared = { parcel: "tienda", shipping: 2_000 };
  const { best } = bestBasket(
    [
      need("a", [
        way("x", 5_000, { ...shared, freeOver: 10_000 }),
        way("y", 5_000, { ...shared, freeOver: 9_000, worry: 50 }),
      ]),
      need("b", [way("b", 5_710, { parcel: "tienda" })]),
    ],
    [],
    rules,
  );
  assertEquals(best.ways.a, "y");
  assertEquals(best.shipping, 0);
  assertEquals(best.score, 10_760);
});

Deno.test("una alternativa más cara libera el envío de otra necesidad", () => {
  const parcel = "juntas";
  const { best } = bestBasket(
    [
      need("a", [
        way("a", 5_000, { parcel, shipping: 1_000, freeOver: 9_000 }),
      ]),
      need("b", [way("sola", 5_500), way("junta", 5_800, { parcel })]),
      need("c", [way("c", 1_000, { shipping: 300 })]),
      need("d", [way("d", 1_000, { shipping: 400 })]),
    ],
    [],
    rules,
  );
  assertEquals(best.ways.b, "junta");
  assertEquals(best.shipping, 700);
});

Deno.test("sin formas se registra la pérdida aun si la espera un trabajo", () => {
  const { best, apart } = bestBasket(
    [need("sin", [], { skip: 9_000 })],
    [],
    rules,
  );
  assertEquals(best.ways, { sin: null });
  assertEquals(best.pay, 0);
  assertEquals(best.score, 9_000);
  assertEquals(best, apart);
  assertEquals(bestBasket([], [coupon], rules).best.ways, {});
});

Deno.test("conviene omitir una reposición si el riesgo supera lo que deja", () => {
  const { best, apart } = bestBasket(
    [
      need("extra", [way("e", 800, { worry: 300 })], {
        must: false,
        skip: 1_000,
      }),
    ],
    [],
    rules,
  );
  assertEquals(best.ways.extra, null);
  assertEquals(best.score, 1_000);
  assertEquals(apart.pay, 800);
  assertEquals(apart.score, 1_100);
});

Deno.test("tope de plata: dos compras juntas superan a la de mejor skip por peso", () => {
  const { best, apart } = bestBasket(
    [
      need("A", [way("a", 6)], { must: false, skip: 13 }),
      need("B", [way("b", 5)], { must: false, skip: 10 }),
      need("C", [way("c", 5)], { must: false, skip: 10 }),
    ],
    [],
    { ...rules, budget: 10 },
  );
  assertEquals(best.ways, { A: null, B: "b", C: "c" });
  assertEquals(best.pay, 10);
  assertEquals(best.score, 23);
  assertEquals(best.overBudget, 0);
  assertEquals(apart.overBudget, 6);
});

Deno.test("si lo obligatorio excede el tope, se minimiza el faltante", () => {
  const urgent = need("urgente", [
    way("a", 17_000, { worry: 300 }),
    way("b", 17_100),
  ]);
  const extra = need("extra", [way("e", 1_000)], { must: false, skip: 0 });
  const limited = { ...rules, budget: 15_000 };
  const { best } = bestBasket([urgent, extra], [], limited);
  assertEquals(best.ways, { urgente: "a", extra: null });
  assertEquals(best.overBudget, 2_000);
  // El cupón puede hacer que agregar algo reduzca el exceso.
  const rescued = bestBasket([urgent, extra], [coupon], limited).best;
  assertEquals(rescued.ways.extra, "e");
  assertEquals(rescued.pay, 15_620);
  assertEquals(rescued.overBudget, 620);
});

Deno.test("sobrantes al menor costo unitario, hasta el cuarto mes", () => {
  const n = need("pares", [
    way("6", 6_000, { units: 6 }),
    way("10", 8_000, { units: 10, worry: 5_000 }),
  ]);
  const { best } = bestBasket([n], [], rules);
  assertEquals(best.ways.pares, "6");
  assertEquals(best.spare, 2_184); // $800 × (0,94 + 0,91 + 0,88).
  assertEquals(best.score, 3_816);
  const slow = bestBasket([{ ...n, monthly: 0.5 }], [], rules).best;
  assertEquals(slow.spare, 704);
});

Deno.test("la existencia, lo que viene y lo pedido consumen los mismos ocho meses", () => {
  const box = need("pares", [way("6", 6_000, { units: 6 })], { wanted: 2 });
  const value = (ahead: number, monthly = 1) =>
    bestBasket([{ ...box, ahead, monthly }], [], { ...rules, months: 8 }).best.spare;
  assertEquals(value(2), 3_220); // Meses 5, 6, 7 y 8.
  assertEquals(value(5), 760);
  assertEquals(value(6), 0);
  assertEquals(value(1, 0.5), 760);
  assertEquals(value(2, 0.5), 0);
  assertEquals(value(1, 4), 970 + 3 * 940);
});

Deno.test("con stock para ocho meses el paquete grande pierde su ventaja", () => {
  const choices = [way("justo", 1_000), way("dos", 1_500, { units: 2 })];
  const choose = (ahead: number) =>
    bestBasket([need("piola", choices, { ahead })], [], { ...rules, months: 8 }).best;
  assertEquals(choose(0).ways.piola, "dos");
  assertEquals(choose(8).ways.piola, "justo");
});

Deno.test("el redondeo final conserva las fracciones del cupón y de los sobrantes", () => {
  const { best } = bestBasket(
    [
      need("p", [way("tres", 1_000, { units: 3 })], { wanted: 2 }),
    ],
    [{ code: "dos", over: 100, off: 2 }],
    rules,
  );
  assertEquals(best.pay, 998);
  assertEquals(best.spare, 303);
  assertEquals(best.score, 694);
});

Deno.test("un sobrante grande de medio peso se redondea hacia arriba", () => {
  const { best } = bestBasket(
    [need("x", [way("5", 300_000_250, { units: 5 })])],
    [],
    rules,
  );
  assertEquals(best.spare, 163_800_137);
  assertEquals(best.score, 136_200_114);
});

Deno.test("el riesgo, los sobrantes y el envío no aumentan el subtotal del cupón", () => {
  const { best } = bestBasket(
    [
      need("a", [way("a", 17_849, { worry: 500, units: 2, shipping: 2_500 })]),
    ],
    [coupon],
    rules,
  );
  assertEquals(best.coupon, null);
  assertEquals(best.pay, 20_349);
});

Deno.test("dos cupones equivalentes se resuelven por código sin tocar la entrada", () => {
  const coupons = [{ ...coupon, code: "Z" }, { ...coupon, code: "A" }];
  const needs = [need("a", [way("a", 17_868)])];
  const { best } = bestBasket(needs, coupons, rules);
  assertEquals(best.coupon?.code, "A");
  assertEquals(best.pay, 15_488);
  assertEquals(coupons[0].code, "Z");
});

Deno.test("empates por pago, preocupación e id, independientes del orden de entrada", () => {
  const rows = [
    need("pago", [way("a", 1_100), way("b", 1_000, { worry: 100 })]),
    need("riesgo", [way("a", 200, { units: 2, worry: 94 }), way("b", 200)]),
    need("id", [way("z", 500), way("a", 500)]),
  ];
  const copy = structuredClone(rows);
  const result = bestBasket(rows, [], rules);
  assertEquals(rows, copy);
  assertEquals(result.best.ways, { pago: "b", riesgo: "b", id: "a" });
  const reverse = rows.reverse().map((n) => ({ ...n, ways: n.ways.reverse() }));
  assertEquals(bestBasket(reverse, [], rules), result);
});

// 840 es múltiplo de 1 a 8. Así el oráculo calcula hasta los sobrantes en enteros.
function bruteForce(needs: Need[], coupons: Coupon[], budget: number | null, months = 4) {
  const scale = 840 * 100;
  const pesos = (n: number) => Math.round(n / scale);
  const reaches = (list: number, over: number) => list * 100_000 >= over * 119_119;
  const fee = (w: Way, sum = w.list) =>
    w.freeOver !== null && sum * 200 >= (2 * w.freeOver - 1) * 119 ? 0 : w.shipping;
  const rows = [...needs].sort((a, b) => a.key.localeCompare(b.key));

  function quote(picks: (Way | null)[], apart: boolean): Basket {
    let list = 0, worry = 0, skip = 0, spare = 0, shipping = 0;
    const groups = new Map<string, Way[]>();
    const ways: Basket["ways"] = {};
    for (const [i, n] of rows.entries()) {
      const w = picks[i];
      ways[n.key] = w?.id ?? null;
      if (!w) {
        skip += n.skip;
        continue;
      }
      list += w.list;
      worry += w.worry;
      const unit = Math.min(...n.ways.map((x) => x.list * 840 / x.units));
      for (let j = 1; j <= w.units - n.wanted; j++) {
        const month = Math.ceil(((n.ahead ?? 0) + n.wanted + j) / n.monthly);
        if (month <= months) spare += unit * (100 - 3 * month);
      }
      if (apart || w.parcel === null) shipping += fee(w);
      else groups.set(w.parcel, [...(groups.get(w.parcel) ?? []), w]);
    }
    for (const group of groups.values()) {
      const sum = group.reduce((s, w) => s + w.list, 0);
      shipping += Math.max(...group.map((w) => fee(w, sum)));
    }
    const coupon = apart ? null : coupons.filter((c) => reaches(list, c.over))
      .sort((a, b) => b.off - a.off || a.over - b.over || a.code.localeCompare(b.code))[0] ?? null;
    const pay = (list + shipping) * scale - (coupon?.off ?? 0) * 119 * 840;
    const score = pay + (skip + worry) * scale - spare;
    const overBudget = Math.max(0, pesos(pay) - (budget ?? Infinity));
    return {
      ways,
      list,
      shipping,
      coupon,
      pay,
      worry,
      spare,
      score,
      overBudget,
    };
  }

  const finish = (b: Basket) => ({
    ...b,
    pay: pesos(b.pay),
    spare: pesos(b.spare),
    score: pesos(b.score),
  });
  const alone = rows.map((n) =>
    [...n.ways].sort((a, b) =>
      a.list + fee(a) - b.list - fee(b) || a.worry - b.worry ||
      a.id.localeCompare(b.id)
    )[0] ?? null
  );
  // El producto cartesiano ya queda en orden de desempate por clave e id.
  let carts: (Way | null)[][] = [[]];
  for (const n of rows) {
    const choices: (Way | null)[] = [...n.ways].sort((a, b) => a.id.localeCompare(b.id));
    if (!n.must || !choices.length) choices.push(null);
    carts = carts.flatMap((c) => choices.map((w) => [...c, w]));
  }
  const best =
    carts.map((c) => quote(c, false)).sort((a, b) =>
      a.overBudget - b.overBudget || a.score - b.score || a.pay - b.pay ||
      a.worry - b.worry
    )[0];
  return { best: finish(best), apart: finish(quote(alone, true)) };
}

function generator(seed: number) {
  return (n: number) => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return Math.floor(seed * n / 2 ** 32);
  };
}

Deno.test("coincide con fuerza bruta en 500 compras a cuatro meses y 500 a ocho", () => {
  const random = generator(0xB01);
  for (let trial = 0; trial < 1_000; trial++) {
    const budget = trial % 3 ? random(6000) : null;
    const months = trial < 500 ? 4 : 8;
    const rules = { tax: 1.19, holding: 0.03, months, budget };
    const needs = Array.from({ length: 1 + random(5) }, (_, i): Need => {
      const wanted = 1 + random(3);
      return {
        key: String(5 - i),
        must: !!random(2),
        wanted,
        ahead: months === 4 ? undefined : random(8),
        monthly: random(7) / 2,
        skip: random(20) * 200,
        ways: Array.from({ length: random(8) ? 1 + random(4) : 0 }, (_, j) => ({
          id: String(4 - j),
          units: wanted + random(6),
          list: 100 + random(20) * 119,
          worry: random(6) * 20,
          shipping: random(8) * 100,
          parcel: [null, "a", "b"][random(3)],
          freeOver: random(3) ? random(7) * 500 : null,
        })),
      };
    });
    const coupons = Array.from({ length: random(5) }, (_, i) => ({
      code: String(4 - i),
      over: 500 + random(9) * 500,
      off: 1 + random(5) * 100,
    }));
    const expected = bruteForce(needs, coupons, budget, months);
    assertEquals(bestBasket(needs, coupons, rules), expected, `Caso ${trial}`);
  }
});

Deno.test("un millón de combinaciones en menos de medio segundo", () => {
  const needs = Array.from({ length: 9 }, (_, i) => {
    const ways = Array.from(
      { length: i < 6 ? 5 : 4 },
      (_, j) => way(String(j), 1_900 + 50 * j),
    );
    return need(String(i), ways);
  });
  assertEquals(needs.reduce((n, r) => n * r.ways.length, 1), 1_000_000);
  const start = performance.now();
  const { best } = bestBasket(needs, [coupon], rules);
  const elapsed = performance.now() - start;
  assertEquals(best.list, 17_900);
  assertEquals(best.pay, 15_520);
  assert(elapsed < 500, `Demoró ${elapsed} ms`);
});

Deno.test("14 necesidades × 8 formas, ocho grupos de envío y dos cupones en menos de 500 ms", () => {
  const random = generator(34543);
  const needs = Array.from(
    { length: 14 },
    (_, i) =>
      need(
        String(i),
        Array.from({ length: 8 }, (_, j) =>
          way(String(j), 2_200 + random(1_100), {
            parcel: String(j),
            shipping: 2_200,
            freeOver: 9_000,
            worry: random(400),
          })),
      ),
  );
  const coupons = [coupon, { code: "CLNY04", over: 30_000, off: 4_000 }];
  const start = performance.now();
  const { best } = bestBasket(needs, coupons, rules);
  const elapsed = performance.now() - start;
  assertEquals(best.score, 32_405);
  assertEquals(best.pay, 30_994);
  assert(elapsed < 500, `Demoró ${elapsed} ms`);
});

Deno.test("14 necesidades opcionales × 8 formas con presupuesto y muchos empates", () => {
  const needs = Array.from({ length: 14 }, (_, i) =>
    need(
      String(i),
      // Aunque traigan grupo, todos tienen despacho gratuito.
      Array.from(
        { length: 8 },
        (_, j) => way(String(j), 1_000 + 10 * j, { parcel: String(j) }),
      ),
      { must: false, skip: 3_000 },
    ));
  const start = performance.now();
  const { best } = bestBasket(needs, [], { ...rules, budget: 7_470 });
  const elapsed = performance.now() - start;
  assertEquals(best.pay, 7_000);
  assertEquals(best.score, 28_000);
  assert(elapsed < 500, `Demoró ${elapsed} ms`);
});
