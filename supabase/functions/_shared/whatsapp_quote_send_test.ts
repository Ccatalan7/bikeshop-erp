import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  isLegacyQuoteCard,
  legacyQuoteCardAnswer,
  legacyQuoteCardArguments,
} from "./whatsapp_quote_send.ts";

const JOB = "9f032a00-0000-4000-8000-000000000211";
const CHAT = "9f032a00-0000-4000-8000-000000000311";

Deno.test("only the card without its document is the retired one", () => {
  assertEquals(isLegacyQuoteCard({ type: "interactive", actionType: "approve_quote" }), true);
  // The notice of the status change: a template with its PDF.
  assertEquals(
    isLegacyQuoteCard({
      type: "template",
      actionType: "approve_quote",
      templateName: "taller_presupuesto_pdf_v2",
    }),
    false,
  );
  assertEquals(isLegacyQuoteCard({ type: "template", actionType: "review_quote" }), false);
  // The summary «Revisar y aprobar» asks for.
  assertEquals(isLegacyQuoteCard({ type: "interactive", actionType: "confirm_quote" }), false);
  assertEquals(isLegacyQuoteCard({ type: "interactive", actionType: "pay_now" }), false);
  assertEquals(isLegacyQuoteCard({ type: "interactive", actionType: "confirm_delivery" }), false);
});

Deno.test("the old button sends the job and the chat it was pressed in", () => {
  assertEquals(
    legacyQuoteCardArguments({ actionTargetId: JOB, conversationId: CHAT }),
    { p_job_id: JOB, p_conversation_id: CHAT },
  );
  assertEquals(
    legacyQuoteCardArguments({ jobId: ` ${JOB} ` }),
    { p_job_id: JOB, p_conversation_id: null },
  );
  assertEquals(legacyQuoteCardArguments({ actionTargetId: "PG-00123" }), null);
  assertEquals(legacyQuoteCardArguments({}), null);
});

Deno.test("an accepted send is the queue's receipt, as every app version reads it", () => {
  const receipt = {
    ok: true,
    accepted: true,
    queued: true,
    retry_safe: false,
    external_status: "queued",
    message_id: "9f032a00-0000-4000-8000-000000000440",
    template_name: "taller_presupuesto_pdf_v4",
  };
  assertEquals(legacyQuoteCardAnswer(receipt), { status: 200, body: receipt });
});

Deno.test("a refusal says why and is never sent by hand", () => {
  assertEquals(
    legacyQuoteCardAnswer({
      ok: false,
      accepted: false,
      retry_safe: false,
      reason: "no_lines",
      message: "El presupuesto todavía no tiene trabajos ni repuestos.",
    }),
    {
      status: 409,
      body: {
        error: "El presupuesto todavía no tiene trabajos ni repuestos.",
        code: "no_lines",
        retry_safe: false,
      },
    },
  );
  assertEquals(legacyQuoteCardAnswer(null), {
    status: 409,
    body: {
      error: "No se pudo enviar el presupuesto.",
      code: "quote_not_sent",
      retry_safe: false,
    },
  });
  // An accepted answer without its message is not a receipt.
  assertEquals(legacyQuoteCardAnswer({ ok: true, accepted: true }).status, 409);
});

Deno.test("a database failure is not a receipt either", () => {
  assertEquals(
    legacyQuoteCardAnswer(null, { code: "42501", message: "Active messaging staff required" }),
    {
      status: 403,
      body: {
        error: "Tu usuario no puede enviar mensajes por WhatsApp.",
        code: "42501",
        retry_safe: false,
      },
    },
  );
  assertEquals(legacyQuoteCardAnswer(null, { message: "timeout" }), {
    status: 500,
    body: {
      error: "No se pudo enviar el presupuesto.",
      code: "quote_send_failed",
      retry_safe: false,
    },
  });
});
