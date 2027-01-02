export interface Way {
  id: string;
  units: number;
  /** Total con IVA, sin despacho. */
  list: number;
  shipping: number;
  /** Mínimo sin IVA. */
  freeOver: number | null;
  parcel: string | null;
  worry: number;
}

export interface Need {
  key: string;
  wanted: number;
  /** Lo que hay y lo que viene se vende antes de abrir el paquete nuevo. */
  ahead?: number;
  monthly: number;
  skip: number;
  must: boolean;
  ways: Way[];
}

export interface Coupon {
  code: string;
  over: number;
  off: number;
}

export interface Basket {
  ways: Record<string, string | null>;
  list: number;
  shipping: number;
  coupon: Coupon | null;
  pay: number;
  worry: number;
  spare: number;
  score: number;
  /** Pesos que faltan para financiar el carro. */
  overBudget: number;
}

interface Rules {
  tax: number;
  budget: number | null;
  holding: number;
  months: number;
}

interface Choice {
  id: string | null;
  list: number;
  group: number;
  freeAt: number;
  fee: number;
  cash: number;
  worry: number;
  skip: number;
  spare: number;
  score: number;
  rank: number;
}

interface Tier {
  coupon: Coupon | null;
  from: number;
  discount: number;
}

const byText = (a: string, b: string) => a < b ? -1 : a > b ? 1 : 0;

// Para contar el cupón se exige un margen del 0,1 % sobre el mínimo.
export function minimum(net: number, tax: number) {
  return Math.ceil(net * (tax * 100) * 1001 / 100_000);
}

// El despacho mantiene el redondeo a pesos netos.
export function freeShippingAt(net: number | null, tax: number) {
  return net === null ? Infinity : Math.ceil((net - 0.5) * tax);
}

function couponTiers(coupons: Coupon[], tax: number): Tier[] {
  const tiers: Tier[] = [{ coupon: null, from: 0, discount: 0 }];
  const ordered = [...coupons].sort((a, b) =>
    a.over - b.over || b.off - a.off || byText(a.code, b.code)
  );
  for (const coupon of ordered) {
    const discount = coupon.off * (tax * 100) / 100;
    // Al subir de tramo sigue disponible el descuento anterior.
    if (discount > tiers[tiers.length - 1].discount) {
      tiers.push({ coupon, from: minimum(coupon.over, tax), discount });
    }
  }
  return tiers;
}

function spareValue(need: Need, units: number, cheapest: Way, rules: Rules) {
  const extra = units - need.wanted;
  if (need.monthly <= 0 || extra <= 0) return 0;
  // El plazo corre desde hoy, aunque las primeras ventas consuman lo ya cubierto.
  const covered = Math.max(0, need.ahead ?? 0) + need.wanted;
  // En centésimos, el 3 % mensual no acumula error binario.
  const holding = 100 * rules.holding;
  let sold = 0, value = 0;
  for (let m = 1; m <= rules.months && sold < extra; m++) {
    // Acumular permite una salida cada dos meses si monthly es 0,5.
    const total = Math.min(extra, Math.max(0, Math.floor(m * need.monthly - covered)));
    value += (total - sold) * Math.max(0, 100 - m * holding);
    sold = total;
  }
  return value * cheapest.list / (100 * cheapest.units);
}

function prepare(needs: Need[], rules: Rules) {
  const groups = new Map<string, number>();
  const participants = new Map<string, Set<Need>>();
  const charged = new Set<string>();
  for (const need of needs) {
    for (const w of need.ways) {
      if (w.parcel === null) continue;
      if (!participants.has(w.parcel)) participants.set(w.parcel, new Set());
      participants.get(w.parcel)!.add(need);
      if (w.shipping && w.list < freeShippingAt(w.freeOver, rules.tax)) {
        charged.add(w.parcel);
      }
    }
  }
  // Una forma sin cargo igual puede completar el mínimo de otra.
  for (const name of charged) {
    if (participants.get(name)!.size > 1) groups.set(name, groups.size);
  }
  // El rango conserva el orden por clave e id aunque cambie el recorrido.
  let place = 1;
  const rows = [...needs].sort((a, b) => byText(b.key, a.key)).map((need) => {
    const ways = [...need.ways].sort((a, b) => byText(a.id, b.id));
    const cheapest = ways.reduce(
      (a, b) => b.list * a.units < a.list * b.units ? b : a,
      ways[0],
    );
    const choices: Choice[] = ways.map((way, index) => {
      const { id, list, parcel, worry } = way;
      const group = parcel === null ? -1 : groups.get(parcel) ?? -1;
      const freeAt = freeShippingAt(way.freeOver, rules.tax);
      const fee = list < freeAt ? way.shipping : 0;
      const cash = list + (group < 0 ? fee : 0);
      const spare = spareValue(need, way.units, cheapest, rules);
      return {
        id,
        list,
        group,
        freeAt,
        fee,
        cash,
        worry,
        spare,
        skip: 0,
        score: cash + worry - spare,
        rank: index * place,
      };
    });
    if (!need.must || !ways.length) {
      choices.push({
        id: null,
        list: 0,
        group: -1,
        freeAt: 0,
        fee: 0,
        cash: 0,
        worry: 0,
        spare: 0,
        skip: need.skip,
        score: need.skip,
        rank: ways.length * place,
      });
    }
    place *= choices.length;
    const alone = choices.slice(0, ways.length).sort((a, b) =>
      (a.list + a.fee) - (b.list + b.fee) || a.worry - b.worry ||
      a.rank - b.rank
    )[0] ?? choices[0];
    const priority = need.must ? Infinity : need.skip / Math.max(1, alone.list + alone.fee);
    return { key: need.key, alone, choices, priority };
  });
  rows.sort((a, b) => b.priority - a.priority || byText(a.key, b.key));
  return { rows, groupCount: groups.size };
}

interface Row {
  key: string;
  alone: Choice;
  choices: Choice[];
}

// Para cada mínimo del grupo basta recordar el mayor cargo aún vigente.
function memoKey(rows: Row[], sums: Float64Array, chosen: Choice[]) {
  if (!sums.length) return (list: number) => list;
  const levels = new Map<string, number>();
  const indices = new Map<Choice, number>();
  for (const { choices } of rows) {
    for (const c of choices) {
      if (c.group < 0 || !c.fee) continue;
      const key = c.group + "/" + c.freeAt;
      if (!levels.has(key)) levels.set(key, levels.size);
      indices.set(c, levels.get(key)!);
    }
  }
  const charges = new Float64Array(levels.size);
  return (list: number, depth: number) => {
    charges.fill(0);
    for (let i = 0; i < depth; i++) {
      const c = chosen[i];
      if (c.group < 0 || !c.fee || sums[c.group] >= c.freeAt) continue;
      const j = indices.get(c)!;
      charges[j] = Math.max(charges[j], c.fee);
    }
    return list + "/" + sums.join(",") + "/" + charges.join(",");
  };
}

// Cada factor da una cota válida. Más factores afinan la poda, no cambian el óptimo.
const forCoupon = [0.25, 0.5, 0.75, 1, 1.5, 2];
const forBudget = [0.125, 0.25, 0.5, 1, 2, 4, 8, 16];

// Todo subtotal alcanzable difiere del máximo en un múltiplo de este paso.
function gcd(a: number, b: number): number {
  while (b) [a, b] = [b, a % b];
  return a;
}

interface Bound {
  base: number;
  feeFactor: number;
  extra: number[][];
}

function bounds(
  rows: Row[],
  groupCount: number,
  hasCoupons: boolean,
  hasBudget: boolean,
) {
  return rows.map((_, depth) => {
    const left = rows.slice(depth);
    let maxList = 0, step = 0, worry = 0;
    const capacity = Array.from({ length: groupCount }, () => [] as number[]);
    for (const { choices } of left) {
      const max = Math.max(...choices.map((c) => c.list));
      maxList += max;
      worry += Math.min(...choices.map((c) => c.worry));
      for (const c of choices) step = gcd(step, max - c.list);
      for (let g = 0; g < groupCount; g++) {
        const options = choices.filter((c) => c.group === g);
        if (options.length) {
          capacity[g].push(Math.max(...options.map((c) => c.list)));
        }
      }
    }
    // Los mayores aportes dan el mínimo de formas para liberar el despacho.
    for (const amounts of capacity) {
      amounts.sort((a, b) => b - a);
      for (let j = 1; j < amounts.length; j++) amounts[j] += amounts[j - 1];
    }

    function bound(cost: (c: Choice) => number, feeFactor = 1): Bound {
      let base = 0;
      const extra = Array.from({ length: groupCount }, () => [] as number[]);
      for (const { choices } of left) {
        const cheapest = Math.min(...choices.map(cost));
        base += cheapest;
        for (let g = 0; g < groupCount; g++) {
          let price = Infinity;
          for (const c of choices) {
            if (c.group === g) price = Math.min(price, cost(c));
          }
          if (price !== Infinity) extra[g].push(price - cheapest);
        }
      }
      // Usar las alternativas más baratas subestima el costo de reunir el mínimo.
      for (const prices of extra) {
        prices.sort((a, b) => a - b);
        for (let j = 1; j < prices.length; j++) prices[j] += prices[j - 1];
      }
      return { base, feeFactor, extra };
    }

    return {
      maxList,
      step,
      worry,
      capacity,
      cash: bound((c) => c.cash),
      score: bound((c) => c.score),
      coupon: hasCoupons ? forCoupon.map((k) => bound((c) => c.score - k * c.list)) : [],
      budget: hasBudget ? forBudget.map((k) => bound((c) => c.score + k * c.cash, 1 + k)) : [],
    };
  });
}

type Total = Omit<Basket, "ways"> & { rank: number };

// Protege los empates y los medios pesos del error binario de las fracciones.
const tolerance = (a: number) => 32 * Number.EPSILON * Math.max(1, Math.abs(a));
const pesos = (amount: number) => Math.round(amount + tolerance(amount));
const compare = (a: number, b: number) => Math.abs(a - b) <= tolerance(b) ? 0 : a - b;

function better(
  excess: number,
  score: number,
  pay: number,
  worry: number,
  rank: number,
  best: Total,
) {
  return (excess - best.overBudget || compare(score, best.score) ||
    compare(pay, best.pay) || worry - best.worry || rank - best.rank) < 0;
}

export function bestBasket(needs: Need[], coupons: Coupon[], rules: Rules): {
  best: Basket;
  apart: Basket;
} {
  const { rows, groupCount } = prepare(needs, rules);
  const tiers = couponTiers(coupons, rules.tax);
  const rest = bounds(
    rows,
    groupCount,
    tiers.length > 1,
    rules.budget !== null,
  );
  const limit = rules.budget ?? Infinity;
  const excess = (pay: number) => Math.max(0, pesos(pay) - limit);
  const chosen: Choice[] = [];
  const subtotals = new Float64Array(groupCount);
  const fees = new Float64Array(groupCount);
  let winner: Total | undefined;
  let selection: Choice[] = [];

  const keyFor = memoKey(rows, subtotals, chosen);
  type Prefix = Pick<Choice, "score" | "cash" | "worry" | "rank">;
  const seen = rows.map(() => new Map<string | number, Prefix>());
  // Por id se evitan empates repetidos. Con envíos compartidos conviene partir por costo.
  if (groupCount > 0) {
    for (const row of rows) {
      row.choices.sort((a, b) =>
        a.score - b.score || a.cash - b.cash || a.worry - b.worry ||
        a.rank - b.rank
      );
    }
  }

  function shipping(depth: number, bound?: Bound) {
    if (!groupCount) return 0;
    fees.fill(-1);
    let amount = 0;
    let slots = 0, base = 0, loss = Infinity;
    for (let i = 0; i < depth; i++) {
      const { group: g, fee, freeAt } = chosen[i];
      if (g < 0 || !fee) continue;
      const gap = freeAt - subtotals[g];
      if (gap <= 0) continue;
      let price = fee;
      if (bound) {
        // O se paga el despacho o se eligen más formas de este grupo.
        const capacity = rest[depth].capacity[g];
        let j = 0;
        while (j < capacity.length && capacity[j] < gap) j++;
        price = Math.min(fee * bound.feeFactor, bound.extra[g][j] ?? Infinity);
        if (fees[g] < 0) {
          base += price;
          if (price < fee * bound.feeFactor) {
            slots += j + 1;
            loss = Math.min(loss, (fee * bound.feeFactor - price) / (j + 1));
          }
        }
      }
      if (price > fees[g]) {
        amount += price - Math.max(0, fees[g]);
        fees[g] = price;
      }
    }
    // Si faltan necesidades para completar todos los envíos, alguno se paga.
    const short = slots - (rows.length - depth);
    return short > 0 ? Math.max(amount, base + short * loss) : amount;
  }

  function visit(
    i: number,
    list: number,
    cash: number,
    worry: number,
    skip: number,
    spare: number,
    rank: number,
  ) {
    const left = rest[i];
    const score = cash + worry + skip - spare;
    let t = tiers.length - 1;
    while (tiers[t].from > list + (left?.maxList ?? 0)) t--;

    if (!left) {
      const { coupon, discount } = tiers[t];
      const paid = cash + shipping(i);
      const pay = paid - discount;
      const total = pay + worry + skip - spare;
      const overBudget = excess(pay);
      if (!winner || better(overBudget, total, pay, worry, rank, winner)) {
        winner = {
          list,
          shipping: paid - list,
          coupon,
          pay,
          worry,
          spare,
          score: total,
          overBudget,
          rank,
        };
        selection = chosen.slice();
      }
      return;
    }

    if (winner) {
      const minCash = left.cash.base +
        (limit === Infinity ? 0 : shipping(i, left.cash));
      let possible = false;
      for (; t >= 0; t--) {
        const { from, discount } = tiers[t];
        const gap = from - list;
        const missing = left.step ? gap + (left.maxList - gap) % left.step : left.maxList;
        const pay = cash + Math.max(minCash, missing) - discount;
        const over = excess(pay);
        if (over > winner.overBudget) continue;
        if (over < winner.overBudget) {
          possible = true;
          break;
        }
        let bound = left.score;
        let floor = bound.base;
        // Restar k × lista y devolver sólo k × mínimo da una cota inferior.
        if (missing > 0) {
          for (let j = 0; j < left.coupon.length; j++) {
            const value = left.coupon[j].base + forCoupon[j] * missing;
            if (value > floor) {
              floor = value;
              bound = left.coupon[j];
            }
          }
        }
        if (limit !== Infinity) {
          // El pago final admite menos de medio peso extra antes del redondeo.
          const room = limit + winner.overBudget + 0.5 - cash + discount;
          for (let j = 0; j < left.budget.length; j++) {
            const value = left.budget[j].base - forBudget[j] * room;
            if (value > floor) {
              floor = value;
              bound = left.budget[j];
            }
          }
        }
        const low = score + floor - discount;
        if (
          compare(low, winner.score) <= 0 &&
          better(
            over,
            low + shipping(i, bound),
            pay,
            worry + left.worry,
            rank,
            winner,
          )
        ) {
          possible = true;
          break;
        }
        if (gap <= 0) break;
      }
      if (!possible) return;
    }

    const key = keyFor(list, i);
    const saved = seen[i].get(key);
    // Con tope, una compra parcial de mejor puntaje puede dejar menos caja.
    if (saved && (limit === Infinity || saved.cash <= cash)) {
      const order = compare(score, saved.score) || cash - saved.cash ||
        worry - saved.worry || rank - saved.rank;
      if (order >= 0) return;
    }
    // El límite sólo afecta cuántos resultados reutilizamos.
    if (saved || seen[i].size < 4096) {
      seen[i].set(key, { score, cash, worry, rank });
    }

    for (const c of rows[i].choices) {
      chosen[i] = c;
      if (c.group >= 0) subtotals[c.group] += c.list;
      visit(
        i + 1,
        list + c.list,
        cash + c.cash,
        worry + c.worry,
        skip + c.skip,
        spare + c.spare,
        rank + c.rank,
      );
      if (c.group >= 0) subtotals[c.group] -= c.list;
    }
  }

  function result(picks: Choice[], total: Total): Basket {
    return {
      ways: Object.fromEntries(rows.map((r, i) => [r.key, picks[i].id])),
      list: total.list,
      shipping: total.shipping,
      coupon: total.coupon,
      pay: pesos(total.pay),
      worry: total.worry,
      spare: pesos(total.spare),
      score: pesos(total.score),
      overBudget: total.overBudget,
    };
  }

  visit(0, 0, 0, 0, 0, 0, 0);
  const separate = rows.map((r) => r.alone);
  const sum = (f: (c: Choice) => number) => separate.reduce((v, c) => v + f(c), 0);
  const list = sum((c) => c.list);
  const freight = sum((c) => c.fee);
  const pay = list + freight;
  const worry = sum((c) => c.worry);
  const spare = sum((c) => c.spare);
  const apart = result(separate, {
    list,
    shipping: freight,
    coupon: null,
    pay,
    worry,
    spare,
    score: pay + worry + sum((c) => c.skip) - spare,
    overBudget: excess(pay),
    rank: 0,
  });
  return { best: result(selection, winner!), apart };
}
