import { assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import {
  type AnswerPiece,
  AnswerPieceEvidence,
  answerPiecesRule,
  finishAnswerPieces,
  parsePiecesHeader,
  withoutPieceData,
} from "./answer_pieces.ts";
import type { AgentToolResultEnvelope, JsonObject } from "./contracts.ts";

// Lo que la app dibuja dentro de la respuesta (2026-12-16). Datos inventados.

const all: ReadonlySet<AnswerPiece> = new Set(
  ["opciones", "grafico", "mensaje", "pedido", "hoy"] as const,
);

function read(items: JsonObject[], status: AgentToolResultEnvelope["status"] = "success") {
  return {
    authorityTenantId: "11111111-1111-4111-8111-111111111111",
    asOf: "2026-08-11T12:00:00Z",
    status,
    items,
    resultCount: items.length,
    hasMore: false,
    totalMatches: items.length,
  } as AgentToolResultEnvelope;
}

function sales(basis: "issued" | "collected", from: string, amounts: number[]): JsonObject {
  const start = new Date(`${from}T12:00:00Z`);
  return {
    basis,
    chart: `${basis === "issued" ? "ventas" : "cobros"}-${from}`,
    chartUnit: "day",
    chartPoints: amounts.map((amount, index) => {
      const day = new Date(start.getTime() + index * 86_400_000).toISOString().slice(0, 10);
      return `${day}|${amount}`;
    }),
  };
}

function evidence(...reads: [string, JsonObject[], JsonObject?][]): AnswerPieceEvidence {
  const found = new AnswerPieceEvidence();
  for (const [tool, items, args] of reads) {
    found.record(tool, read(items), args ?? {}, JSON.stringify({ items }));
  }
  return found;
}

const chartIn = (text: string) =>
  JSON.parse(/```grafico\n(.*)\n```/.exec(text)?.[1] ?? "null") as JsonObject | null;

Deno.test("the app says what it draws, and anything else is ignored", () => {
  assertEquals([...parsePiecesHeader("opciones, grafico,borrar_todo")], ["opciones", "grafico"]);
  assertEquals([...parsePiecesHeader(null)], []);
  assertEquals([...parsePiecesHeader("x".repeat(201))], []);
  assertEquals(answerPiecesRule(new Set()), "");
  assertEquals(answerPiecesRule(new Set(["hoy"] as const)).includes("opciones"), false);
});

Deno.test("where a document number opens its record, asking for a link is writing the number", () => {
  assertEquals([...parsePiecesHeader("documentos,opciones")], ["documentos", "opciones"]);
  assertStringIncludes(answerPiecesRule(new Set(["documentos"] as const)), "GTO-01171");
  // Una app que todavía no los abre no recibe la regla: prometería un toque que no hace nada.
  assertEquals(answerPiecesRule(all).includes("GTO-01171"), false);
  assertEquals(
    finishAnswerPieces("Sobra GTO-01171.", new Set(["documentos"] as const), evidence()),
    "Sobra GTO-01171.",
  );
});

Deno.test("options go last, short, without marks and never repeated", () => {
  const text = finishAnswerPieces(
    "Vendiste $30.\n\n```opciones\n- **Comparar con noviembre**\n2. «Ver por cliente»\n" +
      "comparar con noviembre\n" + "x".repeat(60) + "\nOtra\nMás\nSobra\n```\nY nada más.",
    all,
    new AnswerPieceEvidence(),
  );
  assertEquals(
    text,
    "Vendiste $30.\n\nY nada más.\n\n```opciones\nComparar con noviembre\nVer por cliente\nOtra\nMás\n```",
  );
});

Deno.test("a fence left open at the end is still a piece", () => {
  assertEquals(
    finishAnswerPieces("¿Cuál?\n```opciones\nLa roja\nLa azul", all, new AnswerPieceEvidence()),
    "¿Cuál?\n\n```opciones\nLa roja\nLa azul\n```",
  );
});

Deno.test("an app that does not draw them gets the words alone", () => {
  const text = "Vendiste $30.\n```grafico\nventas-2026-08-03\n```\n```opciones\nVer más\n```";
  const found = evidence(["analyze_sales_period", [sales("issued", "2026-08-03", [10, 20])]]);
  assertEquals(finishAnswerPieces(text, new Set(), found), "Vendiste $30.");
});

Deno.test("the server puts the numbers of the chart the model names", () => {
  const found = evidence(["analyze_sales_period", [sales("issued", "2026-11-30", [100, 0, 250])]]);
  const chart = chartIn(
    finishAnswerPieces("Vas bien.\n```grafico\nventas-2026-11-30\n```", all, found),
  );
  assertEquals(chart, {
    titulo: "Vendido por día",
    tipo: "barras",
    por: "día",
    etiquetas: ["30 nov", "1 dic", "2 dic"],
    series: [{ nombre: "30 nov a 2 dic", valores: [100, 0, 250] }],
    unidad: "$",
    fuente: ["ventas-2026-11-30"],
  });
  assertEquals(
    chartIn(finishAnswerPieces("```grafico\nventas\n```", all, found))?.titulo,
    "Vendido por día",
    "with only one, the short name is clear",
  );
  assertEquals(
    finishAnswerPieces("Vas bien.\n```grafico\nventas-2025-01-01\n```", all, found),
    "Vas bien.",
    "a series nobody read is not drawn",
  );
});

Deno.test("two periods are compared as running totals, at the same point", () => {
  const found = evidence(
    ["analyze_sales_period", [sales("issued", "2026-12-01", [10, 20])]],
    ["analyze_sales_period", [sales("issued", "2026-11-01", [5, 5, 5])]],
  );
  const chart = chartIn(
    finishAnswerPieces("```grafico\nventas-2026-12-01\nventas-2026-11-01\n```", all, found),
  );
  assertEquals(chart?.titulo, "Vendido acumulado por día");
  assertEquals(chart?.tipo, "lineas");
  assertEquals([chart?.por, chart?.etiquetas], ["día", ["1", "2", "3"]]);
  assertEquals(chart?.series, [
    { nombre: "1 dic a 2 dic", valores: [10, 30, null] },
    { nombre: "1 nov a 3 nov", valores: [5, 10, 15] },
  ]);
});

Deno.test("the same days of another year are told apart, even from an earlier answer", () => {
  const before = evidence(
    ["analyze_sales_period", [sales("issued", "2026-12-01", [10, 20])]],
  );
  const answered = finishAnswerPieces("```grafico\nventas-2026-12-01\n```", all, before);
  // La pregunta siguiente sólo lee el otro diciembre.
  const found = evidence(
    ["analyze_sales_period", [sales("issued", "2025-12-01", [7, 1])]],
  );
  const both = "```grafico\nventas-2026-12-01\nventas-2025-12-01\n```";
  assertEquals(finishAnswerPieces(both, all, found), "", "nobody remembered the first one");
  found.remember("Sin nada que dibujar.");
  found.remember("Antes eran 87.\n" + answered, false);
  assertEquals(found.saw(87), false, "la prosa anterior no acredita una cifra nueva");
  const chart = chartIn(finishAnswerPieces(both, all, found));
  assertEquals([chart?.titulo, chart?.tipo], ["Vendido acumulado por día", "lineas"]);
  assertEquals(chart?.series, [
    { nombre: "1 dic a 2 dic 2026", valores: [10, 30] },
    { nombre: "1 dic a 2 dic 2025", valores: [7, 8] },
  ]);
});

Deno.test("sold and collected in the same days stand side by side", () => {
  const found = evidence(
    ["analyze_sales_period", [sales("issued", "2026-12-01", [10, 20])]],
    ["analyze_sales_period", [sales("collected", "2026-12-01", [8, 0])]],
  );
  const chart = chartIn(
    finishAnswerPieces("```grafico\nventas-2026-12-01\ncobros-2026-12-01\n```", all, found),
  );
  assertEquals(chart?.titulo, "Vendido y cobrado por día");
  assertEquals((chart?.series as JsonObject[]).map((one) => one.nombre), ["Vendido", "Cobrado"]);
  const apart = evidence(
    ["analyze_sales_period", [sales("issued", "2026-12-01", [10, 20])]],
    ["analyze_sales_period", [sales("collected", "2026-11-01", [8, 0])]],
  );
  assertEquals(
    finishAnswerPieces(
      "Ya.\n```grafico\nventas-2026-12-01\ncobros-2026-11-01\n```",
      all,
      apart,
    ),
    "Ya.",
    "two different things in two different months say nothing",
  );
});

Deno.test("a chart the model writes uses numbers it read; if not, it is a table", () => {
  const found = evidence(["search_inventory", [{ name: "Cadena", price: 12990 }, {
    detail: "cuesta 1.234.567",
    top: "Mostrador 356,700 (34)",
  }]]);
  const written = (values: string) =>
    '```grafico\n{"titulo":"Precio","tipo":"barras","unidad":"$","etiquetas":["Uno","Dos|3"],' +
    `"series":[{"nombre":"Neto","valores":${values}}]}\n\`\`\``;
  assertEquals(
    (chartIn(finishAnswerPieces(written("[12990,1234567]"), all, found))?.series as JsonObject[])[0]
      .valores,
    [12990, 1234567],
  );
  assertEquals(
    chartIn(finishAnswerPieces(written("[12990,356700]"), all, found))?.titulo,
    "Precio",
    "however the tool writes its thousands",
  );
  assertEquals(
    finishAnswerPieces(written("[12990,15000]"), all, found),
    "| Precio | Neto |\n| --- | --- |\n| Uno | $12.990 |\n| Dos/3 | $15.000 |",
    "a number nobody read stays, but not as a chart",
  );
  assertEquals(finishAnswerPieces("Ya.\n" + written('["12990",null]'), all, found), "Ya.");
  assertEquals(finishAnswerPieces("Ya.\n```grafico\n{roto\n```", all, found), "Ya.");
});

Deno.test("the day and the order are shown by the server, only when they were read", () => {
  const order = evidence(["list_stock_needs", [{ need: "Cámara" }], {
    scope: "to_order",
    query: null,
  }]);
  assertEquals(
    finishAnswerPieces("Falta pedir $30.\n```pedido\ntodo\n```\n```opciones\nSí\n```", all, order),
    "Falta pedir $30.\n\n```pedido\n```\n\n```opciones\nSí\n```",
  );
  const some = evidence(["list_stock_needs", [{ need: "Cámara" }], {
    scope: "to_order",
    query: "cámaras",
  }]);
  assertEquals(
    finishAnswerPieces("Una.", all, some),
    "Una.",
    "about one thing, the answer is enough",
  );
  const nothing = new AnswerPieceEvidence();
  nothing.record(
    "list_stock_needs",
    read([], "verifiedEmpty"),
    { scope: "to_order", query: null },
    "{}",
  );
  assertEquals(finishAnswerPieces("Nada.\n```pedido\n```", all, nothing), "Nada.");
  assertEquals(
    finishAnswerPieces("Primero, pagar.", all, evidence(["list_today", [{ what: "Transferir" }]])),
    "Primero, pagar.\n\n```hoy\n```",
  );
});

Deno.test("un pedido puntual no abre el carro de otros proveedores, se lea antes o después", () => {
  const pads = {
    need: "Pastillas A",
    supplierName: "Tienda A",
    orderUnits: 3,
    group: "falta pedir",
  };
  const chain = { need: "Cadena", supplierName: "Tienda B", orderUnits: 2, group: "falta pedir" };
  const tool = "list_stock_needs";
  const general = { scope: "to_order", query: null };
  const focused = { scope: "all", query: "pastillas" };
  const intro = "Pide las pastillas.";
  const order = (lines: string) => intro + "\n```pedido\n" + lines + "\n```";
  const table = intro + "\n\n| Necesidad | Proveedor | Sugerencia |\n| --- | --- | --- |\n" +
    "| Pastillas A | Tienda A | 3 · falta pedir |";
  for (
    const found of [
      evidence([tool, [pads, chain], general], [tool, [pads], focused]),
      evidence([tool, [pads], focused], [tool, [pads, chain], general]),
    ]
  ) {
    assertEquals(finishAnswerPieces(intro, all, found), intro);
    assertEquals(finishAnswerPieces(order("todo"), all, found), intro);
    assertEquals(
      finishAnswerPieces(order("Pastillas A\nCadena\nPastillas A\nOtra"), all, found),
      table,
    );
    assertEquals(finishAnswerPieces(order("Pastillas A"), new Set(), found), intro);
  }
  const onlyGeneral = evidence([tool, [pads, chain], general]);
  assertEquals(finishAnswerPieces(intro, all, onlyGeneral), intro);
  assertEquals(finishAnswerPieces(order("Pastillas A"), all, onlyGeneral), table);
  assertEquals(finishAnswerPieces(order("Pastillas A\n99"), all, onlyGeneral), table);
  onlyGeneral.record(tool, read([], "verifiedEmpty"), focused, "{}");
  assertEquals(finishAnswerPieces(order("todo"), all, onlyGeneral), intro);
  assertEquals(finishAnswerPieces(order("Cadena"), all, onlyGeneral), intro);
});

Deno.test("la selección conserva los complementos y no inventa cantidades para homónimos", () => {
  const need = { need: "Cable", orderUnits: 2, group: "justo, para sumar de paso" };
  const other = { ...need, need: "Funda" };
  const found = evidence(["list_stock_needs", [need, other, { ...other, orderUnits: 1 }], {
    scope: "to_order",
    query: "cambio",
  }]);
  assertEquals(
    finishAnswerPieces("De paso.\n```pedido\nFunda\nCable\n```", all, found),
    "De paso.\n\n| Necesidad | Proveedor | Sugerencia |\n| --- | --- | --- |\n" +
      "| Cable | — | 2 · justo, para sumar de paso |",
  );
});

Deno.test("a message says whose chat it is only when there is one person it can be", () => {
  const ana = {
    customerName: "Ana Prueba",
    conversationId: "7b1c1c1c-1111-4111-8111-111111111111",
    windowOpen: true,
  };
  const other = { ...ana, conversationId: "7b1c1c1c-2222-4222-8222-222222222222" };
  const written = "Listo.\n```mensaje\nHola Ana, su bicicleta está **lista**.\n\n¡Gracias!\n```";
  const one = finishAnswerPieces(written, all, evidence(["prepare_customer_contact", [ana]]));
  assertEquals(
    one,
    'Listo.\n\n```mensaje\n{"para":"Ana Prueba","conversacion":"' + ana.conversationId +
      '","texto":"Hola Ana, su bicicleta está lista.\\n\\n¡Gracias!"}\n```',
  );
  assertEquals(
    withoutPieceData(one),
    "Listo.\n\n```mensaje\nHola Ana, su bicicleta está lista.\n\n¡Gracias!\n```",
  );
  const quoted = "Listo.\n\n> Hola Ana, su bicicleta está lista.\n>\n> ¡Gracias!";
  for (
    const [why, found] of [
      ["two people", evidence(["prepare_customer_contact", [ana, other]])],
      ["nobody", new AnswerPieceEvidence()],
      ["closed", evidence(["prepare_customer_contact", [{ ...ana, windowOpen: false }]])],
    ] as [string, AnswerPieceEvidence][]
  ) assertEquals(finishAnswerPieces(written, all, found), quoted, why);
  assertEquals(
    finishAnswerPieces(
      written,
      new Set(["opciones"] as const),
      evidence(["prepare_customer_contact", [ana]]),
    ),
    quoted,
    "an app that cannot leave it in the chat still shows it",
  );
});

Deno.test("the model rereads its own words, without the numbers the server put", () => {
  const found = evidence(["analyze_sales_period", [sales("issued", "2026-11-30", [100, 0])]], [
    "list_today",
    [{ what: "Transferir" }],
  ]);
  const written = "Vas bien.\n\n```grafico\nventas-2026-11-30\n```\n\n```opciones\nVer más\n```";
  const shown = finishAnswerPieces(written, all, found);
  assertStringIncludes(shown, "```hoy");
  assertEquals(withoutPieceData(shown), written);
  assertEquals(withoutPieceData("Sin piezas"), "Sin piezas");
  assertEquals(withoutPieceData("```\ncódigo\n```"), "```\ncódigo\n```", "code stays code");
});
