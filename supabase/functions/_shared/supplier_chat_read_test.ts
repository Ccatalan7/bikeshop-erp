import {
  assertEquals,
  assertStringIncludes,
} from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  parseSupplierChatReadResult,
  parseSupplierChatReadTicket,
  runSupplierChatRead,
  supplierChatReadOutputSchema,
  supplierChatReadSystemPrompt,
} from "./supplier_chat_read.ts";

const READ_ID = "11111111-2222-4333-8444-555555555555";
const TOKEN = "a".repeat(64);

const novelty = {
  pendiente: "",
  que: "debe",
  tipo: "plata",
  motivo: "falto",
  monto: 2380,
  producto: "cámaras",
  cantidad: 2,
  compra: "5001",
  linea: 1,
  mensajes: [12],
  cita: "te quedan $2.380 a favor",
  seguro: true,
};

function dependencies(answer: string | Error, hechos: unknown = { mensajes: [] }) {
  const calls: { fn: string; args: Record<string, unknown> }[] = [];
  const asked: Record<string, unknown>[] = [];
  return {
    calls,
    asked,
    deps: {
      rpc: (fn: string, args: Record<string, unknown>) => {
        calls.push({ fn, args });
        return Promise.resolve({
          data: fn.startsWith("redeem")
            ? { modelo: null, hechos }
            : { ok: true, found: 1, wrote: 1 },
          error: null,
        });
      },
      createMessage: (params: Record<string, unknown>) => {
        asked.push(params);
        if (answer instanceof Error) return Promise.reject(answer);
        return Promise.resolve({
          stop_reason: "end_turn",
          content: [{ type: "text", text: answer }],
          usage: { input_tokens: 1000, output_tokens: 100 },
        });
      },
      model: "claude-opus-5-6",
      effort: "medium",
    },
  };
}

Deno.test("el boleto es un uuid y 64 caracteres, y nada más", () => {
  assertEquals(parseSupplierChatReadTicket({ supplier_read_id: READ_ID, token: TOKEN }), {
    readId: READ_ID,
    token: TOKEN,
  });
  assertEquals(parseSupplierChatReadTicket({ review_id: READ_ID, token: TOKEN }), null);
  assertEquals(parseSupplierChatReadTicket({ supplier_read_id: READ_ID, token: "corto" }), null);
  assertEquals(parseSupplierChatReadTicket(null), null);
});

Deno.test("lee el chat y le pasa a la base lo que encontró, con su costo", async () => {
  const { deps, calls, asked } = dependencies(
    JSON.stringify({ novedades: [novelty, { ...novelty, monto: 0, linea: 0 }] }),
    {
      proveedor: "Mayorista Uno",
      mensajes: [{ n: 12, de: "proveedor", texto: "te quedan $2.380 a favor" }],
    },
  );
  const outcome = await runSupplierChatRead(deps, { readId: READ_ID, token: TOKEN });
  assertEquals(outcome, { state: "done", found: 1, wrote: 1 });
  assertEquals(calls.map((call) => call.fn), [
    "redeem_supplier_chat_read",
    "finish_supplier_chat_read",
  ]);
  const finished = calls[1].args;
  assertEquals(finished.p_error_code, null);
  assertEquals(finished.p_cost_usd, 0.006);
  const items = (finished.p_result as { novedades: Record<string, unknown>[] }).novedades;
  assertEquals(items[0], novelty);
  // Cero es que nadie lo dijo: no viaja como un monto ni como una línea.
  assertEquals([items[1].monto, items[1].linea], [null, null]);
  assertStringIncludes(JSON.stringify(asked[0].messages), "te quedan $2.380 a favor");
  assertEquals(asked[0].system, supplierChatReadSystemPrompt);
});

Deno.test("una respuesta que no se entiende, o una falla, queda anotada", async () => {
  const garbled = dependencies("no es json");
  assertEquals(
    (await runSupplierChatRead(garbled.deps, { readId: READ_ID, token: TOKEN })).code,
    "respuesta_invalida",
  );
  assertEquals(garbled.calls[1].args.p_error_code, "respuesta_invalida");
  const down = dependencies(new Error("sin red"));
  assertEquals(
    (await runSupplierChatRead(down.deps, { readId: READ_ID, token: TOKEN })).state,
    "failed",
  );
  const keyless = dependencies("");
  assertEquals(
    (await runSupplierChatRead({ ...keyless.deps, createMessage: null }, {
      readId: READ_ID,
      token: TOKEN,
    })).code,
    "sin_configuracion",
  );
});

Deno.test("un boleto ya usado no pregunta nada", async () => {
  const used = dependencies("{}");
  const outcome = await runSupplierChatRead(
    { ...used.deps, rpc: () => Promise.resolve({ data: null, error: null }) },
    { readId: READ_ID, token: TOKEN },
  );
  assertEquals(outcome, { state: "ignored" });
  assertEquals(used.asked.length, 0);
});

Deno.test("todo lo que se pide está explicado, y sin novedades la lista va vacía", () => {
  for (const field of supplierChatReadOutputSchema.properties.novedades.items.required) {
    assertStringIncludes(supplierChatReadSystemPrompt, `"${field}"`);
  }
  const item = supplierChatReadOutputSchema.properties.novedades.items.properties;
  for (const value of [...item.que.enum, ...item.motivo.enum, ...item.tipo.enum]) {
    assertStringIncludes(supplierChatReadSystemPrompt, `"${value}"`);
  }
  assertEquals(parseSupplierChatReadResult('{"novedades": []}'), { novedades: [] });
  assertEquals(parseSupplierChatReadResult("[]"), null);
});
