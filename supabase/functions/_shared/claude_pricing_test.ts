import { assertEquals } from "jsr:@std/assert@1";
import {
  claudeCostMicrousd,
  claudePriceFor,
  claudeTokenUsage,
  isPricedClaudeModel,
  knownClaudePrice,
  registerClaudePrices,
} from "./claude_pricing.ts";

const usage = (overrides: Partial<ReturnType<typeof claudeTokenUsage>> = {}) => ({
  inputTokens: 0,
  cacheReadTokens: 0,
  cacheWrite5mTokens: 0,
  cacheWrite1hTokens: 0,
  outputTokens: 0,
  ...overrides,
});

Deno.test("the worked example of the pricing page costs what the page says", () => {
  // 10.000 de entrada nueva, 40.000 leídos del caché y 15.000 de salida en
  // Opus 5.5: US$0,04 + US$0,008 + US$0,30.
  assertEquals(
    claudeCostMicrousd(
      "claude-opus-5-5",
      usage({ inputTokens: 10_000, cacheReadTokens: 40_000, outputTokens: 15_000 }),
    ),
    348_000,
  );
});

Deno.test("each kind of token pays its own rate", () => {
  const million = 1_000_000;
  assertEquals(claudeCostMicrousd("claude-sonnet-5-5", usage({ inputTokens: million })), 2_000_000);
  assertEquals(
    claudeCostMicrousd("claude-sonnet-5-5", usage({ cacheWrite5mTokens: million })),
    2_500_000,
  );
  assertEquals(
    claudeCostMicrousd("claude-sonnet-5-5", usage({ cacheWrite1hTokens: million })),
    4_000_000,
  );
  assertEquals(
    claudeCostMicrousd("claude-sonnet-5-5", usage({ cacheReadTokens: million })),
    100_000,
  );
  assertEquals(
    claudeCostMicrousd("claude-sonnet-5-5", usage({ outputTokens: million })),
    10_000_000,
  );
  // Sonnet 5 lee el caché a 1/10, no a 1/20.
  assertEquals(claudeCostMicrousd("claude-sonnet-5", usage({ cacheReadTokens: million })), 200_000);
});

Deno.test("Haiku 5.5 prices each call by its own prompt length", () => {
  // 100.000 justos: tarifa normal. Uno más, contando el caché: la alta, en todo.
  assertEquals(
    claudeCostMicrousd("claude-haiku-5-5", usage({ inputTokens: 100_000 })),
    10_000,
  );
  assertEquals(
    claudeCostMicrousd(
      "claude-haiku-5-5",
      usage({ inputTokens: 1, cacheReadTokens: 100_000, outputTokens: 1_000 }),
    ),
    // 1 × 0,50 + 100.000 × 0,05 + 1.000 × 2,50, en US$ por millón, hacia arriba.
    5_001 + 2_500,
  );
  assertEquals(claudePriceFor("claude-haiku-5-5", 100_001)?.input, 500_000);
});

Deno.test("a fraction of a microdollar rounds up, never down to free", () => {
  assertEquals(claudeCostMicrousd("claude-opus-5-5", usage({ cacheReadTokens: 1 })), 1);
  assertEquals(claudeCostMicrousd("claude-opus-5-5", usage()), 0);
});

Deno.test("a model without a published price is not invented", () => {
  assertEquals(isPricedClaudeModel("claude-opus-9"), false);
  assertEquals(claudeCostMicrousd("claude-opus-9", usage({ inputTokens: 10 })), null);
});

Deno.test("the API usage splits five-minute and one-hour cache writes", () => {
  assertEquals(
    claudeTokenUsage({
      input_tokens: 120,
      cache_read_input_tokens: 900,
      cache_creation_input_tokens: 300,
      cache_creation: { ephemeral_5m_input_tokens: 100, ephemeral_1h_input_tokens: 200 },
      output_tokens: 40,
    }),
    usage({
      inputTokens: 120,
      cacheReadTokens: 900,
      cacheWrite5mTokens: 100,
      cacheWrite1hTokens: 200,
      outputTokens: 40,
    }),
  );
  // Sin desglose, todo lo escrito es de 5 minutos; basura cuenta como cero.
  assertEquals(
    claudeTokenUsage({ cache_creation_input_tokens: 50, output_tokens: -3, input_tokens: "x" }),
    usage({ cacheWrite5mTokens: 50 }),
  );
});

Deno.test("Opus and Sonnet 5.6 cost what the 5.5 ones do", () => {
  assertEquals(claudePriceFor("claude-opus-5-6"), claudePriceFor("claude-opus-5-5"));
  assertEquals(claudePriceFor("claude-sonnet-5-6"), claudePriceFor("claude-sonnet-5-5"));
});

Deno.test("a model released after this list is priced by what the watcher learned", () => {
  const rates = {
    input: 3_000_000,
    cacheWrite5m: 3_750_000,
    cacheWrite1h: 6_000_000,
    cacheRead: 300_000,
    output: 15_000_000,
  };
  assertEquals(isPricedClaudeModel("claude-sonnet-9"), false);
  registerClaudePrices({
    "claude-sonnet-9": rates,
    "claude-haiku-9": {
      ...rates,
      longPrompt: { aboveTokens: 100_000, price: { ...rates, input: 9_000_000 } },
    },
    // Lo que está escrito en el código manda, y lo que viene mal no cuenta.
    "claude-opus-5-5": { ...rates, input: 1 },
    "claude-opus-9": { ...rates, output: "15" },
    "claude-fable-9": { ...rates, longPrompt: { aboveTokens: 5 } },
  });
  assertEquals(claudeCostMicrousd("claude-sonnet-9", usage({ inputTokens: 1_000 })), 3_000);
  assertEquals(claudePriceFor("claude-haiku-9", 100_001)?.input, 9_000_000);
  assertEquals(claudePriceFor("claude-opus-5-5")?.input, 4_000_000);
  assertEquals(isPricedClaudeModel("claude-opus-9"), false);
  assertEquals(isPricedClaudeModel("claude-fable-9"), false);
  registerClaudePrices(null);
});

Deno.test("the price of a known model travels whole, long prompts included", () => {
  assertEquals(knownClaudePrice("claude-sonnet-5-6"), {
    input: 2_000_000,
    cacheWrite5m: 2_500_000,
    cacheWrite1h: 4_000_000,
    cacheRead: 100_000,
    output: 10_000_000,
  });
  assertEquals(knownClaudePrice("claude-haiku-5-5")?.longPrompt?.aboveTokens, 100_000);
  assertEquals(knownClaudePrice("claude-sonnet-9"), null);
});
