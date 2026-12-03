// One way to send the workshop quote (2026-12-03).
//
// Until then the chat's «Aprobación de presupuesto» asked whatsapp-send for
// an interactive card with «Rechazar» and «Aprobar» and nothing else: no PDF,
// no lines, no total. In the three weeks before, 13 of those went out next to
// 16 notices with the PDF; 5 failed (131047: a card is not a template, so it
// needs the customer's last 24 hours) and in 4 of the 8 that arrived the
// customer wrote that they could not read the quote. Two approved blind.
//
// The card is retired. A request for it — an app version that still has the
// old button — becomes the database's only send, `send_job_quote_v1`: the
// same template, PDF and buttons as the notice of «Esperando aprobación».

type JsonRecord = Record<string, unknown>;

export interface LegacyQuoteCardRequest {
  type?: unknown;
  actionType?: unknown;
  actionTargetId?: unknown;
  jobId?: unknown;
  conversationId?: unknown;
  templateName?: unknown;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function text(value: unknown) {
  return typeof value === "string" ? value.trim() : "";
}

// The retired card: an interactive message that asks to approve a quote. The
// template notice also carries `approve_quote` or `review_quote`, but it is a
// template; the summary of «Revisar y aprobar» is `confirm_quote`.
export function isLegacyQuoteCard(request: LegacyQuoteCardRequest): boolean {
  return request.type === "interactive" && request.actionType === "approve_quote";
}

// What `send_job_quote_v1` takes, or null when the request names no job.
export function legacyQuoteCardArguments(
  request: LegacyQuoteCardRequest,
): { p_job_id: string; p_conversation_id: string | null } | null {
  const jobId = text(request.actionTargetId) || text(request.jobId);
  if (!UUID.test(jobId)) return null;
  const conversationId = text(request.conversationId);
  return {
    p_job_id: jobId,
    p_conversation_id: UUID.test(conversationId) ? conversationId : null,
  };
}

export interface LegacyQuoteCardAnswer {
  status: number;
  body: JsonRecord;
}

// The answer for the app. An accepted send is the queue's own receipt, which
// every app version already reads. A refusal is never retried nor sent by
// hand through wa.me (`retry_safe: false`): that would be the card without
// its document again.
export function legacyQuoteCardAnswer(
  result: unknown,
  failure?: { code?: unknown; message?: unknown } | null,
): LegacyQuoteCardAnswer {
  if (failure) {
    const code = text(failure.code);
    return {
      status: code === "42501" ? 403 : 500,
      body: {
        error: code === "42501"
          ? "Tu usuario no puede enviar mensajes por WhatsApp."
          : "No se pudo enviar el presupuesto.",
        code: code || "quote_send_failed",
        retry_safe: false,
      },
    };
  }
  const record = (result && typeof result === "object") ? result as JsonRecord : {};
  if (record.ok === true && record.accepted === true && text(record.message_id)) {
    return { status: 200, body: record };
  }
  return {
    status: 409,
    body: {
      error: text(record.message) || "No se pudo enviar el presupuesto.",
      code: text(record.reason) || "quote_not_sent",
      retry_safe: false,
    },
  };
}
