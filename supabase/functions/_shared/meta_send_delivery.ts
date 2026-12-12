// Entregar a Meta un envío ya preparado (Instagram o Messenger).
//
// La base prepara cada envío con `begin_meta_outbound_send` (o el de foto):
// deja el intento durable con su llave de idempotencia y devuelve el canal,
// la cuenta y la persona. Desde ahí, lo que falta es siempre lo mismo: leer
// la credencial del canal, pedirle a Graph que mande, y cerrar el intento
// (`mark_meta_outbound_attempt`, `accept_meta_outbound_attempt`,
// `finalize_meta_outbound_send`). Lo usan `meta-send` (una persona responde
// desde el ERP) y `chat-after-hours` (Claude responde fuera de horario): un
// solo dueño para hablar con Meta, igual que la bandeja de WhatsApp.
//
// Nunca lanza: cada camino termina en un estado HTTP y un cuerpo, los mismos
// que `meta-send` respondía antes de que esto se separara (2026-12-11).

import {
  durableMetaSendSuccess,
  metaProviderFailureDisposition,
  metaProviderFailureHttpStatus,
  type MetaSendAttemptReceipt,
  type MetaSendAttemptState,
  replayedMetaSendResponse,
} from "./meta_send_receipts.ts";
import { buildMetaSendRequest } from "./meta_send_request.ts";

type JsonRecord = Record<string, unknown>;

export type MetaDeliveryRpc = (
  fn: string,
  args: Record<string, unknown>,
) => PromiseLike<{ data: unknown; error: { code?: string; message?: string } | null }>;

export interface MetaDeliveryResult {
  status: number;
  body: JsonRecord;
}

export interface MetaDeliveryInput {
  rpc: MetaDeliveryRpc;
  /** Lo que devolvió `begin_meta_outbound_send` (o el de foto). */
  prepared: JsonRecord;
  /** El texto, si es un texto. */
  message?: string | null;
  /**
   * Sólo para una foto: el enlace firmado y corto con que Meta la baja. Nulo
   * si no se pudo preparar.
   */
  resolveImageUrl?: (prepared: JsonRecord) => Promise<string | null>;
  graphVersion: string;
  fetchImpl?: typeof fetch;
  /** Cuánto se espera a Graph. */
  timeoutMs?: number;
}

export function metaStringValue(value: unknown, maxLength = Number.MAX_SAFE_INTEGER) {
  if (typeof value !== "string") return null;
  const result = value.trim();
  return result && result.length <= maxLength ? result : null;
}

async function parseJsonResponse(response: Response) {
  const raw = await response.text();
  try {
    const value = JSON.parse(raw);
    return value && typeof value === "object" ? value as JsonRecord : {};
  } catch {
    return {};
  }
}

export function sanitizedMetaProviderResponse(value: JsonRecord) {
  const error = value.error && typeof value.error === "object" ? value.error as JsonRecord : null;
  return {
    ...(metaStringValue(value.message_id, 512)
      ? { message_id: metaStringValue(value.message_id, 512) }
      : {}),
    ...(metaStringValue(value.recipient_id, 512)
      ? { recipient_id: metaStringValue(value.recipient_id, 512) }
      : {}),
    ...(error
      ? {
        error: {
          ...(metaStringValue(error.message, 500)
            ? { message: metaStringValue(error.message, 500) }
            : {}),
          ...(metaStringValue(error.type, 120) ? { type: metaStringValue(error.type, 120) } : {}),
          ...(typeof error.code === "number" ? { code: error.code } : {}),
          ...(typeof error.error_subcode === "number"
            ? { error_subcode: error.error_subcode }
            : {}),
          ...(metaStringValue(error.fbtrace_id, 160)
            ? { fbtrace_id: metaStringValue(error.fbtrace_id, 160) }
            : {}),
        },
      }
      : {}),
  };
}

export function metaAttemptReceipt(value: JsonRecord): MetaSendAttemptReceipt {
  return {
    attempt_id: String(value.attempt_id ?? ""),
    state: String(value.state ?? "prepared") as MetaSendAttemptState,
    message_id: metaStringValue(value.message_id, 100),
    client_message_id: metaStringValue(value.client_message_id, 200),
    external_message_id: metaStringValue(value.external_message_id, 512),
    external_status: metaStringValue(value.external_status, 40),
    error_code: metaStringValue(value.error_code, 120),
    error_message: metaStringValue(value.error_message, 500),
  };
}

async function markAttempt(
  rpc: MetaDeliveryRpc,
  attemptId: string,
  state: "preflight_failed" | "provider_rejected" | "outcome_unknown",
  errorCode: string,
  errorMessage: string,
  providerResponse: JsonRecord,
) {
  try {
    const { error } = await rpc("mark_meta_outbound_attempt", {
      p_attempt_id: attemptId,
      p_state: state,
      p_error_code: errorCode,
      p_error_message: errorMessage,
      p_provider_response: providerResponse,
    });
    if (error) {
      console.error("[META-SEND] Could not persist terminal attempt", error.code);
    }
  } catch (_) {
    console.error("[META-SEND] Could not persist terminal attempt");
  }
}

function failure(
  status: number,
  attemptId: string | null,
  code: string,
  extra: { message?: string; outcomeUnknown?: boolean; retrySafe?: boolean } = {},
): MetaDeliveryResult {
  return {
    status,
    body: {
      ok: false,
      accepted: false,
      provider_accepted: false,
      outcome_unknown: extra.outcomeUnknown ?? false,
      retry_safe: extra.retrySafe ?? true,
      ...(attemptId ? { attempt_id: attemptId } : {}),
      error: extra.message ? { code, message: extra.message } : { code },
    },
  };
}

export async function deliverPreparedMetaSend(
  input: MetaDeliveryInput,
): Promise<MetaDeliveryResult> {
  const { rpc, prepared } = input;
  const fetchImpl = input.fetchImpl ?? fetch;
  const attemptId = String(prepared.attempt_id ?? "");
  if (!attemptId) {
    return { status: 500, body: { ok: false, error: { code: "invalid_send_receipt" } } };
  }

  // Un intento que ya existía: se cierra lo que quedó a medias, nunca se
  // vuelve a mandar.
  if (prepared.replayed === true) {
    const receipt = metaAttemptReceipt(prepared);
    if (receipt.state === "provider_accepted" && receipt.external_message_id) {
      const { data: finalized, error: finalizeError } = await rpc(
        "finalize_meta_outbound_send",
        {
          p_attempt_id: attemptId,
          p_external_message_id: receipt.external_message_id,
          p_provider_response: {},
        },
      );
      if (!finalizeError && finalized) {
        return {
          status: 200,
          body: durableMetaSendSuccess(metaAttemptReceipt(finalized as JsonRecord)),
        };
      }
    }
    return replayedMetaSendResponse(receipt);
  }

  const channelId = metaStringValue(prepared.channel_id, 100);
  const provider = metaStringValue(prepared.provider, 60);
  const accountId = metaStringValue(prepared.external_account_id, 512);
  const recipientId = metaStringValue(prepared.external_user_id, 512);
  if (!channelId || !provider || !accountId || !recipientId) {
    await markAttempt(
      rpc,
      attemptId,
      "preflight_failed",
      "invalid_channel_receipt",
      "El canal Meta no pudo resolverse.",
      {},
    );
    return failure(500, attemptId, "invalid_channel_receipt");
  }

  const { data: credentialData, error: credentialError } = await rpc(
    "get_meta_channel_access_token",
    { p_channel_id: channelId },
  );
  const credential = (credentialData ?? {}) as JsonRecord;
  const accessToken = metaStringValue(credential.access_token, 20_000);
  if (credentialError || !accessToken) {
    await markAttempt(
      rpc,
      attemptId,
      "preflight_failed",
      "credential_unavailable",
      "La credencial del canal Meta no está disponible.",
      {},
    );
    return failure(503, attemptId, "credential_unavailable");
  }

  // Una foto llega a Meta como un enlace firmado y corto a su objeto privado;
  // el enlace nunca se anota ni se guarda.
  let imageUrl: string | undefined;
  if (input.resolveImageUrl) {
    imageUrl = (await input.resolveImageUrl(prepared)) ?? undefined;
    if (!imageUrl) {
      await markAttempt(
        rpc,
        attemptId,
        "preflight_failed",
        "attachment_link_unavailable",
        "No se pudo preparar el enlace de la foto para Meta.",
        {},
      );
      return failure(503, attemptId, "attachment_link_unavailable", {
        message: "No se pudo preparar la foto para Meta.",
      });
    }
  }

  const sendRequest = buildMetaSendRequest({
    provider,
    accountId,
    recipientId,
    message: imageUrl ? undefined : input.message ?? undefined,
    imageUrl,
    graphVersion: input.graphVersion,
  });
  if (!sendRequest) {
    await markAttempt(
      rpc,
      attemptId,
      "preflight_failed",
      "unsupported_provider",
      "El canal Meta no admite respuestas.",
      {},
    );
    return failure(400, attemptId, "unsupported_provider", { retrySafe: false });
  }

  let providerResponse: Response;
  try {
    providerResponse = await fetchImpl(sendRequest.url, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(sendRequest.body),
      signal: AbortSignal.timeout(input.timeoutMs ?? 20_000),
    });
  } catch (error) {
    const code = error instanceof DOMException && error.name === "TimeoutError"
      ? "provider_timeout"
      : "provider_network_error";
    await markAttempt(
      rpc,
      attemptId,
      "outcome_unknown",
      code,
      "No se recibió una respuesta concluyente de Meta.",
      {},
    );
    return failure(502, attemptId, code, {
      message: "El resultado del envío no es concluyente.",
      outcomeUnknown: true,
      retrySafe: false,
    });
  }

  const rawProviderData = await parseJsonResponse(providerResponse);
  const safeProviderData = sanitizedMetaProviderResponse(rawProviderData);
  if (!providerResponse.ok) {
    const providerError = safeProviderData.error as JsonRecord | undefined;
    const providerCode = typeof providerError?.code === "number"
      ? `meta_${providerError.code}`
      : `meta_http_${providerResponse.status}`;
    const providerMessage = metaStringValue(providerError?.message, 500) ??
      "Meta rechazó el mensaje.";
    const disposition = metaProviderFailureDisposition(providerResponse.status);
    await markAttempt(
      rpc,
      attemptId,
      disposition.attemptState,
      providerCode,
      providerMessage,
      safeProviderData,
    );
    return failure(
      metaProviderFailureHttpStatus(providerResponse.status),
      attemptId,
      providerCode,
      {
        message: providerMessage,
        outcomeUnknown: disposition.outcomeUnknown,
        retrySafe: disposition.retrySafe,
      },
    );
  }

  const externalMessageId = metaStringValue(rawProviderData.message_id, 512);
  if (!externalMessageId) {
    await markAttempt(
      rpc,
      attemptId,
      "outcome_unknown",
      "provider_missing_message_id",
      "Meta respondió sin un identificador de mensaje.",
      safeProviderData,
    );
    return failure(502, attemptId, "provider_missing_message_id", {
      outcomeUnknown: true,
      retrySafe: false,
    });
  }

  const { error: acceptanceError } = await rpc("accept_meta_outbound_attempt", {
    p_attempt_id: attemptId,
    p_external_message_id: externalMessageId,
    p_provider_response: safeProviderData,
  });
  if (acceptanceError) {
    console.error("[META-SEND] Provider acceptance could not be persisted", acceptanceError.code);
    return {
      status: 202,
      body: {
        ok: true,
        accepted: true,
        provider_accepted: true,
        outcome_unknown: false,
        retry_safe: false,
        persistence_pending: true,
        attempt_id: attemptId,
        message_id: null,
        external_message_id: externalMessageId,
        external_status: "accepted",
        error: { code: "acceptance_persistence_pending" },
      },
    };
  }

  const { data: finalizedData, error: finalizeError } = await rpc(
    "finalize_meta_outbound_send",
    {
      p_attempt_id: attemptId,
      p_external_message_id: externalMessageId,
      p_provider_response: safeProviderData,
    },
  );
  if (finalizeError || !finalizedData) {
    console.error(
      "[META-SEND] Provider acceptance awaits message finalization",
      finalizeError?.code,
    );
    return replayedMetaSendResponse({
      attempt_id: attemptId,
      state: "provider_accepted",
      external_message_id: externalMessageId,
    });
  }
  return {
    status: 200,
    body: durableMetaSendSuccess(metaAttemptReceipt(finalizedData as JsonRecord)),
  };
}
