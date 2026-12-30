import { assertEquals } from "jsr:@std/assert@1";
import {
  appTask,
  appTasks,
  recordStop,
  recordUsage,
  USAGE_SOURCE,
  usageLedgerArgs,
} from "./usage_ledger.ts";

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
    }, "mail_reply"),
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
      p_task: "mail_reply",
    },
  );
});

Deno.test("Haiku is priced as Haiku even when the answer names a dated snapshot", () => {
  const args = usageLedgerArgs(userId, "claude-haiku-5-5", {
    model: "claude-haiku-5-5-20261101",
    usage: { input_tokens: 10_000, output_tokens: 1_000 },
  }, "app_other");
  assertEquals(args?.p_model, "claude-haiku-5-5");
  // 10.000 × US$0,10 + 1.000 × US$0,50 por millón.
  assertEquals(args?.p_cost_microusd, 1_500);
});

Deno.test("a model without a published price is not recorded with an invented cost", () => {
  assertEquals(
    usageLedgerArgs(
      userId,
      "claude-opus-9",
      { usage: { input_tokens: 10, output_tokens: 1 } },
      "app_other",
    ),
    null,
  );
});

Deno.test("a ledger failure never breaks the answer", async () => {
  const args = usageLedgerArgs(
    userId,
    "claude-sonnet-5-5",
    { usage: { output_tokens: 1 } },
    "app_other",
  )!;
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
    await recordStop(
      (fn, sent) => {
        calls.push([fn, sent]);
        return Promise.resolve({ error: null });
      },
      userId,
      "spend_limit_reached",
    ),
    true,
  );
  assertEquals(calls, [["ai_claude_stopped_v1", {
    p_user_id: userId,
    p_stop: "spend_limit_reached",
  }]]);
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

Deno.test("the task comes from the app, and an app that does not say it still counts", () => {
  assertEquals(appTask("bank_statement"), "bank_statement");
  for (const unknown of [undefined, null, "", "Bank_Statement", "drop table", 7]) {
    assertEquals(appTask(unknown), "app_other");
  }
});

Deno.test("the app and the translator name the same tasks", async () => {
  const dart = await Deno.readTextFile(
    new URL("../../../lib/shared/services/gemini_proxy_service.dart", import.meta.url),
  );
  const named = /enum AiTask \{([\s\S]*?);/.exec(dart)?.[1] ?? "";
  const codes = [...named.matchAll(/\('([a-z_]+)'\)/g)].map(([, code]) => code);
  assertEquals(codes.sort(), [...appTasks].sort());
});
