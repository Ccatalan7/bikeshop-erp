import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import { checkDataQuery } from "./data_query.ts";
import { SearchPrivacy } from "./search_privacy.ts";

function checkBoth(guard: SearchPrivacy, permitted: string[], privateValues: string[]) {
  for (const destination of ["web", "supplier"] as const) {
    for (const text of permitted) assertEquals(guard.rejection(text, destination), undefined, text);
    for (const text of privateValues) {
      const reason = guard.rejection(text, destination);
      assert(reason && !reason.includes(text), text);
      assertStringIncludes(reason, "Quita");
    }
  }
}

Deno.test("las dos salidas conservan las restricciones estáticas incluso sin lecturas", () => {
  checkBoth(new SearchPrivacy(), [
    "camara 29",
    "cadena CN-HG601 11v",
    "costo de envío",
    "precio marca 2.35",
  ], [
    "prueba@example.invalid",
    "teléfono +56 9 1234 5678",
    "12.345.678-9",
    "FV-07777",
    "https://example.invalid",
    "token=NOESUNACREDENCIAL",
    "calle Ficticia 123",
    "00000000-0000-4000-8000-000000000000",
    "saldo interno $900",
    "margen 12%",
    "costo de compra 900",
  ]);
});

Deno.test("los campos personales y financieros se quedan en la corrida, los productos quedan disponibles", () => {
  const guard = new SearchPrivacy();
  guard.remember("search_inventory", [{
    name: "Cadena de muestra",
    brand: "Marca pública",
    cost: 12345,
    marginPercent: 29,
    price: 23456,
  }]);
  guard.remember("search_customers", [{ name: "Compradóra Imaginaria" }]);
  guard.remember("workshop_view", [{
    customerName: "Cliente Sintético",
    assignedTechnicianName: "Técnica Inventada",
  }]);
  guard.remember("search_tasks", [{ assigneeName: "Asignado Ficticio" }]);
  guard.remember("analyze_cash_and_receivables", [{ invoiceListBalance: 89765 }]);
  guard.remember("rank_purchase_suppliers", [{ averageLandedUnitCostNet: 1234.56 }]);
  guard.remember("check_available_funds", [{
    cash: 13579,
    coming: ["2020-01-01|ejemplo|97531|estimado"],
  }]);
  guard.remember("build_purchase_scenarios", [{
    historicalSubtotals: [{ historicalLandedSubtotalNet: 76543 }],
    lines: [{ projectedGrossMarginRatio: 0.375 }],
  }]);
  checkBoth(guard, [
    "Cadena de muestra 29",
    "Marca pública",
    "precio $23.456",
    "HG-12345",
    "cadenas 11v",
    "precio por 29 unidades",
  ], [
    "cadena COMPRADORA imaginaria",
    "repuesto para sintético",
    "técnica INVENTADA",
    "Fictício",
    "$12.345",
    "artículo 12345",
    "12 345 pesos",
    "pieza 89,765",
    "precio 1.234,56",
    "valor 29%",
    "87 mm 37,5 %",
    "0.375",
    "13.579",
    "$97.531",
    "76543",
  ]);
  checkBoth(new SearchPrivacy(), ["12345", "Compradora Imaginaria"], []);
});

Deno.test("las columnas renombradas conservan el origen con un join y una subconsulta", async () => {
  const sql = await checkDataQuery(
    "with base as (select c.name as persona, p.name as producto, p.cost as importe from customers c join products p on true) select persona as dato, producto, sum(importe) as monto from base group by persona,producto",
  );
  assert(sql.ok);
  const guard = new SearchPrivacy();
  guard.rememberQuery(
    [{ dato: "Compradora Imaginaria", producto: "Cadena ligera", monto: 32654 }],
    sql,
  );
  const board = await checkDataQuery("select * from workshop_board_v1()");
  assert(board.ok);
  guard.rememberQuery([{
    customer: "Ejemplo Uno",
    technician: "Mecánica Ficticia",
    balance: 14973,
  }], board);
  checkBoth(guard, ["precio cadena ligera", "Cadena CN-HG601"], [
    "compradora",
    "32.654",
    "ejemplo uno",
    "ficticia",
    "14.973",
  ]);
});

Deno.test("una columna de producto y otra de cliente pueden llamarse name, y el costo puede venir de JSON", async () => {
  const sql = await checkDataQuery(
    "select c.name, p.name as modelo, i.items -> 0 ->> 'cost' as valor from customers c join sales_invoices i on true join products p on true",
  );
  assert(sql.ok);
  const guard = new SearchPrivacy();
  guard.rememberQuery([{ name: "Persona Ficticia", modelo: "Cadena ligera", valor: "61234" }], sql);
  checkBoth(guard, ["precio Cadena ligera"], ["ficticia", "61.234"]);
});

Deno.test("cortes y textos compactos distinguen la persona, la bicicleta y el importe", () => {
  const guard = new SearchPrivacy();
  guard.remember("list_today", [{ what: "Falta aprobación · Sintética · Marca Pública · PG-42" }, {
    what: "Inventado retira su bicicleta · Marca Pública · debe $87.654",
  }]);
  guard.remember("analyze_sales_period", [{
    topCustomers: "Persona Ilustrativa 1.111 (1) · Compradora Imaginaria 222 (2)",
  }]);
  guard.rememberCut({
    measure: "margin",
    by: "customer",
    start: "2020-01-01",
    end: "2020-01-02",
    unit: "clp",
    rows: [{ label: "Nombre Ficticio", value: 27531, parts: [17531] }],
    filters: [],
    records: [],
    series: [],
  });
  checkBoth(guard, ["Marca Pública", "precio bicicleta"], [
    "sintetica",
    "inventado",
    "ilustrativa",
    "imaginaria",
    "ficticio",
    "$27.531",
    "17531",
    "87.654",
  ]);
});
