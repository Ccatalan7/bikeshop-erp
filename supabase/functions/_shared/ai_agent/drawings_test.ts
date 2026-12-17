import { assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import {
  type AnswerPiece,
  AnswerPieceEvidence,
  answerPiecesRule,
  drawingProblems,
  finishAnswerPieces,
  parsePiecesHeader,
  withoutPieceData,
} from "./answer_pieces.ts";
import { type BusinessCut, businessCut, periodLabel } from "./business_cut.ts";
import type { AgentToolResultEnvelope, JsonObject } from "./contracts.ts";
import { parseFormula } from "./drawings.ts";
import { cut } from "./business_cut_fixture.ts";

// Lo que el asistente elige dibujar (2026-12-16). Datos inventados.

const app: ReadonlySet<AnswerPiece> = new Set(
  ["opciones", "grafico", "dibujo", "simulador", "mensaje", "pedido", "hoy"] as const,
);

function read(...cuts: BusinessCut[]): AnswerPieceEvidence {
  const found = new AnswerPieceEvidence();
  for (const one of cuts) {
    found.record(
      "cut_business",
      { status: "success", items: [] } as unknown as AgentToolResultEnvelope,
      {},
      JSON.stringify(one),
      one,
    );
  }
  return found;
}

const block = (piece: string, body: JsonObject | string) =>
  `\`\`\`${piece}\n${typeof body === "string" ? body : JSON.stringify(body)}\n\`\`\``;
const inside = (text: string, piece = "dibujo") =>
  JSON.parse(new RegExp("```" + piece + "\\n(.*)\\n```").exec(text)?.[1] ?? "null") as JsonObject;
const finish = (text: string, evidence: AnswerPieceEvidence) =>
  finishAnswerPieces(text, app, evidence);
const months = "sold-month-2026-08-01-2026-10-16";
const split = cut({
  split: "group",
  series: [{ key: "Servicio", label: "Servicios", value: 1 }, {
    key: "Componentes",
    label: "Repuestos",
    value: 1,
  }, {
    key: "~",
    label: "Otros",
    value: 1,
  }],
  rows: [{ key: "2026-08", label: "ago", value: 6, parts: [3, 2, 1] }, {
    key: "2026-09",
    label: "sept",
    value: 6,
    parts: [1, 2, 3],
  }],
});

Deno.test("the model chooses what to draw and where; the server puts the cut", () => {
  const text = finish(
    `Subió en septiembre.\n\n${
      block("dibujo", {
        tipo: "barras",
        corte: months,
        titulo: "Septiembre fue el mejor",
        destaca: "sept",
      })
    }\n\nOctubre va a medias.\n\n${block("opciones", "Ver octubre")}`,
    read(cut()),
  );
  const order = text.split("\n\n").map((part) => part.split("\n")[0]);
  assertEquals(order, ["Subió en septiembre.", "```dibujo", "Octubre va a medias.", "```opciones"]);
  const drawn = inside(text);
  assertEquals([drawn.tipo, drawn.titulo, drawn.destaca], [
    "barras",
    "Septiembre fue el mejor",
    "2026-09",
  ]);
  assertEquals((drawn.corte as JsonObject).nombre, months);
  assertEquals(
    (drawn.corte as JsonObject).rows,
    [...cut().rows],
    "with everything the screen needs to open a bar",
  );
});

Deno.test("only the chosen series, and the running total when it is asked for", () => {
  const name = "sold-month-group-2026-08-01-2026-10-16";
  const drawn = inside(finish(
    block("dibujo", {
      tipo: "lineas",
      corte: name,
      titulo: "Crecen los servicios",
      series: ["repuestos", "Servicios"],
    }),
    read(split),
  ));
  assertEquals(drawn.series, ["Componentes", "Servicio"]);
  const versus = cut({ by: "day", compare: "previous" });
  assertEquals(
    inside(finish(
      block("dibujo", {
        tipo: "lineas",
        corte: "sold-day-2026-08-01-2026-10-16-vs-previous",
        titulo: "Va mejor",
        acumulado: true,
      }),
      read(versus),
    )).acumulado,
    true,
  );
});

Deno.test("no more than three drawings and one simulator", () => {
  const one = block("dibujo", { tipo: "barras", corte: months, titulo: "Uno" });
  const text = finish(`a\n${one}\nb\n${one}\nc\n${one}\nd\n${one}\ne`, read(cut()));
  assertEquals(text.match(/```dibujo/g)?.length, 3);
  assertEquals(text.endsWith("d\n\ne"), true, "the words stay");
});

Deno.test("a shape that does not suit the data is corrected, not drawn", () => {
  const evidence = read(cut(), split, cut({ by: "category", byLabel: "por categoría" }));
  const problem = (body: JsonObject) =>
    drawingProblems(block("dibujo", { titulo: "T", ...body }), app, evidence)[0] ?? "";
  const category = "sold-category-2026-08-01-2026-10-16";
  assertEquals(problem({ tipo: "barras", corte: months }), "");
  assertEquals(problem({ tipo: "ranking", corte: category }), "");
  assertStringIncludes(
    problem({ tipo: "barras", corte: category }),
    "para grupos usa ranking o partes",
  );
  assertStringIncludes(problem({ tipo: "lineas", corte: months }), "usa split o compare");
  assertStringIncludes(problem({ tipo: "cascada", corte: months }), "result cortado por part");
  assertStringIncludes(problem({ tipo: "mapa", corte: months }), "un corte con split");
  assertStringIncludes(problem({ tipo: "torta", corte: months }), "barras, lineas, ranking");
  assertStringIncludes(
    problem({ tipo: "barras", corte: "ventas-2026-08-01" }),
    "pídelo con cut_business",
  );
  assertStringIncludes(
    problem({ tipo: "lineas", corte: "sold-month-group-2026-08-01-2026-10-16", series: ["Bicis"] }),
    "los nombres de este corte son Servicios, Repuestos, Otros",
  );
  assertStringIncludes(
    drawingProblems(block("dibujo", "{mal"), app, evidence)[0],
    "no es un JSON válido",
  );
  assertEquals(
    finish(`Hola.\n${block("dibujo", { tipo: "torta", titulo: "T" })}`, evidence),
    "Hola.",
  );
});

Deno.test("figures the model writes were read, or are sums of what was read", () => {
  const evidence = read(cut());
  const parts = (datos: JsonObject[]) =>
    finish(
      block("dibujo", { tipo: "partes", titulo: "En qué se fue", unidad: "$", datos }),
      evidence,
    );
  const good = inside(
    parts([{ nombre: "Agosto", valor: 200000 }, { nombre: "Lo demás", valor: "600000 - 200.000" }]),
  );
  assertEquals((good.corte as JsonObject).rows, [
    { key: "0", label: "Agosto", value: 200000 },
    { key: "1", label: "Lo demás", value: 400000 },
  ]);
  const invented = [{ nombre: "Agosto", valor: 200000 }, { nombre: "Marketing", valor: 55555 }];
  assertEquals(
    parts(invented),
    "| En qué se fue | Valor |\n| --- | --- |\n| Agosto | $200.000 |\n| Marketing | $55.555 |",
    "a figure nobody read stays in a table",
  );
  assertStringIncludes(
    drawingProblems(
      block("dibujo", { tipo: "partes", titulo: "T", unidad: "$", datos: invented }),
      app,
      evidence,
    )[0],
    "no salieron de ninguna herramienta: 55555",
  );
  const two = inside(finish(
    block("dibujo", {
      tipo: "barras",
      titulo: "T",
      unidad: "$",
      series: ["Antes", "Después"],
      datos: [{ nombre: "ago", valores: [200000, 300000] }, {
        nombre: "sept",
        valores: [100000, "300000*1.1"],
      }],
    }),
    evidence,
  ));
  assertEquals(((two.corte as JsonObject).rows as JsonObject[])[1].parts, [100000, 330000]);
});

Deno.test("a goal says how far it is", () => {
  const drawn = inside(finish(
    block("dibujo", {
      tipo: "meta",
      titulo: "Va en la mitad",
      unidad: "$",
      valor: 300000,
      meta: "600000/(1-100000/300000)",
      nombreValor: "Vendido",
      nombreMeta: "Para no perder",
    }),
    read(cut()),
  ));
  assertEquals([drawn.valor, drawn.meta, drawn.unidad], [300000, 900000, "clp"]);
});

Deno.test("the simulator carries its formula clean, and starts from figures that were read", () => {
  const asked = {
    titulo: "Con otro precio",
    controles: [{ id: "alza", nombre: "Alza", unidad: "%", valor: 10, min: 0, max: 30, paso: 1 }, {
      id: "menos",
      nombre: "Trabajos que se pierden",
      unidad: "%",
      valor: 0,
      min: 0,
      max: 30,
      paso: 1,
    }],
    resultados: [{
      nombre: "Quedaría",
      unidad: "$",
      antes: 100000,
      formula: "100.000 + 300000 × ((1+alza/100)×(1−menos/100) − 1)",
    }],
  };
  const drawn = inside(finish(block("simulador", asked), read(cut())), "simulador");
  assertEquals(
    (drawn.resultados as JsonObject[])[0],
    {
      nombre: "Quedaría",
      formula: "100000+300000*((1+alza/100)*(1-menos/100)-1)",
      unidad: "clp",
      antes: 100000,
    },
  );
  assertEquals((drawn.controles as JsonObject[])[0].unidad, "percent");
  const problem = (change: JsonObject) =>
    drawingProblems(block("simulador", { ...asked, ...change }), app, read(cut()))[0] ?? "";
  assertEquals(problem({}), "");
  assertStringIncludes(
    problem({ resultados: [{ nombre: "X", unidad: "$", formula: "987654*alza" }] }),
    "987654",
  );
  assertStringIncludes(
    problem({ resultados: [{ nombre: "X", unidad: "$", formula: "precio*2" }] }),
    "no entiendo la fórmula",
  );
  assertStringIncludes(
    problem({ controles: [{ ...asked.controles[0], valor: 40 }] }),
    "entre min y max",
  );
});

Deno.test("a formula is arithmetic and nothing else", () => {
  const anything = { saw: () => true };
  const value = (text: string, values: Record<string, number> = {}) =>
    parseFormula(text, Object.keys(values), anything)?.evaluate(values);
  assertEquals(value("2+3*4-6/2"), 11);
  assertEquals(value("-(2+3)*-2"), 10);
  assertEquals(value("max(0, a-10) + min(a, 5, 3)", { a: 4 }), 3);
  assertEquals(value("10%*200"), 20);
  for (
    const text of ["", "2+", "(2", "2 3", "fetch(1)", "a", "2;3", "constructor", "min()", "1..2"]
  ) {
    assertEquals(value(text), undefined, text);
  }
  // Lo que escribió quien pregunta también vale: «¿y si pago 500.000?».
  const asked = new AnswerPieceEvidence();
  asked.remember("¿y si pago 500.000 de arriendo?");
  assertEquals(parseFormula("500000*2", [], asked)?.unseen, []);
});

Deno.test("what was drawn stays at hand, and the model rereads it without the figures", () => {
  const shown = finish(
    `Mira.\n${block("dibujo", { tipo: "barras", corte: months, titulo: "T" })}\n${
      block("opciones", "Sí")
    }`,
    read(cut()),
  );
  const later = new AnswerPieceEvidence();
  later.remember(shown);
  assertEquals(later.cut(months)?.total, 600000);
  assertEquals(later.cut("sold-mon")?.total, 600000, "a name cut short, if it can only be one");
  assertEquals(
    withoutPieceData(shown),
    `Mira.\n\n${block("dibujo", { tipo: "barras", titulo: "T", corte: months })}\n\n${
      block("opciones", "Sí")
    }`,
  );
  const written = finish(
    block("dibujo", {
      tipo: "ranking",
      titulo: "T",
      unidad: "$",
      datos: [{ nombre: "A", valor: 200000 }, { nombre: "B", valor: 300000 }],
    }),
    read(cut()),
  );
  assertStringIncludes(withoutPieceData(written), '"datos":[{"nombre":"A","valor":200000}');
});

// Con un simulador en la conversación, la pregunta siguiente no se contestaba:
// releer la respuesta anterior no terminaba nunca.
Deno.test("after a simulator the conversation goes on", () => {
  const assumptions = {
    titulo: "T",
    controles: [{ id: "alza", nombre: "Alza", unidad: "%", valor: 10, min: 0, max: 30, paso: 1 }],
    resultados: [{ nombre: "Queda", unidad: "$", formula: "200000*(1+alza/100)" }],
  };
  const shown = finish(
    `Queda más.\n\n${block("simulador", assumptions)}\n\nOjo.\n\n${block("opciones", "Sí")}`,
    read(cut()),
  );
  assertStringIncludes(shown, "```simulador");
  assertEquals(withoutPieceData(shown), shown);
  // Y un bloque que quedó abierto termina donde empieza el otro.
  const open = "Mira.\n\n```opciones\nSí\n```dibujo\n{}\n```";
  assertEquals(withoutPieceData(open), "Mira.\n\n```opciones\nSí\n```\n\n```dibujo\n{}\n```");
  assertStringIncludes(finish(open, read(cut())), "```opciones\nSí\n```");
});

Deno.test("an app that does not draw them gets the words, and its own rule", () => {
  const old = new Set(["opciones", "grafico"] as const);
  assertEquals(
    finishAnswerPieces(
      `Hola.\n${block("dibujo", { tipo: "barras", corte: months, titulo: "T" })}`,
      old,
      read(cut()),
    ),
    "Hola.",
  );
  assertEquals(answerPiecesRule(old).includes("DIBUJOS"), false);
  assertStringIncludes(answerPiecesRule(old), "GRÁFICO");
  assertEquals(answerPiecesRule(app).includes("GRÁFICO:"), false, "one way of drawing, not two");
  assertStringIncludes(answerPiecesRule(app), "ninguna pregunta tiene un gráfico fijo");
  assertEquals([...parsePiecesHeader("dibujo, simulador, opciones")], [
    "dibujo",
    "simulador",
    "opciones",
  ]);
});

// Lo que sale de aquí es lo que la app sabe dibujar: las dos se prueban con el
// mismo archivo (`test/unit/assistant_drawing_contract_test.dart`).
const contract = JSON.parse(
  Deno.readTextFileSync(
    new URL("../../../../test/fixtures/assistant_drawings.json", import.meta.url),
  ),
) as {
  cuts: Record<string, unknown>;
  answers: { written: string; drawn: string }[];
  formulas: { formula: string; values: Record<string, number>; result: number }[];
  refused: string[];
};

Deno.test("what the server sends is what the app is tested with", () => {
  for (const { written, drawn } of contract.answers) {
    const found = read(...Object.values(contract.cuts).map(businessCut));
    assertEquals(drawingProblems(written, app, found), []);
    assertEquals(finish(written, found), drawn);
  }
  const any = { saw: () => true };
  for (const { formula, values, result } of contract.formulas) {
    const parsed = parseFormula(formula, Object.keys(values), any);
    assertEquals(parsed?.evaluate(values), result, formula);
    // Lo que se manda ya limpio vuelve a decir lo mismo.
    assertEquals(parsed?.text, formula);
  }
  for (const formula of contract.refused) {
    assertEquals(parseFormula(formula, ["alza"], any), undefined, formula);
  }
});

Deno.test("what was spent is named as a positive figure, and a percentage goes with its assumption", () => {
  const month = cut({
    measure: "result",
    by: "part",
    rows: [
      { key: "sales", label: "Vendido sin IVA", value: 900000, opens: true },
      { key: "wages", label: "Sueldos", value: -300000, opens: true },
    ],
  });
  const text = finish(
    block("dibujo", {
      tipo: "partes",
      titulo: "En qué se fue",
      unidad: "$",
      datos: [{ nombre: "Sueldos", valor: 300000 }, { nombre: "Lo demás", valor: "900000-300000" }],
    }),
    read(month),
  );
  assertEquals((inside(text).corte as { rows: JsonObject[] }).rows.map((row) => row.value), [
    300000,
    600000,
  ]);
  const parsed = parseFormula("1000*alza% + 50%", ["alza"], { saw: () => true });
  assertEquals([parsed?.text, parsed?.evaluate({ alza: 10 })], ["1000*(alza/100)+(50/100)", 100.5]);
});

Deno.test("a month in parts is drawn as where the money went", () => {
  const month = cut({
    measure: "result",
    by: "part",
    rows: [
      { key: "sales", label: "Vendido sin IVA", value: 900000, opens: true },
      { key: "wages", label: "Sueldos", value: -300000, opens: true },
    ],
  });
  const name = "result-part-2026-08-01-2026-10-16";
  const text = finish(
    block("dibujo", { tipo: "partes", corte: name, titulo: "En qué se fue" }),
    read(month),
  );
  assertEquals(inside(text).tipo, "partes");
  // Otro corte con valores bajo cero sigue sin ser partes de nada.
  assertEquals(
    drawingProblems(
      block("dibujo", { tipo: "partes", corte: "margin-category", titulo: "Margen" }),
      app,
      read(cut({
        measure: "margin",
        by: "category",
        rows: [{ key: "a", label: "Uno", value: 5 }, { key: "b", label: "Dos", value: -5 }],
      })),
    ),
    ["partes no admite valores negativos"],
  );
});

// Lo que otra lectura ya trajo (2026-12-16): la primera respuesta en vivo copió
// los meses a mano y sus barras no se abrían.
const month = (key: string, result: number, more: JsonObject = {}): JsonObject => ({
  month: key,
  through: `${key}-30`,
  partial: false,
  netSales: result + 600000,
  goodsCost: 250000,
  wages: 200000,
  wagesSource: "estimated",
  rent: 100000,
  rentSource: "booked",
  otherExpenses: 50000,
  result,
  ...more,
});

function analyzed(): AnswerPieceEvidence {
  const items = [
    month("2026-10", -30000, { through: "2026-10-16", partial: true }),
    month("2026-09", 200000),
    month("2026-08", 400000, { through: "2026-08-31" }),
    month("2026-07", -100000, { through: "2026-07-31" }),
  ];
  const found = new AnswerPieceEvidence();
  found.record(
    "analyze_business_result",
    { status: "success", items } as unknown as AgentToolResultEnvelope,
    {},
    JSON.stringify(items),
  );
  return found;
}

Deno.test("the result of each month is at hand as a cut, under a short name", () => {
  const cutOf = (body: JsonObject) =>
    inside(finish(block("dibujo", { titulo: "x", ...body }), analyzed())).corte as BusinessCut;
  const months = cutOf({ tipo: "barras", corte: "result-month" });
  assertEquals(
    [months.by, months.start, months.end, months.period, months.total],
    ["month", "2026-07-01", "2026-10-16", "jul – oct", 470000],
  );
  assertEquals(months.rows.map((row) => `${row.label} ${row.value}`), [
    "jul -100000",
    "ago 400000",
    "sept 200000",
    "oct -30000",
  ]);
  assertEquals([months.rows[3].partial, months.rows[0].estimated, months.rows[0].opens], [
    true,
    true,
    true,
  ]);
  const parts = cutOf({ tipo: "cascada", corte: "result-part-2026-09" });
  assertEquals([parts.period, parts.total], ["septiembre", 200000]);
  assertEquals(parts.rows.map((row) => `${row.key} ${row.value}`), [
    "sales 800000",
    "goods -250000",
    "wages -200000",
    "rent -100000",
    "other -50000",
  ]);
  assertEquals([parts.rows[2].estimated, parts.rows[3].estimated], [true, undefined]);
  assertEquals(cutOf({ tipo: "cascada", corte: "result-part-2026-10" }).period, "octubre, al 16");
});

Deno.test("figures copied by hand from a cut are drawn with the cut, so they open", () => {
  const drawn = (body: JsonObject, evidence = analyzed()) =>
    inside(finish(block("dibujo", { titulo: "x", unidad: "$", ...body }), evidence));
  const of = (...rows: [string, number | string][]) =>
    rows.map(([nombre, valor]) => ({ nombre, valor }));

  // Los últimos tres meses, con la barra de que habla.
  const recent = drawn({
    tipo: "barras",
    destaca: "oct",
    datos: of(["ago", 400000], ["sep", 200000], ["oct (al 16)", -30000]),
  });
  const cut = recent.corte as BusinessCut;
  assertEquals([cut.measure, cut.by, cut.start, cut.end, cut.period, cut.total], [
    "result",
    "month",
    "2026-08-01",
    "2026-10-16",
    "ago – oct",
    570000,
  ]);
  assertEquals([cut.rows.length, recent.destaca], [3, "2026-10"]);

  // En qué se fue un mes, en positivo, y cómo un total termina en otro.
  const spent = drawn({
    tipo: "partes",
    datos: of(["Mercadería", 250000], ["Sueldos", 200000], ["Arriendo", 100000], ["Otros", 50000]),
  });
  assertEquals([(spent.corte as BusinessCut).by, (spent.corte as BusinessCut).start], [
    "part",
    // Cuatro meses iguales en el ejemplo: el más antiguo que calza.
    "2026-07-01",
  ]);
  const falls = drawn({
    tipo: "cascada",
    datos: of(
      ["Vendido", 800000],
      ["Mercadería", -250000],
      ["Sueldos", -200000],
      ["Arriendo", -100000],
      ["Otros gastos", -50000],
      ["Quedó", 200000],
    ),
  });
  assertEquals((falls.corte as BusinessCut).start, "2026-09-01");

  // Si le falta una parte, o no son las cifras del corte, es lo que él escribió.
  const some = drawn({ tipo: "partes", datos: of(["Sueldos", 200000], ["Arriendo", 100000]) });
  assertEquals((some.corte as JsonObject).measure, undefined);
  const jumps = drawn({ tipo: "barras", datos: of(["jul", -100000], ["sept", 200000]) });
  assertEquals((jumps.corte as JsonObject).measure, undefined);
});

Deno.test("a few groups of a cut leave the rest counted apart", () => {
  const top = cut({
    by: "category",
    total: 900000,
    restGroups: 2,
    restValue: 50000,
    rows: [["a", "Repuestos de ruedas", 400000], ["b", "Servicios", 300000], [
      "c",
      "Bicicletas",
      150000,
    ]]
      .map(([key, label, value]) => ({ key, label, value, count: 1, opens: true })),
  });
  const text = finish(
    block("dibujo", {
      tipo: "ranking",
      titulo: "x",
      unidad: "$",
      datos: [{ nombre: "Ruedas", valor: 400000 }, { nombre: "Servicios", valor: 300000 }],
    }),
    read(top),
  );
  const drawn = inside(text).corte as BusinessCut;
  assertEquals([drawn.rows.length, drawn.restGroups, drawn.restValue, drawn.total], [
    2,
    3,
    200000,
    900000,
  ]);
});

Deno.test("dates are said as the database says them", () => {
  assertEquals(
    [
      ["2026-09-01", "2026-09-30"],
      ["2025-09-01", "2025-09-30"],
      ["2026-10-01", "2026-10-16"],
      ["2026-07-01", "2026-10-16"],
      ["2025-11-01", "2026-09-30"],
      ["2026-09-17", "2026-10-16"],
    ].map(([start, end]) => periodLabel(start, end, "2026-10-16")),
    [
      "septiembre",
      "septiembre 2025",
      "octubre, al 16",
      "jul – oct",
      "nov 25 – sept 26",
      "17 sept – 16 oct",
    ],
  );
});
