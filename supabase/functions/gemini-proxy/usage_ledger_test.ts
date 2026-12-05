import { assertEquals } from "jsr:@std/assert@1";
import { claudeModelFor } from "./claude_translation.ts";
import { isPricedClaudeModel } from "../_shared/claude_pricing.ts";
import { recordStop, recordUsage, USAGE_SOURCE, usageLedgerArgs } from "./usage_ledger.ts";

const userId = "11111111-1111-4111-8111-111111111111";

Deno.test("a Claude answer is recorded with each kind of token and its exact cost", () => {
  assertEquals(
    usageLedgerArgs(userId, "claude-sonnet-5-5", {
      model: "claude-sonnet-5-5",
      usage: {
        input_tokens: 1_200,
        cache_read_input_tokens: 0,
        cache_creation_input_tokens: 0,
        output_tokens: 300,
      },
    }),
    {
      p_user_id: userId,
      p_source: USAGE_SOURCE,
      p_model: "claude-sonnet-5-5",
      p_input_tokens: 1_200,
      p_cache_read_tokens: 0,
      p_cache_write_5m_tokens: 0,
      p_cache_write_1h_tokens: 0,
      p_output_tokens: 300,
      // 1.200 × US$2 + 300 × US$10 por millón = US$0,0054.
      p_cost_microusd: 5_400,
    },
  );
});

Deno.test("Haiku is priced as Haiku even when the answer names a dated snapshot", () => {
  const args = usageLedgerArgs(userId, "claude-haiku-5-5", {
    model: "claude-haiku-5-5-20261101",
    usage: { input_tokens: 10_000, output_tokens: 1_000 },
  });
  assertEquals(args?.p_model, "claude-haiku-5-5");
  // 10.000 × US$0,10 + 1.000 × US$0,50 por millón.
  assertEquals(args?.p_cost_microusd, 1_500);
});

Deno.test("a model without a published price is not recorded with an invented cost", () => {
  assertEquals(
    usageLedgerArgs(userId, "claude-opus-9", { usage: { input_tokens: 10, output_tokens: 1 } }),
    null,
  );
});

Deno.test("every Claude model the translator can pick has a published price", () => {
  for (const model of ["gemini-2.5-flash-lite", "gemini-2.5-flash", "gemini-3.6-flash", ""]) {
    assertEquals(isPricedClaudeModel(claudeModelFor(model)), true, model);
  }
});

Deno.test("a ledger failure never breaks the answer", async () => {
  const args = usageLedgerArgs(userId, "claude-sonnet-5-5", { usage: { output_tokens: 1 } })!;
  const warn = console.warn;
  console.warn = () => {};
  try {
    assertEquals(
      await recordUsage(() => Promise.resolve({ error: { code: "42501" } }), args),
      false,
    );
    assertEquals(await recordUsage(() => Promise.reject(new Error("offline")), args), false);
  } finally {
    console.warn = warn;
  }
  const calls: unknown[] = [];
  assertEquals(
    await recordUsage((fn, sent) => {
      calls.push([fn, sent]);
      return Promise.resolve({ error: null });
    }, args),
    true,
  );
  assertEquals(calls, [["ai_usage_record_v1", { ...args }]]);
});

Deno.test("a money stop asks the database to tell the owner, and never throws", async () => {
  const calls: unknown[] = [];
  assertEquals(
    await recordStop((fn, sent) => {
      calls.push([fn, sent]);
      return Promise.resolve({ error: null });
    }, userId, "spend_limit_reached"),
    true,
  );
  assertEquals(calls, [["ai_claude_stopped_v1", { p_user_id: userId, p_stop: "spend_limit_reached" }]]);
  const warn = console.warn;
  console.warn = () => {};
  try {
    assertEquals(
      await recordStop(() => Promise.reject(new Error("offline")), userId, "credit_exhausted"),
      false,
    );
  } finally {
    console.warn = warn;
  }
});
