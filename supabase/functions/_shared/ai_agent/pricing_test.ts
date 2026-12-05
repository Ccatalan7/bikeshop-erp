import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import { AgentPricingCatalog } from "./pricing.ts";

// El catálogo del entorno sólo sabe de entrada y salida, y para Claude traía
// el número que fuera: Claude se cobra con `claude_pricing.ts`.
const catalog = AgentPricingCatalog.parse(JSON.stringify({
  "claude-opus-5-5": {
    inputMicrousdPerMillionTokens: 4_000_000,
    outputMicrousdPerMillionTokens: 20_000_000,
  },
  "gpt-5.6-sol": {
    inputMicrousdPerMillionTokens: 1_000_000,
    outputMicrousdPerMillionTokens: 8_000_000,
  },
}));

Deno.test("a Claude answer pays each kind of token at its own rate", () => {
  // 340.518 de entrada, de los que 194.961 salieron del caché y 20.000 se
  // escribieron por 5 minutos; 6.846 de salida (las cifras de Opus del ciclo).
  assertEquals(
    catalog.estimateMicrousd("claude-opus-5-5", {
      inputTokens: 340_518,
      outputTokens: 6_846,
      totalTokens: 347_364,
      cachedInputTokens: 194_961,
      cacheWriteInputTokens: 20_000,
      cacheWrite1hInputTokens: 0,
    }),
    // 125.557 × 4 + 194.961 × 0,20 + 20.000 × 5 + 6.846 × 20, en US$ por millón.
    502_228 + 38_993 + 100_000 + 136_920,
  );
});

Deno.test("a one-hour cache write costs twice the input, not 1.25 times", () => {
  const usage = {
    inputTokens: 1_000_000,
    outputTokens: 0,
    totalTokens: 1_000_000,
    cacheWriteInputTokens: 1_000_000,
  };
  assertEquals(catalog.estimateMicrousd("claude-sonnet-5-5", usage), 2_500_000);
  assertEquals(
    catalog.estimateMicrousd("claude-sonnet-5-5", { ...usage, cacheWrite1hInputTokens: 1_000_000 }),
    4_000_000,
  );
});

Deno.test("a published Claude model needs no entry in the environment catalog", () => {
  assertEquals(catalog.requireModel("claude-sonnet-5-5").inputMicrousdPerMillionTokens, 2_000_000);
  assertThrows(() => catalog.requireModel("claude-opus-9"));
});

Deno.test("other providers keep the environment catalog", () => {
  assertEquals(
    catalog.estimateMicrousd("gpt-5.6-sol", {
      inputTokens: 1_000_000,
      outputTokens: 1_000_000,
      totalTokens: 2_000_000,
      cachedInputTokens: 500_000,
    }),
    9_000_000,
  );
});

Deno.test("cache parts larger than the input are refused, not priced", () => {
  assertThrows(() =>
    catalog.estimateMicrousd("claude-opus-5-5", {
      inputTokens: 10,
      outputTokens: 0,
      totalTokens: 10,
      cachedInputTokens: 8,
      cacheWriteInputTokens: 5,
    })
  );
});
