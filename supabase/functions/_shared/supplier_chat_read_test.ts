import {
  assertEquals,
  assertStringIncludes,
} from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  attachmentMediaType,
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

function dependencies(
  answer: string | Error,
  hechos: unknown = { mensajes: [] },
  adjuntos: unknown = [],
) {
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
            ? { modelo: null, hechos, adjuntos }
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

const JPEG = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 1, 2]);
const PDF = new Uint8Array([0x25, 0x50, 0x44, 0x46, 0x2d]);

Deno.test("mira lo que mandó el proveedor, cada cosa con su mensaje", async () => {
  const { deps, calls, asked } = dependencies(
    JSON.stringify({
      novedades: [],
      documentos: [{
        mensaje: 21,
        clase: "cotizacion",
        numero: "400123",
        lineas: [],
        total: 150500,
      }],
      respuestas: [{
        pedido: "c2290041",
        manda: 0,
        mensajes: [22],
        cita: "no me queda",
        seguro: true,
      }],
      a_transferir: { monto: 150500, mensaje: 23 },
    }),
    { mensajes: [] },
    [
      { n: 20, bucket: "chat-attachments", path: "a/cotizacion.pdf" },
      { n: 21, bucket: "chat-attachments", path: "a/imagen.jpg" },
      { n: 22, bucket: "chat-attachments", path: "a/perdida.jpg" },
      { n: 23, bucket: "otro-bucket", path: "a/ajena.jpg" },
    ],
  );
  const opened: string[] = [];
  await runSupplierChatRead({
    ...deps,
    downloadAttachment: (bucket, path) => {
      opened.push(`${bucket}/${path}`);
      return Promise.resolve(
        path.endsWith(".pdf") ? PDF : path.endsWith("imagen.jpg") ? JPEG : null,
      );
    },
  }, { readId: READ_ID, token: TOKEN });
  const content = (asked[0].messages as { content: Record<string, unknown>[] }[])[0].content;
  assertEquals(content.map((block) => block.type), [
    "text",
    "text",
    "document",
    "text",
    "image",
    "text",
    "text",
  ]);
  assertStringIncludes(String(content[1].text), "mensaje 20");
  assertStringIncludes(String(content[3].text), "mensaje 21");
  assertEquals(content[4].source, { type: "base64", media_type: "image/jpeg", data: "/9j/4AEC" });
  // El que no se pudo abrir se dice, y de otro lugar no se baja nada.
  assertStringIncludes(String(content[5].text), "22 no se pudo abrir");
  assertStringIncludes(String(content[6].text), "23 no se pudo abrir");
  assertEquals(opened.some((path) => path.startsWith("otro-bucket")), false);
  const result = calls[1].args.p_result as Record<string, unknown>;
  assertEquals((result.documentos as unknown[]).length, 1);
  assertEquals((result.respuestas as Record<string, unknown>[])[0].manda, 0);
  assertEquals(result.a_transferir, { monto: 150500, mensaje: 23 });
});

Deno.test("qué es un archivo lo dicen sus bytes, no su nombre", () => {
  assertEquals(attachmentMediaType(JPEG), "image/jpeg");
  assertEquals(attachmentMediaType(PDF), "application/pdf");
  assertEquals(attachmentMediaType(new Uint8Array([0x89, 0x50, 0x4e, 0x47])), "image/png");
  assertEquals(attachmentMediaType(new Uint8Array([1, 2, 3])), null);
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
  const { documentos, respuestas, a_transferir } = supplierChatReadOutputSchema.properties;
  for (
    const field of [
      ...supplierChatReadOutputSchema.required,
      ...documentos.items.required,
      ...documentos.items.properties.lineas.items.required,
      ...documentos.items.properties.clase.enum,
      ...respuestas.items.required,
      ...a_transferir.required,
    ]
  ) {
    assertStringIncludes(supplierChatReadSystemPrompt, `"${field}"`);
  }
  assertEquals(parseSupplierChatReadResult('{"novedades": []}'), {
    novedades: [],
    documentos: [],
    respuestas: [],
    a_transferir: null,
  });
  // Un cero es que nadie escribió un total.
  assertEquals(
    parseSupplierChatReadResult('{"novedades": [], "a_transferir": {"monto": 0, "mensaje": 0}}')
      ?.a_transferir,
    null,
  );
  assertEquals(parseSupplierChatReadResult("[]"), null);
});
