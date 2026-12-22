import { readReceipt, type ReceiptWork } from "./transfer_receipt.ts";

const email: ReceiptWork = {
  message_id: "message",
  tenant_id: "shop",
  lease: "lease",
  mode: "shadow",
  subject: "Comprobante WEB-26-12345",
  body_text: "Transferencia realizada\nMonto $21.000\nFecha 20/12/2026\nOperación 239571304",
  attachments: [],
  recheck: false,
  eligible: true,
};

const expected = {
  completed: true,
  amount: 21000,
  order_number: "WEB-26-12345",
  reference: "239571304",
  day: "2026-12-20",
};

const forbidden = () => {
  throw new Error("Ninguna llamada externa");
};
const noNetwork = { download: forbidden, read: forbidden, usage: forbidden };

function equal(actual: unknown, expected: unknown) {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(`Lectura distinta: ${JSON.stringify(actual)}`);
  }
}

Deno.test("Sombra no descarga ni envía. Rechaza dos pedidos o dos montos", async () => {
  equal(await readReceipt(email, noNetwork), expected);
  for (const extra of [" WEB-26-12346", " Monto $100", " Fecha 21/12/2026"]) {
    equal(await readReceipt({ ...email, body_text: email.body_text + extra }, noNetwork), {});
  }
});

Deno.test("Ni las relecturas ni un correo sin pedido gastan crédito", async () => {
  equal(await readReceipt({ ...email, mode: "live", recheck: true }, noNetwork), {});
  equal(await readReceipt({ ...email, mode: "live", eligible: false }, noNetwork), {});
});

Deno.test("Lee un adjunto con Claude sin acciones, mide el gasto y descarta instrucciones", async () => {
  for (const mime_type of ["image/png", "image/jpeg", "application/pdf"]) {
    const file = { filename: "documento", size: 3, inline: false, attachment_id: "A", mime_type };
    // El logo de la firma no cuenta como otro comprobante.
    const logo = { ...file, inline: true, attachment_id: "LOGO", mime_type: "image/png" };
    const work: ReceiptWork = { ...email, mode: "live", attachments: [logo, file] };
    let recorded = false;
    const facts = await readReceipt(work, {
      download: async (id) => {
        equal(id, "A");
        return { mime_type, data_base64: "YWJj" };
      },
      read: async (request) => {
        if (request.tools) throw new Error("Sin herramientas");
        // Lo pone quien llama, con el que diga la base.
        if ("model" in request) throw new Error("El lector no elige el modelo");
        const content = (request.messages as { content: { type: string }[] }[])[0].content;
        equal(content[1].type, mime_type === "application/pdf" ? "document" : "image");
        return {
          stop_reason: "end_turn",
          usage: { input_tokens: 12, output_tokens: 8 },
          content: [{
            type: "text",
            text: JSON.stringify({ ...expected, paid: true, order_id: "otro" }),
          }],
        };
      },
      usage: async (tokens) => {
        equal(tokens.inputTokens, 12);
        equal(tokens.outputTokens, 8);
        recorded = true;
      },
    });
    equal(recorded, true);
    equal(facts, {
      completed: true,
      amount: 21000,
      day: expected.day,
      reference: expected.reference,
      order_number: expected.order_number,
    });
    equal(await readReceipt({ ...work, attachments: [file, file] }, noNetwork), {});
    equal(await readReceipt({ ...work, attachments: [logo, logo] }, noNetwork), {});
    equal(await readReceipt({ ...work, attachments: [{ ...file, size: 5000000 }] }, noNetwork), {});
  }
});

Deno.test("Una lectura incompleta, dudosa o con centavos queda para revisión", async () => {
  for (
    const [stop, text] of [["max_tokens", JSON.stringify(expected)], ["end_turn", "no es JSON"], [
      "end_turn",
      JSON.stringify({ ...expected, completed: false }),
    ], ["end_turn", JSON.stringify({ ...expected, amount: 21000.1 })]]
  ) {
    equal(
      await readReceipt({ ...email, mode: "live" }, {
        download: forbidden,
        read: async () => ({ stop_reason: stop, content: [{ type: "text", text }] }),
        usage: async () => {},
      }),
      {},
    );
  }
});

Deno.test("Una pregunta en el mismo hilo se distingue de un pago sin comprobante", async () => {
  for (const about_payment of [true, false]) {
    equal(
      await readReceipt({ ...email, mode: "live" }, {
        download: forbidden,
        read: async () => ({
          stop_reason: "end_turn",
          content: [{
            type: "text",
            text: JSON.stringify({
              completed: false,
              amount: null,
              day: null,
              reference: null,
              order_number: "WEB-26-12345",
              about_payment,
            }),
          }],
        }),
        usage: async () => {},
      }),
      { completed: false, about_payment },
    );
  }
});
