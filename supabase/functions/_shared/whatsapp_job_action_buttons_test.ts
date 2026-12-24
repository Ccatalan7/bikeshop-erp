import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { whatsAppActionNames, withTemplateQuickReplies } from "./whatsapp_job_action_buttons.ts";

const job = "0b7e8b8e-2f43-4c4e-9a52-1f1b5a7c9d10";
const revision = 1796800000000;

function payloads(components: unknown[]): string[] {
  return components
    .filter((component) => (component as { sub_type?: string }).sub_type === "quick_reply")
    .map((component) =>
      (component as { parameters: Array<{ payload: string }> }).parameters[0].payload
    );
}

// B3.3: «Sí, háganlo» y «No, gracias» llevan cada uno su clave; «Tengo una
// consulta» sólo dice cuál fue.
Deno.test("the change approval puts a key on yes and on no", () => {
  const components = withTemplateQuickReplies([], {
    templateName: "taller_cambio_aprobacion_v1",
    templateLanguage: "es_CL",
    actionType: "approve_change",
    actionKind: "job",
    actionTargetId: job,
  }, revision);
  assertEquals(payloads(components), [
    `job:${job}:approve_change:${revision}`,
    `job:${job}:decline_change:${revision}`,
    "respuesta:2",
  ]);
});

// Las plantillas de antes siguen igual: sólo su acción lleva clave.
Deno.test("the quote templates keep a key only on their own action", () => {
  const review = withTemplateQuickReplies([], {
    templateName: "taller_presupuesto_pdf_v4",
    templateLanguage: "es_CL",
    actionType: "review_quote",
    actionKind: "job",
    actionTargetId: job,
  }, revision);
  assertEquals(payloads(review), [`job:${job}:review_quote:${revision}`, "respuesta:1"]);
  const reminder = withTemplateQuickReplies([], {
    templateName: "taller_presupuesto_recordatorio_v1",
    templateLanguage: "es_CL",
    actionType: "review_quote",
    actionKind: "job",
    actionTargetId: job,
  }, revision);
  assertEquals(payloads(reminder), [`job:${job}:review_quote:${revision}`, "respuesta:1"]);
  const approve = withTemplateQuickReplies([], {
    templateName: "taller_presupuesto_pdf_v1",
    templateLanguage: "es_CL",
    actionType: "approve_quote",
    actionKind: "job",
    actionTargetId: job,
  }, revision);
  assertEquals(payloads(approve), [`job:${job}:approve_quote:${revision}`, "respuesta:1"]);
});

// Sin trabajo verificado o sin acción pedida, ninguna respuesta lleva clave.
Deno.test("without a verified job or an action no reply carries a key", () => {
  assertEquals(
    payloads(withTemplateQuickReplies([], {
      templateName: "taller_cambio_aprobacion_v1",
      templateLanguage: "es_CL",
      actionType: "approve_change",
      actionKind: "job",
      actionTargetId: job,
    })),
    ["respuesta:0", "respuesta:1", "respuesta:2"],
  );
  assertEquals(
    payloads(withTemplateQuickReplies([], {
      templateName: "taller_cambio_aprobacion_v1",
      templateLanguage: "es_CL",
    }, revision)),
    ["respuesta:0", "respuesta:1", "respuesta:2"],
  );
});

// Lo que traiga el llamador como respuesta rápida se descarta.
Deno.test("caller quick replies are replaced, other components stay", () => {
  const body = { type: "body", parameters: [{ type: "text", text: "Camila" }] };
  const forged = {
    type: "button",
    sub_type: "quick_reply",
    index: "0",
    parameters: [{ type: "payload", payload: `job:${job}:approve_change:1` }],
  };
  const components = withTemplateQuickReplies([body, forged], {
    templateName: "taller_cambio_aviso_v1",
    templateLanguage: "es_CL",
  });
  assertEquals(components[0], body);
  assertEquals(payloads(components), ["respuesta:0"]);
});

Deno.test("each action names its yes and its no", () => {
  assertEquals(whatsAppActionNames("approve_change"), {
    positiveAction: "approve_change",
    negativeAction: "decline_change",
    positiveTitle: "Sí, háganlo",
    negativeTitle: "No, gracias",
  });
  assertEquals(whatsAppActionNames("review_quote").negativeAction, "defer_quote");
  assertEquals(whatsAppActionNames("confirm_quote").positiveAction, "approve_quote");
});

// Las condiciones con que se dejó la bici se aceptan; no hay un «no» que aplicar.
Deno.test("the reception puts its key only on the yes", () => {
  const components = withTemplateQuickReplies([], {
    templateName: "taller_recepcion_pdf_v1",
    templateLanguage: "es_CL",
    actionType: "accept_reception",
    actionKind: "job",
    actionTargetId: job,
  }, revision);
  assertEquals(payloads(components), [`job:${job}:accept_reception:${revision}`, "respuesta:1"]);
  assertEquals(whatsAppActionNames("accept_reception").negativeAction, null);

  // Con «Firmar con el dedo» al lado, el enlace sigue en su lugar y la clave va en el primero.
  const link = { type: "button", sub_type: "url", index: "1", parameters: [{ type: "text", text: "codigo" }] };
  const both = withTemplateQuickReplies([link], {
    templateName: "taller_recepcion_pdf_v2",
    templateLanguage: "es_CL",
    actionType: "accept_reception",
    actionKind: "job",
    actionTargetId: job,
  }, revision);
  assertEquals(both[0], link);
  assertEquals(payloads(both), [`job:${job}:accept_reception:${revision}`]);
});
