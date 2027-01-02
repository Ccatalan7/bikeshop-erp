import { assert, assertEquals } from "jsr:@std/assert@1";
import { claudeTasks, type ClaudeUsage, recordClaudeUsage, sessionPerson } from "./claude_usage.ts";

const shop = "11111111-1111-4111-8111-111111111111";
const person = "22222222-2222-4222-8222-222222222222";

/// Una base que guarda lo que le insertan, o contesta el error pedido.
function ledger(answer: () => unknown = () => ({ error: null })) {
  const rows: Array<[string, Record<string, unknown>]> = [];
  return {
    rows,
    from: (table: string) => ({
      insert: (row: Record<string, unknown>) => {
        rows.push([table, row]);
        return Promise.resolve(answer());
      },
    }),
  };
}

async function quietly<T>(work: () => Promise<T>): Promise<{ result: T; said: string[] }> {
  const warn = console.warn;
  const said: string[] = [];
  console.warn = (...parts: unknown[]) => void said.push(parts.join(" "));
  try {
    return { result: await work(), said };
  } finally {
    console.warn = warn;
  }
}

Deno.test("una llamada queda con su tarea, cada clase de tokens y su costo", async () => {
  const db = ledger();
  assert(
    await recordClaudeUsage(db, {
      task: "aliexpress_search",
      tenantId: shop,
      askedBy: null,
      model: "claude-sonnet-5-6",
      usage: {
        input_tokens: 1_000,
        cache_read_input_tokens: 2_000,
        cache_creation_input_tokens: 500,
        cache_creation: { ephemeral_1h_input_tokens: 100 },
        output_tokens: 300,
      },
    }),
  );
  assertEquals(db.rows, [["ai_usage_events", {
    tenant_id: shop,
    actor_user_id: null,
    source: "erp_tasks",
    task: "aliexpress_search",
    model: "claude-sonnet-5-6",
    input_tokens: 1_000,
    cache_read_tokens: 2_000,
    cache_write_5m_tokens: 400,
    cache_write_1h_tokens: 100,
    output_tokens: 300,
    // Por millón: 1.000 a US$2, 2.000 a US$0,10, 400 a US$2,50, 100 a US$4 y 300 a US$10.
    cost_microusd: 2_000 + 200 + 1_000 + 400 + 3_000,
  }]]);
});

Deno.test("lo que se paga aparte se suma, y un costo ya sumado se respeta", async () => {
  const db = ledger();
  const base: ClaudeUsage = {
    task: "bike_intake_read",
    tenantId: shop,
    askedBy: person,
    model: "claude-haiku-5-5",
    usage: { input_tokens: 10_000, output_tokens: 1_000 },
  };
  await recordClaudeUsage(db, { ...base, extraMicrousd: 20_000 });
  await recordClaudeUsage(db, {
    task: "bike_camera_look",
    tenantId: shop,
    askedBy: null,
    model: "claude-haiku-5-5",
    tokens: {
      inputTokens: 9,
      cacheReadTokens: 0,
      cacheWrite5mTokens: 0,
      cacheWrite1hTokens: 0,
      outputTokens: 3,
    },
    microusd: 77,
  });
  assertEquals(
    db.rows.map(([, row]) => [row.task, row.actor_user_id, row.input_tokens, row.cost_microusd]),
    [
      ["bike_intake_read", person, 10_000, 1_500 + 20_000],
      ["bike_camera_look", null, 9, 77],
    ],
  );
});

Deno.test("quién lo pidió sale de su sesión", () => {
  const session = (claims: unknown) =>
    `Bearer eyJhbGciOiJIUzI1NiJ9.${
      btoa(typeof claims === "string" ? claims : JSON.stringify(claims))
        .replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "")
    }.firma`;
  assertEquals(sessionPerson(session({ sub: person, role: "authenticated" })), person);
  // Con cualquier largo, porque un token no trae relleno.
  for (const name of ["a", "ab", "abc", "?>?>"]) {
    assertEquals(sessionPerson(session({ sub: person, name })), person, name);
  }
  assertEquals(sessionPerson(session({ role: "service_role" })), null, "la llave de servicio");
  assertEquals(sessionPerson(session({ sub: "otra cosa" })), null);
  assertEquals(sessionPerson(session("null")), null);
  assertEquals(sessionPerson("Bearer sb_publishable_abc"), null);
  assertEquals(sessionPerson(""), null);
});

Deno.test("si no se pudo anotar, lo dice y no bota la tarea", async () => {
  const call: ClaudeUsage = {
    task: "today_say",
    tenantId: shop,
    askedBy: person,
    model: "claude-haiku-5-5",
    usage: { input_tokens: 1, output_tokens: 1 },
  };
  const refused = ledger(() => ({ error: { code: "42501" } }));
  const offline = ledger(() => Promise.reject(new Error("offline")));
  const unpriced = ledger();
  const { result, said } = await quietly(async () => [
    await recordClaudeUsage(refused, call),
    await recordClaudeUsage(offline, call),
    await recordClaudeUsage(unpriced, { ...call, model: "claude-opus-99" }),
  ]);
  assertEquals(result, [false, false, false]);
  assertEquals(unpriced.rows, [], "un costo no se inventa");
  assertEquals(said, [
    "[CLAUDE-USAGE] today_say was not recorded: 42501",
    "[CLAUDE-USAGE] today_say was not recorded: unreachable",
    "[CLAUDE-USAGE] today_say was not recorded: without_price",
  ]);
});

Deno.test("cada tarea se escribe como la acepta la base", () => {
  for (const task of claudeTasks) assert(/^[a-z][a-z0-9_]{2,40}$/.test(task), task);
  assertEquals(new Set(claudeTasks).size, claudeTasks.length);
});

// ---------------------------------------------------------------------------
// Ninguna función gasta sin decirlo
// ---------------------------------------------------------------------------

/// Las que no usan [recordClaudeUsage], y dónde queda su costo. `private.ai_claude_calls`
/// lee esas tablas (supabase/tests/every_claude_call_says_its_task.sql).
const ownLedger: Record<string, string> = {
  "ai-agent-gateway": "assistant_provider_attempts y assistant_tool_receipts",
  "chat-after-hours": "chat_after_hours_replies",
  "chat-review": "chat_reviews, agent_open_checks, chat_review_case_runs y supplier_chat_reads",
  "claude-model-watch": "claude_exam_answers",
  "gemini-proxy": "ai_usage_events, por ai_usage_record_v1 con la tarea que dice la app",
};

/// Las que parten solas: nadie las pidió y su gasto es del taller. Las demás dicen quién.
const alone = [
  "aliexpress-catalog",
  "aliexpress-coupons",
  "aliexpress-search",
  "bike-portrait",
  "mail-sync",
  "product-sheet-read",
  "purchase-buyer",
];

const functions = new URL("../", import.meta.url);

/// El código propio de una función, y si ella o lo que importa llama a Claude.
async function read(name: string): Promise<{ own: string; calls: boolean }> {
  const seen = new Set<string>();
  const own: string[] = [];
  let calls = false;
  const visit = async (at: URL) => {
    if (seen.has(at.href)) return;
    seen.add(at.href);
    const source = await Deno.readTextFile(at).catch(() => "");
    if (at.pathname.includes(`/functions/${name}/`)) own.push(source);
    // Por el SDK o directo a la API, como el asistente.
    if (/npm:@anthropic-ai\/sdk|api\.anthropic\.com/.test(source)) calls = true;
    for (const [, path] of source.matchAll(/from "(\.{1,2}\/[^"]+\.ts)"/g)) {
      await visit(new URL(path, at));
    }
  };
  await visit(new URL(`${name}/index.ts`, functions));
  return { own: own.join("\n"), calls };
}

Deno.test("toda función que llama a Claude dice dónde anota lo que gasta", async () => {
  const callers: string[] = [];
  const silent: string[] = [];
  const used = new Set<string>();
  const nobody: string[] = [];
  for await (const entry of Deno.readDir(functions)) {
    if (!entry.isDirectory || entry.name.startsWith("_")) continue;
    const { own, calls } = await read(entry.name);
    if (!calls) continue;
    callers.push(entry.name);
    const said = [...own.matchAll(/recordClaudeUsage\([\s\S]*?task: "([a-z_]+)"/g)];
    said.forEach(([, task]) => used.add(task));
    if (said.length === 0 && !(entry.name in ownLedger)) silent.push(entry.name);
    if (/askedBy: null/.test(own)) nobody.push(entry.name);
    assert(
      !(said.length > 0 && entry.name in ownLedger),
      `${entry.name} anota en dos partes: su gasto se contaría dos veces`,
    );
  }
  assert(callers.length >= 16, `sólo encontró ${callers.length}: cambió cómo se llama a Claude`);
  assertEquals(silent, [], "gastan sin anotarlo");
  assertEquals(
    Object.keys(ownLedger).filter((name) => !callers.includes(name)),
    [],
    "ya no llaman a Claude",
  );
  assertEquals([...used].sort(), [...claudeTasks].sort(), "una tarea de la lista sin quien la use");
  assertEquals(nobody.sort(), alone, "la pidió una persona y no dice quién");
});

Deno.test("nadie más escribe el registro", async () => {
  const others: string[] = [];
  const visit = async (dir: URL) => {
    for await (const entry of Deno.readDir(dir)) {
      const at = new URL(`${entry.name}${entry.isDirectory ? "/" : ""}`, dir);
      if (entry.isDirectory) await visit(at);
      else if (
        entry.name.endsWith(".ts") && !entry.name.endsWith("_test.ts") &&
        entry.name !== "claude_usage.ts" &&
        /from\(\s*["'`]ai_usage_events/.test(await Deno.readTextFile(at))
      ) others.push(at.pathname.split("/functions/")[1]);
    }
  };
  await visit(functions);
  assertEquals(others, []);
});
