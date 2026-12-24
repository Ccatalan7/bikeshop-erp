// Las respuestas de una tarjeta o una plantilla que actúan sobre un trabajo.
// Viven aquí, no en whatsapp-send, para que lo que dice cada botón y la clave
// que lleva tengan una sola dueña y se puedan probar sin el servidor.

import { buildJobActionToken } from "./whatsapp_action_tokens.ts";
import { findWhatsAppTemplate } from "./whatsapp_templates.ts";
import { stringValue } from "./messaging_attachments.ts";

type JsonRecord = Record<string, unknown>;

export interface WhatsAppActionNames {
  positiveAction: string;
  /// Null cuando no hay un «no» que aplicar.
  negativeAction: string | null;
  positiveTitle: string;
  negativeTitle: string | null;
}

/// Las dos respuestas de una acción: la que la acepta y la que no.
export function whatsAppActionNames(actionType: string): WhatsAppActionNames {
  if (actionType === "approve_quote") {
    return {
      positiveAction: "approve_quote",
      negativeAction: "reject_quote",
      positiveTitle: "Aprobar",
      negativeTitle: "Rechazar",
    };
  }
  // El presupuesto en dos toques (2026-12-02): la plantilla v3 sólo pide el
  // resumen (`review_quote`); el resumen es la tarjeta que aprueba
  // (`approve_quote`) o deja para después (`defer_quote`). Ninguna rechaza.
  if (actionType === "review_quote") {
    return {
      positiveAction: "review_quote",
      negativeAction: "defer_quote",
      positiveTitle: "Revisar y aprobar",
      negativeTitle: "Todavía no",
    };
  }
  if (actionType === "confirm_quote") {
    return {
      positiveAction: "approve_quote",
      negativeAction: "defer_quote",
      positiveTitle: "Sí, apruebo",
      negativeTitle: "Todavía no",
    };
  }
  // Un cambio después de la aprobación (B3.3, `taller_cambio_aprobacion_v1`):
  // «Sí, háganlo» lo aprueba y «No, gracias» deja sus líneas como no
  // aceptadas.
  if (actionType === "approve_change") {
    return {
      positiveAction: "approve_change",
      negativeAction: "decline_change",
      positiveTitle: "Sí, háganlo",
      negativeTitle: "No, gracias",
    };
  }
  // Las condiciones con que se dejó la bici (`taller_recepcion_pdf_v1` y `_v2`):
  // quien no quiere aceptarlas no toca nada o consulta.
  if (actionType === "accept_reception") {
    return {
      positiveAction: "accept_reception",
      negativeAction: null,
      positiveTitle: "Acepto las condiciones",
      negativeTitle: null,
    };
  }
  if (actionType === "confirm_delivery") {
    return {
      positiveAction: "confirm_delivery",
      negativeAction: "cancel_delivery",
      positiveTitle: "Confirmar",
      negativeTitle: "Rechazar",
    };
  }
  if (actionType === "pay_now") {
    return {
      positiveAction: "confirm_invoice",
      negativeAction: "reject_invoice",
      positiveTitle: "Pagar",
      negativeTitle: "Rechazar",
    };
  }
  return {
    positiveAction: actionType,
    negativeAction: `reject_${actionType}`,
    positiveTitle: "Aceptar",
    negativeTitle: "Rechazar",
  };
}

export interface TemplateQuickReplyRequest {
  templateName?: string;
  templateLanguage?: string;
  actionType?: string;
  actionKind?: string;
  actionTargetId?: unknown;
}

/// Las respuestas rápidas de una plantilla del catálogo (20261107130000).
/// Las que llevan una de las dos respuestas de la acción pedida reciben la
/// clave de un solo uso del trabajo verificado, la misma que una tarjeta de
/// acción; las demás, sólo un aviso de cuál fue. Lo que traiga el llamador
/// como respuesta rápida se descarta: la clave la pone siempre el servidor.
export function withTemplateQuickReplies(
  components: readonly unknown[],
  request: TemplateQuickReplyRequest,
  actionRevisionMs?: number,
): unknown[] {
  const definition = findWhatsAppTemplate(request.templateName, request.templateLanguage);
  const quickReplies = (definition?.buttons ?? [])
    .map((button, index) => ({ button, index }))
    .filter(({ button }) => button.type === "QUICK_REPLY");
  if (quickReplies.length === 0) return [...components];
  const rest = components.filter((component) => {
    if (!component || typeof component !== "object") return true;
    const record = component as JsonRecord;
    return !(String(record.type ?? "").toLowerCase() === "button" &&
      String(record.sub_type ?? "").toLowerCase() === "quick_reply");
  });
  const jobId = request.actionKind === "job" ? stringValue(request.actionTargetId) : null;
  const names = request.actionType ? whatsAppActionNames(request.actionType) : null;
  const answers = new Set(names ? [names.positiveAction, names.negativeAction] : []);
  return [
    ...rest,
    ...quickReplies.map(({ button, index }) => {
      const action = button.type === "QUICK_REPLY" ? button.action : undefined;
      const payload = action && answers.has(action) && jobId && actionRevisionMs
        ? buildJobActionToken({ jobId, action, revisionMs: actionRevisionMs })
        : `respuesta:${index}`;
      return {
        type: "button",
        sub_type: "quick_reply",
        index: String(index),
        parameters: [{ type: "payload", payload }],
      };
    }),
  ];
}

/// Lo que el chat guarda de una plantilla que salió: todo menos el código de un
/// botón con enlace. Es la llave con que el cliente entra a lo suyo —su cuenta,
/// su recepción por firmar— y va sólo a su celular.
export function withoutLinkCodes(payload: JsonRecord): JsonRecord {
  const template = payload.template as JsonRecord | undefined;
  if (!template || !Array.isArray(template.components)) return payload;
  return {
    ...payload,
    template: {
      ...template,
      components: template.components.map((component: JsonRecord) =>
        component?.type === "button" && component.sub_type === "url"
          ? { ...component, parameters: [{ type: "text", text: "…" }] }
          : component
      ),
    },
  };
}
