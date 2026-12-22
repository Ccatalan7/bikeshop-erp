import { assertEquals } from "jsr:@std/assert@1";
import { listedModel, pricesFromPage, PRICING_PAGE, runCatalog } from "./catalog.ts";
import { parseWatchTicket } from "./ticket.ts";

const TOKEN = "c".repeat(64);
/// La forma de la página, con números inventados.
const PAGE = `
## Otra tabla

| Model | Input | Output |
| --- | --- | --- |
| Claude Sonnet 9 | $1 / MTok | $2 / MTok |

## Model pricing

| Model | Base input tokens | 5m cache writes | 1h cache writes | Cache hits and refreshes | Output tokens |
| ----- | ----------------- | --------------- | --------------- | ------------------------ | ------------- |
| Claude Sonnet 9 | $3 / MTok | $3.75 / MTok | $6 / MTok | $0.15 / MTok<sup>2</sup> | $15 / MTok |
| Claude Opus 9 ([retired](https://example.com/x)) | $5 / MTok | $6.25 / MTok | $10 / MTok | $0.50 / MTok | $25 / MTok |
| Claude Haiku 9 (for prompts up to 100,000 tokens) | $0.10 / MTok | $0.125 / MTok | $0.20 / MTok | $0.01 / MTok | $0.50 / MTok |
| Claude Haiku 9 (for prompts over 100,000 tokens) | $0.50 / MTok | $0.625 / MTok | $1 / MTok | $0.05 / MTok | $2.50 / MTok |
| Claude Fable 9 | $8 / MTok | $9 / MTok | $16 / MTok | $0.20 / MTok | $40 / MTok |
| Claude Mythos 9 | desde $8 | $10 / MTok | $16 / MTok | $0.20 / MTok | $40 / MTok |

| Model | Base input tokens | 5m cache writes | 1h cache writes | Cache hits and refreshes | Output tokens |
| --- | --- | --- | --- | --- | --- |
| Claude Fable 9 | $1 / MTok | $1.25 / MTok | $2 / MTok | $0.10 / MTok | $5 / MTok |
`;

const listed = (id: string, extra: Record<string, unknown> = {}) => ({
  type: "model",
  id,
  display_name: "Claude " + id,
  line: "sonnet",
  lifecycle: "active",
  created_at: "2026-12-10T00:00:00Z",
  ...extra,
});

Deno.test("la página da el precio de cada modelo, con su tarifa larga si la tiene", () => {
  const prices = pricesFromPage(PAGE);
  assertEquals(prices.get("Claude Sonnet 9"), {
    input: 3_000_000,
    cacheWrite5m: 3_750_000,
    cacheWrite1h: 6_000_000,
    cacheRead: 150_000,
    output: 15_000_000,
  });
  assertEquals(prices.get("Claude Opus 9")?.output, 25_000_000, "sin la nota pegada al nombre");
  assertEquals(prices.get("Claude Haiku 9")?.input, 100_000);
  assertEquals(prices.get("Claude Haiku 9")?.longPrompt?.aboveTokens, 100_000);
  assertEquals(prices.get("Claude Haiku 9")?.longPrompt?.price.output, 2_500_000);
});

Deno.test("si las tarifas no calzan entre sí, no hay precio", () => {
  const prices = pricesFromPage(PAGE);
  assertEquals(
    prices.has("Claude Fable 9"),
    false,
    "escribir al caché cuesta 1,25 veces la entrada",
  );
  assertEquals(prices.has("Claude Mythos 9"), false, "ni un texto donde va un número");
  assertEquals(pricesFromPage("sin tablas").size, 0);
});

Deno.test("de la lista sólo sirve lo que viene completo", () => {
  assertEquals(listedModel(listed("claude-sonnet-9"))?.line, "sonnet");
  assertEquals(listedModel(listed("claude-sonnet-9", { line: null })), null);
  assertEquals(listedModel(listed("claude-sonnet-9", { created_at: "ayer" })), null);
});

function base(redeemed: unknown) {
  const calls: [string, Record<string, unknown>][] = [];
  return {
    calls,
    rpc: (fn: string, args: Record<string, unknown>) => {
      calls.push([fn, args]);
      return Promise.resolve({
        data: fn === "redeem_claude_catalog" ? redeemed : { ok: true, opened: 1 },
        error: null,
      });
    },
  };
}

Deno.test("cada modelo de nuestras familias llega con su precio, y la página se lee sólo si hace falta", async () => {
  const { calls, rpc } = base({ lines: ["sonnet", "opus"] });
  const pages: string[] = [];
  const known = [
    listed("claude-sonnet-5-5"),
    listed("claude-mythos-9", { line: "mythos" }),
  ];
  const deps = (models: Record<string, unknown>[]) => ({
    rpc,
    listModels: () => Promise.resolve(models),
    fetchPage: (url: string) => {
      pages.push(url);
      return Promise.resolve(PAGE);
    },
  });
  assertEquals(await runCatalog(deps(known), TOKEN), {
    state: "done",
    models: 1,
    unpriced: 0,
    opened: 1,
  });
  assertEquals(pages, [], "los conocidos no la necesitan");
  assertEquals(calls[0], ["redeem_claude_catalog", { p_token: TOKEN }]);

  const news = [
    ...known,
    listed("claude-sonnet-9", { display_name: "Claude Sonnet 9" }),
    listed("claude-opus-10", { display_name: "Claude Opus 10", line: "opus" }),
  ];
  assertEquals((await runCatalog(deps(news), TOKEN)).unpriced, 1, "el que no está en la página");
  assertEquals(pages, [PRICING_PAGE]);
  const sent = calls.at(-1)![1].p_models as Record<string, unknown>[];
  assertEquals(sent.map((model) => [model.id, model.price_source ?? null]), [
    ["claude-sonnet-5-5", "codigo"],
    ["claude-sonnet-9", "pagina"],
    ["claude-opus-10", null],
  ]);
});

Deno.test("sin lista queda dicho por qué; sin boleto no pasa nada", async () => {
  const { calls, rpc } = base({ lines: ["sonnet"] });
  const fetchPage = () => Promise.reject(new Error("no"));
  const down = () => Promise.reject(Object.assign(new Error("x"), { status: 529 }));
  assertEquals(await runCatalog({ rpc, listModels: down, fetchPage }, TOKEN), {
    state: "failed",
    code: "proveedor_caido",
  });
  assertEquals(calls.at(-1), [
    "finish_claude_catalog",
    { p_models: null, p_error_code: "proveedor_caido" },
  ]);
  const closed = base(null);
  assertEquals(await runCatalog({ rpc: closed.rpc, listModels: down, fetchPage }, TOKEN), {
    state: "ignored",
  });
  assertEquals(closed.calls.length, 1);
});

Deno.test("el boleto es de la lista o de una respuesta, nada más", () => {
  const answer = "9f260600-0000-4000-8000-000000000001";
  assertEquals(parseWatchTicket(JSON.stringify({ catalog: true, token: TOKEN })), {
    kind: "catalog",
    token: TOKEN,
  });
  assertEquals(parseWatchTicket(JSON.stringify({ answer_id: answer, token: TOKEN })), {
    kind: "answer",
    answerId: answer,
    token: TOKEN,
  });
  for (
    const bad of [
      "",
      "[]",
      JSON.stringify({ token: TOKEN }),
      JSON.stringify({ catalog: true, token: "corto" }),
      JSON.stringify({ catalog: true, answer_id: answer, token: TOKEN }),
      JSON.stringify({ answer_id: "x", token: TOKEN }),
    ]
  ) assertEquals(parseWatchTicket(bad), null);
});
