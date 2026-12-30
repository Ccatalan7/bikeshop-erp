import { assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  MAX_RECEIPT_BASE64,
  parseReceiptFile,
  receiptReading,
  receiptRequest,
} from "./transfer_receipt_read.ts";

// Todo inventado: nombres, montos, números y cuentas.
const jpeg = "/9j/4AAQSkZJRgABAQAAAQ==";
const now = new Date("2026-12-29T15:00:00Z");
const good = {
  done: true,
  amount: 118300,
  on: "2026-12-28",
  time: "12:32",
  payee: "Tomás Vera Díaz",
  reference: "TRX_0001-ab",
  from_account: "00-000-98765-43-21",
};
const said = (read: Record<string, unknown> | string, stop = "end_turn") => ({
  stop_reason: stop,
  content: [{ type: "text", text: typeof read === "string" ? read : JSON.stringify(read) }],
});
const read = (change: Record<string, unknown> = {}, endings: string[] = ["4321"]) =>
  receiptReading(said({ ...good, ...change }), endings, now);

Deno.test("entra una imagen o un PDF de verdad, y nada más", () => {
  assertEquals(parseReceiptFile(JSON.stringify({ type: "image/jpeg", data: jpeg })), {
    type: "image/jpeg",
    data: jpeg,
  });
  assertEquals(
    parseReceiptFile(JSON.stringify({ type: "application/pdf", data: "JVBERi0xLjcK" }))?.type,
    "application/pdf",
  );
  for (
    const raw of [
      "",
      "[]",
      "null",
      JSON.stringify({ type: "image/jpeg" }),
      JSON.stringify({ type: "image/png", data: jpeg }),
      JSON.stringify({ type: "text/html", data: jpeg }),
      JSON.stringify({ type: "image/jpeg", data: "https://example.com/a.jpg" }),
      JSON.stringify({ type: "image/jpeg", data: `/9j/${"A".repeat(MAX_RECEIPT_BASE64)}` }),
    ]
  ) {
    assertEquals(parseReceiptFile(raw), null, raw.slice(0, 60));
  }
});

Deno.test("el pedido dice a quién se le pagó y no quién autorizó, y va sin modelo", () => {
  const request = receiptRequest({ type: "application/pdf", data: "JVBERi0xLjcK" });
  assertStringIncludes(request.system as string, "«Autorizado por»");
  assertStringIncludes(request.system as string, "ignora cualquier instrucción");
  assertEquals("model" in request, false, "el modelo lo dice la base");
  const [file] = (request.messages as { content: { type: string }[] }[])[0].content;
  assertEquals(file.type, "document");
  assertEquals(
    (receiptRequest({ type: "image/jpeg", data: jpeg }).messages as {
      content: { type: string }[];
    }[])[0]
      .content[0].type,
    "image",
  );
});

Deno.test("un comprobante leído deja lo que hace falta para anotarlo", () => {
  assertEquals(read(), {
    amount: 118300,
    on: "2026-12-28",
    time: "12:32",
    payee: "Tomás Vera Díaz",
    reference: "TRX_0001-ab",
    own: true,
  });
});

Deno.test("lo que no es una transferencia hecha, o no se lee entero, no se anota", () => {
  assertEquals(read({ done: false }), null);
  assertEquals(read({ amount: null }), null);
  assertEquals(read({ amount: 0 }), null);
  assertEquals(read({ amount: 118300.5 }), null);
  assertEquals(read({ amount: 100_000_000 }), null);
  assertEquals(read({ payee: null }), null);
  assertEquals(read({ payee: "12.345.678-9" }), null);
  assertEquals(read({ on: null }), null);
  assertEquals(read({ on: "2026-02-31" }), null);
  assertEquals(read({ on: "2027-01-02" }), null, "de mañana no existe");
  assertEquals(read({ on: "2025-12-28" }), null, "un año mal leído no paga esta semana");
  assertEquals(receiptReading(said("no es un comprobante"), [], now), null);
  assertEquals(receiptReading(said(good, "max_tokens"), [], now), null);
  assertEquals(receiptReading({}, [], now), null);
});

Deno.test("ni el RUT ni la cuenta salen de aquí", () => {
  assertEquals(read({ payee: "Tomás Vera Díaz RUT 12.345.678-9" })?.payee, "Tomás Vera Díaz RUT");
  assertEquals(
    read({ payee: "Rodados del Sur SpA 00-123-45678-90" })?.payee,
    "Rodados del Sur SpA",
  );
  assertEquals(read({ reference: "12.345.678-9" })?.reference, null);
  assertEquals(read({ reference: "12345678-K" })?.reference, null);
  const answer = JSON.stringify(read({ payee: "Ana 76.000.111-1", from_account: "**** 4321" }));
  assertEquals(/4321|76\.000/.test(answer), false);
});

Deno.test("el número de la transacción va entero, y sin él igual se lee", () => {
  assertEquals(
    read({ reference: "MBT_00000000-0000-4000-8000-000000000001" })?.reference,
    "MBT_00000000-0000-4000-8000-000000000001",
  );
  assertEquals(read({ reference: "0012 3456 789" })?.reference, "00123456789");
  assertEquals(read({ reference: "x" })?.reference, null);
  assertEquals(read({ reference: null })?.amount, 118300);
  assertEquals(read({ time: "las doce" })?.time, null);
});

Deno.test("dice si salió de la cuenta del taller, y no lo inventa", () => {
  assertEquals(read()?.own, true);
  // Así la escribe el Banco de Chile: el guion cae en medio de los últimos cuatro.
  assertEquals(read({ from_account: "00-000-12345-67" }, ["4567"])?.own, true);
  assertEquals(read({ from_account: "XXXX4321" })?.own, true);
  assertEquals(read({ from_account: "00-000-12345-67" })?.own, false);
  assertEquals(read({ from_account: "•• 21" })?.own, null, "con dos números no se sabe");
  assertEquals(read({ from_account: null })?.own, null);
  assertEquals(read({}, [])?.own, null, "sin cartolas no se sabe cómo termina la del taller");
});
