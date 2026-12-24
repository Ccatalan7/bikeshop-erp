// Las plantillas aprobadas de WhatsApp viven aquí y en un solo lugar: las usa
// el gestor de plantillas para desplegarlas en Meta, y el asistente para
// previsualizar EXACTAMENTE lo que le llegará al cliente antes de enviar.
// Duplicarlas sería garantizar que un día digan cosas distintas.

/// Un encabezado con archivo: el documento viaja dentro de la plantilla. Es la
/// única forma de mandarle un archivo a quien no escribió en las últimas 24 h
/// (fuera de esa ventana Meta rechaza un documento suelto).
export interface TemplateHeaderDefinition {
  format: "DOCUMENT";
  /// Lo que Meta acepta en un encabezado DOCUMENT: sólo PDF.
  acceptedContentTypes: readonly string[];
  /// El PDF de ejemplo que se sube con la plantilla para la revisión de Meta.
  sampleFilename: string;
  sampleLines: readonly string[];
  /// Quién pone el archivo. Sin esto, el equipo lo adjunta (una reserva
  /// privada de la conversación). `workshop_notice`: lo dibuja el servidor de
  /// la tienda con el código de un solo uso que deja la base en el aviso
  /// (`templateDocumentToken`, 20261107130000); el llamador nunca lo aporta.
  serverDocument?: "workshop_notice";
}

/// Una plantilla de autenticación: Meta fija el texto («123456 es tu código
/// de verificación.»), la recomendación de seguridad y el aviso de
/// vencimiento; el botón copia el código.
export interface TemplateAuthenticationDefinition {
  codeExpirationMinutes: number;
  addSecurityRecommendation: boolean;
  copyCodeButtonText: string;
}

/// Un botón de la plantilla. Uno de link lleva `{{1}}` sólo al final (así lo
/// exige Meta) y el sufijo se manda al enviar sin caracteres especiales: Meta
/// pide codificarlos, y un `#` codificado deja de ser fragmento. Lo fijo del
/// link, `#` incluido, va en `url`. Uno de respuesta rápida contesta con su
/// texto, que llega al chat del ERP.
export type TemplateButtonDefinition =
  | { type: "URL"; text: string; url: string; example?: string }
  | {
    type: "QUICK_REPLY";
    text: string;
    /// La acción del trabajo que dispara al tocarla: whatsapp-send le pone
    /// la clave de un solo uso de la tarjeta (`job:<id>:<acción>:<revisión>`)
    /// y `apply_whatsapp_job_action` la aplica. Sin acción, sólo responde.
    /// `review_quote` no aprueba: pide el resumen para confirmar.
    /// `approve_change` y `decline_change` son el sí y el no a un cambio
    /// después de la aprobación (B3.3). `accept_reception` es el sí a las
    /// condiciones con que se dejó la bici.
    action?:
      | "approve_quote"
      | "review_quote"
      | "approve_change"
      | "decline_change"
      | "accept_reception";
  };

export interface TemplateDefinition {
  name: string;
  language: string;
  category: "UTILITY" | "MARKETING" | "AUTHENTICATION";
  body: string;
  examples: string[];
  allowCategoryChange?: boolean;
  header?: TemplateHeaderDefinition;
  authentication?: TemplateAuthenticationDefinition;
  /// El título del mensaje, en negrita (HEADER TEXT, sin parámetros).
  headerText?: string;
  /// Un mapa del lugar arriba del mensaje (HEADER LOCATION); el punto, el
  /// nombre y la dirección se mandan al enviar.
  headerLocation?: boolean;
  /// El pie gris bajo el texto (FOOTER).
  footer?: string;
  buttons?: readonly TemplateButtonDefinition[];
}

/// Una plantilla que es sólo texto: la única que Direct Send puede mandar
/// como texto plano sin perder nada. Con título, mapa, pie, botones o archivo
/// tiene que viajar como plantilla (2026-11-07: los avisos del taller llegaban
/// como texto y su link largo parecía estafa).
export function isPlainBodyTemplate(template: TemplateDefinition): boolean {
  return template.header == null &&
    template.authentication == null &&
    template.headerText == null &&
    template.headerLocation !== true &&
    template.footer == null &&
    (template.buttons?.length ?? 0) === 0;
}

/// Los componentes con que se crea una plantilla en Meta (sin las de
/// autenticación, cuyo texto pone Meta). `headerHandle` es el ejemplo ya
/// subido de un encabezado con archivo.
export function buildTemplateCreationComponents(
  template: TemplateDefinition,
  headerHandle?: string,
): Record<string, unknown>[] {
  const components: Record<string, unknown>[] = [];
  if (template.header) {
    if (!headerHandle) throw new Error("header_handle_required");
    components.push({
      type: "HEADER",
      format: template.header.format,
      example: { header_handle: [headerHandle] },
    });
  } else if (template.headerLocation) {
    components.push({ type: "HEADER", format: "LOCATION" });
  } else if (template.headerText) {
    components.push({ type: "HEADER", format: "TEXT", text: template.headerText });
  }
  components.push({
    type: "BODY",
    text: template.body,
    example: { body_text: [template.examples] },
  });
  if (template.footer) {
    components.push({ type: "FOOTER", text: template.footer });
  }
  if (template.buttons?.length) {
    components.push({
      type: "BUTTONS",
      buttons: template.buttons.map((button) =>
        button.type === "QUICK_REPLY"
          ? { type: "QUICK_REPLY", text: button.text }
          : button.url.includes("{{1}}")
          ? {
            type: "URL",
            text: button.text,
            url: button.url,
            example: [button.url.replace("{{1}}", button.example ?? "")],
          }
          : { type: "URL", text: button.text, url: button.url }
      ),
    });
  }
  return components;
}

/// La plantilla con PDF adjunto: cliente o proveedor que no ha escrito en 24 h.
export const documentAttachedTemplateName = "documento_adjunto_v1";

/// El pedido de reseña de Google que sale solo después de una entrega.
export const reviewRequestTemplateName = "resena_google_v1";

/// El código con que una cuenta del portal confirma su teléfono.
export const phoneVerificationTemplateName = "codigo_verificacion_v1";

/// Los avisos del taller al cliente (20261105130000). Los manda la base
/// (`workshop_notice_dispatch_whatsapp_internal`) con este mismo texto:
/// cambiarlo aquí es cambiarlo allá y volver a revisión en Meta.
export const workshopReceivedTemplateName = "taller_recibida_v1";
export const workshopQuoteReadyTemplateName = "taller_presupuesto_v1";
export const workshopReadyTemplateName = "taller_lista_v1";
export const workshopDeliveredTemplateName = "taller_entregada_v1";
export const workshopNoticeTemplateNames = [
  workshopReceivedTemplateName,
  workshopQuoteReadyTemplateName,
  workshopReadyTemplateName,
  workshopDeliveredTemplateName,
] as const;

/// Los avisos con título, pie y botón (20261107120000; dueño, 2026-11-07:
/// «parecen de esos SPAM que te mandan desde la cárcel»). El link largo sale
/// del texto: el botón lleva al cliente a su ficha con el código como sufijo.
/// «Listo para retirar» trae el mapa del taller arriba del mensaje. La base
/// las prefiere apenas Meta las aprueba; mientras tanto siguen las `_v1`.
export const workshopReceivedV2TemplateName = "taller_recibida_v2";
export const workshopQuoteReadyV2TemplateName = "taller_presupuesto_v2";
export const workshopReadyV2TemplateName = "taller_lista_v2";
export const workshopDeliveredV2TemplateName = "taller_entregada_v2";
export const workshopNoticeV2TemplateNames = [
  workshopReceivedV2TemplateName,
  workshopQuoteReadyV2TemplateName,
  workshopReadyV2TemplateName,
  workshopDeliveredV2TemplateName,
] as const;

/// «Lista para retirar» con el mapa y palabras de retiro (20261107140000):
/// Meta dejó la `_v2` como MARKETING, y un aviso sale sólo con una de
/// servicio (UTILITY).
export const workshopReadyV3TemplateName = "taller_lista_v3";

/// La versión con el PDF arriba (20261107130000; dueño, 2026-11-07, sobre
/// el lienzo premium: «perfecto, me gustaron todos»): el presupuesto con su
/// monto y «Aprobar presupuesto» / «Tengo una consulta», y el comprobante con
/// «Guardar en mi cuenta». El PDF lo dibuja el servidor de la tienda al
/// enviar; la base las prefiere sólo con la tienda lista para dibujarlos.
export const workshopQuotePdfTemplateName = "taller_presupuesto_pdf_v1";
export const workshopDeliveredPdfTemplateName = "taller_entregada_pdf_v1";

/// El pedido de reseña con botón en vez del link de Google en el texto.
export const reviewRequestV2TemplateName = "resena_google_v2";

/// Los avisos con trato humano (dueño, 2026-11-08: «para de centrarte tanto
/// en que lo más importante es el número de trabajo… el contacto humano con
/// el cliente es lo primero»). Nombran la bici o el componente (`{{2}}`, lo
/// mismo que en `taller_recibida_v2`) en vez del número de trabajo, y el
/// presupuesto ya no dice el monto: el número y la plata siguen en el PDF y
/// en la ficha. La base los prefiere apenas Meta los aprueba como UTILITY;
/// mientras tanto siguen los anteriores.
export const workshopReceivedV3TemplateName = "taller_recibida_v3";
export const workshopQuotePdfV2TemplateName = "taller_presupuesto_pdf_v2";
export const workshopReadyV4TemplateName = "taller_lista_v4";
export const workshopDeliveredPdfV2TemplateName = "taller_entregada_pdf_v2";
export const reviewRequestV3TemplateName = "resena_google_v3";

/// El presupuesto que se aprueba en dos toques (dueño, 2026-12-02, lienzo
/// «Presupuesto por WhatsApp»: «algunos aprietan el mensaje para ver el
/// presupuesto y sin querer marcan aprobado… eso puede generar mucha
/// desconfianza»). «Revisar y aprobar» no aprueba: manda el resumen con
/// «Sí, apruebo», «Todavía no» y «Tengo una consulta», y sólo «Sí, apruebo»
/// aprueba. Sale cuando `company_settings.workshop_quote_review_step` la
/// enciende para el número del cliente (o para todos con `on`).
export const workshopQuotePdfV3TemplateName = "taller_presupuesto_pdf_v3";

/// La v3 con el texto que dice dónde está el PDF (dueño, 2026-12-02: WhatsApp
/// muestra el archivo arriba sin ícono y «no queda claro dónde apretar»). La
/// base la prefiere a la v3 apenas Meta la aprueba.
export const workshopQuotePdfV4TemplateName = "taller_presupuesto_pdf_v4";

/// Los avisos del ciclo del trabajo por etapas
/// (docs/architecture/ciclo-del-trabajo-por-etapas.md), creados en Meta por
/// Claude el 2026-12-09 con este mismo texto:
/// - el cambio que pide el sí del cliente y el que sólo se le cuenta (B3.3),
///   con el título «Actualización de tu servicio», que Meta pidió para
///   dejarlos como aviso y no como venta;
/// - «Puede retirarla», al pasar a Retiro sin servicio (B6.1);
/// - los recordatorios del presupuesto sin respuesta y de la bici sin retirar
///   (B6.2), que la base anota en sombra hasta que su interruptor diga `on`.
export const workshopChangeApprovalTemplateName = "taller_cambio_aprobacion_v1";
export const workshopChangeNoticeTemplateName = "taller_cambio_aviso_v1";
export const workshopReleasedTemplateName = "taller_puede_retirar_v1";
export const workshopQuoteReminderTemplateName = "taller_presupuesto_recordatorio_v1";
export const workshopPickupReminderTemplateName = "taller_retiro_recordatorio_v1";

/// El aviso de mantención que pide el propio cliente (20261218015000). El
/// comprobante pregunta al final si quiere que le avisen en `{{4}}`, y «Sí,
/// avísame» queda anotado con su fecha y su texto: sin ese sí no se le
/// escribe. Meses después sale el segundo, que dice qué le pidió y qué quedó
/// pendiente en esa bicicleta, con «No avisarme más» a la vista.
export const workshopDeliveredPdfV3TemplateName = "taller_entregada_pdf_v3";
export const workshopMaintenanceTemplateName = "taller_mantencion_v1";

/// Para cuándo llega lo que espera su trabajo, y si se atrasó (20261218032000).
/// Salen donde `company_settings.job_parts_tell` los enciende.
export const workshopPartOrderedTemplateName = "taller_repuesto_pedido_v1";
export const workshopPartLateTemplateName = "taller_repuesto_atraso_v1";

/// La recepción que el cliente acepta (20261224020000; dueño, 2026-12-23: «me
/// gustó lo que armaste de los documentos y la firma o aprobacion por
/// whatsapp»): el PDF con el estado en que llegó y las condiciones, con «Acepto
/// las condiciones»; la misma ya firmada en el taller, sin nada que aceptar;
/// «Lista» con la fecha hasta la que el retiro es sin costo; y el aviso tres días
/// antes de que empiece el bodegaje. Salen donde `workshop_reception_mode` está
/// encendido y a quien le corresponde.
export const workshopReceptionPdfTemplateName = "taller_recepcion_pdf_v1";
/// La que además se puede firmar con el dedo (20261224080000; dueño, 2026-12-24:
/// «pensé que daría la opción para firmarla en el WhatsApp»). WhatsApp no tiene
/// dónde dibujar: «Firmar con el dedo» abre esa recepción en la tienda.
export const workshopReceptionPdfV2TemplateName = "taller_recepcion_pdf_v2";
export const workshopReceptionSignedTemplateName = "taller_recepcion_firmada_v1";
export const workshopReadyV5TemplateName = "taller_lista_v5";
export const workshopStorageNoticeTemplateName = "taller_bodegaje_aviso_v2";

/// El pie de todos los avisos con botón.
export const workshopNoticeFooter = "Viñabike · Taller de bicicletas";

/// El botón de un aviso abre la ficha del cliente en la tienda con un código
/// para crear o entrar a su cuenta (`customer_portal_claim_codes`, 120 días).
/// La dirección fija es la de la tienda al crear la plantilla: si la tienda
/// cambiara de dominio, va una versión nueva.
export const workshopNoticeClaimUrl = "https://vinabike.cl/cuenta/vincular#c={{1}}";
const workshopNoticeClaimExample = "Qx7mP2kR9vT4wL8nB3cF6hJ1sD5gY0aZ";

/// La página donde el cliente firma su recepción, con el código de ese mensaje
/// (`mechanic_job_reception_links`, 120 días).
export const workshopReceptionSignUrl = "https://vinabike.cl/cuenta/firmar#c={{1}}";

export const defaultWhatsAppTemplates: TemplateDefinition[] = [
  {
    // Quien escribe se presenta por su nombre: al cliente le habla una persona
    // del taller, no un sistema. Dos parámetros —cliente y quien escribe—
    // porque así está aprobada y así la manda `contactAndAgent`; el negocio va
    // en el texto, no como parámetro.
    name: "seguimiento_servicio_bicicleta",
    language: "es_CL",
    category: "UTILITY",
    body: "Hola {{1}}, hablas con {{2}} de Viñabike. Te escribo por el servicio de tu bicicleta.",
    examples: ["Claudio", "Claudio Catalán"],
  },
  {
    name: "actualizacion_servicio_bicicleta",
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, tenemos una actualización sobre tu bicicleta en {{2}}. Responde este mensaje para continuar la conversación.",
    examples: ["Claudio", "Vinabike"],
  },
  {
    name: "bicicleta_lista_retiro",
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, tu bicicleta está lista para retiro en {{2}}. Responde este mensaje si necesitas coordinar algo.",
    examples: ["Claudio", "Vinabike"],
  },
  {
    name: "seguimiento_presupuesto_bicicleta",
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, necesitamos tu respuesta sobre un presupuesto o aprobación pendiente en {{2}}. Responde este mensaje para continuar.",
    examples: ["Claudio", "Vinabike"],
  },
  {
    name: "proveedor_presentacion_nuevo_numero_v1",
    language: "es_CL",
    category: "MARKETING",
    body:
      "Hola {{1}}, buen día. Soy {{2}}, del equipo de Viñabike en Viña del Mar, razón social NEWEN SpA. Con nuestro equipo estamos usando este nuevo número para comunicarnos con nuestros proveedores, así que quería presentarme y confirmar que podemos coordinarnos por aquí para compras, cotizaciones, documentos y despachos.\n\nQuedo atento. Saludos.",
    examples: ["Felipe", "Claudio"],
  },
  {
    name: "proveedor_saludo_v1",
    language: "es_CL",
    category: "MARKETING",
    body: "Hola {{1}}, buen día.",
    examples: ["Felipe"],
  },
  {
    name: "proveedor_retomar_contacto_v1",
    language: "es_CL",
    category: "MARKETING",
    body: "Hola {{1}}, buen día. Cuando puedas me hablas, porfa. Quedo atento. Saludos.",
    examples: ["Felipe"],
  },
  {
    name: "proveedor_consulta_novedades_v1",
    language: "es_CL",
    category: "MARKETING",
    body:
      "Hola {{1}}, buen día. Cuando puedas me cuentas si hay alguna novedad, porfa. Quedo atento. Saludos.",
    examples: ["Felipe"],
  },
  {
    name: "proveedor_pedido_pendiente_v3",
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, buen día. Te escribo para seguir con el pedido que tenemos pendiente. Cuando puedas me hablas, porfa. Quedo atento, saludos.",
    examples: ["Felipe"],
    allowCategoryChange: false,
  },
  {
    // Pedido de reseña de Google después de entregar la bici (2026-10-08).
    // Nombra la atención concreta y no ofrece nada, como pide Meta para un
    // mensaje de servicio; Meta decide la categoría al aprobarla. `{{2}}` es
    // el enlace de reseña del lugar de Google del sitio. Lo manda la base
    // (`process_whatsapp_review_requests_v1`) con este mismo texto: cambiarlo
    // aquí es cambiarlo allá y volver a revisión en Meta.
    name: reviewRequestTemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, ya entregamos tu bicicleta en Viñabike. ¿Cómo te fue con el servicio? Puedes contarnos con una reseña en Google: {{2}} Gracias por preferirnos.",
    examples: [
      "Claudio",
      "https://search.google.com/local/writereview?placeid=ChIJY-oKKDDdiZYRhWzM_W5dB-A",
    ],
  },
  {
    // Sirve igual para un cliente y para un proveedor: el texto no promete
    // nada ni vende, sólo acompaña el archivo que el taller manda. `{{1}}` es
    // el nombre de pila, como en todas las demás (`template_purpose`
    // `document_attached` en whatsapp_template_greeting.ts).
    name: documentAttachedTemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, te enviamos el documento adjunto desde Viñabike. Si tienes dudas, responde este mensaje.",
    examples: ["Claudio"],
    allowCategoryChange: false,
    header: {
      format: "DOCUMENT",
      acceptedContentTypes: ["application/pdf"],
      sampleFilename: "presupuesto_vinabike.pdf",
      sampleLines: [
        "Vinabike - Taller de bicicletas",
        "Presupuesto de ejemplo",
        "Cambio de cassette 11-46 y cadena: $59.990",
      ],
    },
  },
  {
    // La bici recibida (20261105130000). `{{2}}` es lo que dejó: «Trek Marlin
    // 7», «bicicleta» o el elemento de un trabajo de componente; `{{4}}`, la
    // ficha del cliente en la tienda o el enlace para crear su cuenta ligada.
    name: workshopReceivedTemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, recibimos tu {{2}} en Viñabike. Tu número de trabajo es {{3}} y aquí puedes seguir su estado: {{4}} Te avisaremos por este medio cuando esté listo.",
    examples: [
      "Claudio",
      "Trek Marlin 7",
      "PG-00333",
      "https://vinabike.cl/cuenta/vincular#c=Qx7mP2kR9vT4wL8nB3cF6hJ1sD5gY0aZ",
    ],
    allowCategoryChange: false,
  },
  {
    name: workshopQuoteReadyTemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, el presupuesto de tu trabajo {{2}} está listo. Puedes verlo aquí: {{3}} Para aprobarlo o hacer una consulta, responde este mensaje.",
    examples: ["Claudio", "PG-00333", "https://vinabike.cl/cuenta/servicios"],
    allowCategoryChange: false,
  },
  {
    // «tu trabajo… está listo»: sirve igual para una bici y para un componente.
    name: workshopReadyTemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, tu trabajo {{2}} está listo para retirar en Viñabike. El detalle está aquí: {{3}} Si necesitas coordinar el retiro, responde este mensaje.",
    examples: ["Claudio", "PG-00333", "https://vinabike.cl/cuenta/servicios"],
    allowCategoryChange: false,
  },
  {
    // `{{3}}` es la fecha en que vence la garantía del servicio («19 de
    // noviembre»), la del comprobante.
    name: workshopDeliveredTemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, gracias por retirar tu trabajo {{2}}. La garantía del servicio vale hasta el {{3}} y tu comprobante está aquí: {{4}} Gracias por confiar en Viñabike.",
    examples: [
      "Claudio",
      "PG-00333",
      "19 de noviembre",
      "https://vinabike.cl/cuenta/vincular#c=Qx7mP2kR9vT4wL8nB3cF6hJ1sD5gY0aZ",
    ],
    allowCategoryChange: false,
  },
  {
    // La bici recibida, con botón (20261107120000). `{{2}}` es lo mismo que
    // en la v1: «Trek Marlin 7», «bicicleta» o el elemento de un componente.
    name: workshopReceivedV2TemplateName,
    language: "es_CL",
    category: "UTILITY",
    headerText: "Trabajo recibido",
    body:
      "Hola {{1}}, recibimos tu {{2}}. Tu número de trabajo es {{3}} y te avisaremos por aquí cuando esté listo.",
    examples: ["Camila", "Trek Marlin 7", "PG-00671"],
    footer: workshopNoticeFooter,
    buttons: [{
      type: "URL",
      text: "Seguir mi trabajo",
      url: workshopNoticeClaimUrl,
      example: workshopNoticeClaimExample,
    }],
    allowCategoryChange: false,
  },
  {
    name: workshopQuoteReadyV2TemplateName,
    language: "es_CL",
    category: "UTILITY",
    headerText: "Presupuesto listo",
    body:
      "Hola {{1}}, el presupuesto de tu trabajo {{2}} está listo. Revísalo y respóndenos por aquí para aprobarlo o hacer una consulta.",
    examples: ["Camila", "PG-00671"],
    footer: workshopNoticeFooter,
    buttons: [{
      type: "URL",
      text: "Ver presupuesto",
      url: workshopNoticeClaimUrl,
      example: workshopNoticeClaimExample,
    }],
    allowCategoryChange: false,
  },
  {
    // El mapa del taller arriba del mensaje: al tocarlo se abre la
    // navegación (el punto, el nombre y la dirección van al enviar, desde la
    // ficha de Google del sitio). `{{3}}` es el horario de atención como se
    // dice: «de lunes a viernes de 10:30 a 19:00 y los sábados de 10:30 a
    // 15:30».
    name: workshopReadyV2TemplateName,
    language: "es_CL",
    category: "UTILITY",
    headerLocation: true,
    body:
      "Hola {{1}}, tu trabajo {{2}} está listo para retirar. Te esperamos {{3}}. Si necesitas coordinar el retiro, respóndenos por aquí.",
    examples: [
      "Camila",
      "PG-00671",
      "de lunes a viernes de 10:30 a 19:00 y los sábados de 10:30 a 15:30",
    ],
    footer: workshopNoticeFooter,
    buttons: [{
      type: "URL",
      text: "Ver mi trabajo",
      url: workshopNoticeClaimUrl,
      example: workshopNoticeClaimExample,
    }],
    allowCategoryChange: false,
  },
  {
    // La misma `_v2` con palabras de retiro (20261107140000): Meta dejó la
    // `_v2` como MARKETING al crearla, y «Te esperamos …» es la frase que más
    // se parece a una invitación. Un aviso del taller sale sólo con una
    // plantilla que Meta deja como UTILITY.
    name: workshopReadyV3TemplateName,
    language: "es_CL",
    category: "UTILITY",
    headerLocation: true,
    body:
      "Hola {{1}}, tu trabajo {{2}} está listo. Puedes retirarlo {{3}}. Si necesitas coordinar el retiro, respóndenos por aquí.",
    examples: [
      "Camila",
      "PG-00671",
      "de lunes a viernes de 10:30 a 19:00 y los sábados de 10:30 a 15:30",
    ],
    footer: workshopNoticeFooter,
    buttons: [{
      type: "URL",
      text: "Ver mi trabajo",
      url: workshopNoticeClaimUrl,
      example: workshopNoticeClaimExample,
    }],
    allowCategoryChange: false,
  },
  {
    // `{{3}}` es la fecha en que vence la garantía del servicio, la del
    // comprobante («21 de noviembre»).
    name: workshopDeliveredV2TemplateName,
    language: "es_CL",
    category: "UTILITY",
    headerText: "Trabajo entregado",
    body:
      "Hola {{1}}, tu trabajo {{2}} quedó entregado. La garantía del servicio vale hasta el {{3}}. Gracias por confiar en Viñabike.",
    examples: ["Camila", "PG-00671", "21 de noviembre"],
    footer: workshopNoticeFooter,
    buttons: [{
      type: "URL",
      text: "Ver comprobante",
      url: workshopNoticeClaimUrl,
      example: workshopNoticeClaimExample,
    }],
    allowCategoryChange: false,
  },
  {
    // El presupuesto en PDF arriba del mensaje, con el monto en el texto y dos
    // respuestas rápidas. «Aprobar presupuesto» lleva la clave de un solo uso
    // del trabajo (`job:<id>:approve_quote:<revisión>`, la pone whatsapp-send
    // al enviar) y aprueba con `apply_whatsapp_job_action`; «Tengo una
    // consulta» sólo abre la conversación. Meta no muestra las respuestas
    // rápidas en WhatsApp de escritorio: el texto dice igual qué hacer.
    name: workshopQuotePdfTemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, te enviamos el presupuesto de tu trabajo {{2}} por {{3}}. ¿Lo apruebas?",
    examples: ["Camila", "PG-00671", "$59.990"],
    footer: workshopNoticeFooter,
    buttons: [
      { type: "QUICK_REPLY", text: "Aprobar presupuesto", action: "approve_quote" },
      { type: "QUICK_REPLY", text: "Tengo una consulta" },
    ],
    allowCategoryChange: false,
    header: {
      format: "DOCUMENT",
      acceptedContentTypes: ["application/pdf"],
      sampleFilename: "presupuesto_PG-00671.pdf",
      sampleLines: [
        "Vinabike - Taller de bicicletas",
        "Presupuesto PG-00671",
        "Cambio de cassette 11-46: $39.990",
        "Cadena 10 velocidades: $20.000",
        "Total: $59.990",
      ],
      serverDocument: "workshop_notice",
    },
  },
  {
    // El comprobante de entrega y garantía en PDF, el mismo que el cliente ve
    // en su cuenta (`buildDeliveryWarrantyPdf`); el botón abre la ficha con un
    // código para crear la cuenta o entrar.
    name: workshopDeliveredPdfTemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, tu trabajo {{2}} quedó entregado. Te dejamos tu comprobante; la garantía del servicio vale hasta el {{3}}. Gracias por confiar en Viñabike.",
    examples: ["Camila", "PG-00671", "21 de noviembre"],
    footer: workshopNoticeFooter,
    buttons: [{
      type: "URL",
      text: "Guardar en mi cuenta",
      url: workshopNoticeClaimUrl,
      example: workshopNoticeClaimExample,
    }],
    allowCategoryChange: false,
    header: {
      format: "DOCUMENT",
      acceptedContentTypes: ["application/pdf"],
      sampleFilename: "comprobante_PG-00671.pdf",
      sampleLines: [
        "Vinabike - Taller de bicicletas",
        "Comprobante de entrega PG-00671",
        "Garantia del servicio hasta el 21 de noviembre",
      ],
      serverDocument: "workshop_notice",
    },
  },
  {
    // La reseña con botón: el lugar de Google del sitio va como sufijo
    // (`website_settings.google_maps_place_id`). Como la v1, Meta decide la
    // categoría al aprobarla.
    name: reviewRequestV2TemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, gracias por elegir Viñabike. Si te gustó el servicio, una reseña en Google nos ayuda mucho.",
    examples: ["Camila"],
    footer: workshopNoticeFooter,
    buttons: [{
      type: "URL",
      text: "Dejar una reseña",
      url: "https://search.google.com/local/writereview?placeid={{1}}",
      example: "ChIJY-oKKDDdiZYRhWzM_W5dB-A",
    }],
  },
  {
    // Trato humano (2026-11-08): la bici en vez del número de trabajo.
    name: workshopReceivedV3TemplateName,
    language: "es_CL",
    category: "UTILITY",
    headerText: "Trabajo recibido",
    body:
      "Hola {{1}}, ya tenemos tu {{2}} en el taller. Te iremos contando por aquí cómo va el trabajo, y si te surge cualquier duda, respóndenos en este mismo chat.",
    examples: ["Camila", "Trek Marlin 7"],
    footer: workshopNoticeFooter,
    buttons: [{
      type: "URL",
      text: "Seguir mi trabajo",
      url: workshopNoticeClaimUrl,
      example: workshopNoticeClaimExample,
    }],
    allowCategoryChange: false,
  },
  {
    // El presupuesto en PDF sin el monto en el texto: el cliente lo revisa
    // en el PDF y aprueba con el mismo botón que la v1.
    name: workshopQuotePdfV2TemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, te dejamos el presupuesto para tu {{2}} en el PDF adjunto. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos. Si está todo en orden, puedes aprobarlo directamente desde este mensaje.",
    examples: ["Camila", "Trek Marlin 7"],
    footer: workshopNoticeFooter,
    buttons: [
      { type: "QUICK_REPLY", text: "Aprobar presupuesto", action: "approve_quote" },
      { type: "QUICK_REPLY", text: "Tengo una consulta" },
    ],
    allowCategoryChange: false,
    header: {
      format: "DOCUMENT",
      acceptedContentTypes: ["application/pdf"],
      sampleFilename: "presupuesto_PG-00671.pdf",
      sampleLines: [
        "Vinabike - Taller de bicicletas",
        "Presupuesto PG-00671",
        "Cambio de cassette 11-46: $39.990",
        "Cadena 10 velocidades: $20.000",
        "Total: $59.990",
      ],
      serverDocument: "workshop_notice",
    },
  },
  {
    // El texto del lienzo aprobado (2026-12-02): la bici, el total y el PDF
    // con el detalle. «Revisar y aprobar» lleva la clave `review_quote`, que
    // manda el resumen para confirmar; «Tengo una consulta», como en la v2.
    name: workshopQuotePdfV3TemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, te dejamos el presupuesto para tu {{2}}: {{3}}, con el detalle de cada trabajo en el PDF. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos.",
    examples: ["Camila", "Trek Marlin 7", "$59.990"],
    footer: workshopNoticeFooter,
    buttons: [
      { type: "QUICK_REPLY", text: "Revisar y aprobar", action: "review_quote" },
      { type: "QUICK_REPLY", text: "Tengo una consulta" },
    ],
    allowCategoryChange: false,
    header: {
      format: "DOCUMENT",
      acceptedContentTypes: ["application/pdf"],
      sampleFilename: "presupuesto_PG-00671.pdf",
      sampleLines: [
        "Vinabike - Taller de bicicletas",
        "Presupuesto PG-00671",
        "Cambio de cassette 11-46: $39.990",
        "Cadena 10 velocidades: $20.000",
        "Total: $59.990",
      ],
      serverDocument: "workshop_notice",
    },
  },
  {
    // La v3 con el texto que dice dónde está el PDF (dueño, 2026-12-02).
    name: workshopQuotePdfV4TemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, en la parte de arriba de este mensaje te dejamos el presupuesto para tu {{2}}: {{3}}. Al tocar el PDF verás el detalle de cada trabajo. Revísalo con calma: si quieres cambiar algo o tienes alguna duda, cuéntanos por aquí y lo conversamos.",
    examples: ["Camila", "Trek Marlin 7", "$59.990"],
    footer: workshopNoticeFooter,
    buttons: [
      { type: "QUICK_REPLY", text: "Revisar y aprobar", action: "review_quote" },
      { type: "QUICK_REPLY", text: "Tengo una consulta" },
    ],
    allowCategoryChange: false,
    header: {
      format: "DOCUMENT",
      acceptedContentTypes: ["application/pdf"],
      sampleFilename: "presupuesto_PG-00671.pdf",
      sampleLines: [
        "Vinabike - Taller de bicicletas",
        "Presupuesto PG-00671",
        "Cambio de cassette 11-46: $39.990",
        "Cadena 10 velocidades: $20.000",
        "Total: $59.990",
      ],
      serverDocument: "workshop_notice",
    },
  },
  {
    // Con el mapa, como la v3; `{{3}}` es el horario de atención.
    name: workshopReadyV4TemplateName,
    language: "es_CL",
    category: "UTILITY",
    headerLocation: true,
    body:
      "Hola {{1}}, terminamos el trabajo en tu {{2}} y ya está todo listo para el retiro. Puedes pasar {{3}}. Si necesitas coordinar el retiro, avísanos por aquí.",
    examples: [
      "Camila",
      "Trek Marlin 7",
      "de lunes a viernes de 10:30 a 19:00 y los sábados de 10:30 a 15:30",
    ],
    footer: workshopNoticeFooter,
    buttons: [{
      type: "URL",
      text: "Ver mi trabajo",
      url: workshopNoticeClaimUrl,
      example: workshopNoticeClaimExample,
    }],
    allowCategoryChange: false,
  },
  {
    // El comprobante en PDF; `{{3}}` es la fecha en que vence la garantía.
    name: workshopDeliveredPdfV2TemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, gracias por dejar tu {{2}} en nuestras manos. Te dejamos el comprobante del trabajo: el servicio tiene garantía hasta el {{3}}, así que si antes de esa fecha algo no funciona como debería, escríbenos por aquí y lo revisamos.",
    examples: ["Camila", "Trek Marlin 7", "21 de noviembre"],
    footer: workshopNoticeFooter,
    buttons: [{
      type: "URL",
      text: "Guardar en mi cuenta",
      url: workshopNoticeClaimUrl,
      example: workshopNoticeClaimExample,
    }],
    allowCategoryChange: false,
    header: {
      format: "DOCUMENT",
      acceptedContentTypes: ["application/pdf"],
      sampleFilename: "comprobante_PG-00671.pdf",
      sampleLines: [
        "Vinabike - Taller de bicicletas",
        "Comprobante de entrega PG-00671",
        "Garantia del servicio hasta el 21 de noviembre",
      ],
      serverDocument: "workshop_notice",
    },
  },
  {
    // El mismo comprobante, con la pregunta al final. `{{4}}` es el mes.
    name: workshopDeliveredPdfV3TemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, gracias por dejar tu {{2}} en nuestras manos. Te dejamos el comprobante del trabajo: el servicio tiene garantía hasta el {{3}}, así que si antes de esa fecha algo no funciona como debería, escríbenos por aquí y lo revisamos.\n\n¿Quieres que te avisemos en {{4}}, cuando le toque la próxima mantención?",
    examples: ["Camila", "Trek Marlin 7", "21 de noviembre", "mayo"],
    footer: workshopNoticeFooter,
    buttons: [
      { type: "QUICK_REPLY", text: "Sí, avísame" },
      {
        type: "URL",
        text: "Guardar en mi cuenta",
        url: workshopNoticeClaimUrl,
        example: workshopNoticeClaimExample,
      },
    ],
    allowCategoryChange: false,
    header: {
      format: "DOCUMENT",
      acceptedContentTypes: ["application/pdf"],
      sampleFilename: "comprobante_PG-00671.pdf",
      sampleLines: [
        "Vinabike - Taller de bicicletas",
        "Comprobante de entrega PG-00671",
        "Garantia del servicio hasta el 21 de noviembre",
      ],
      serverDocument: "workshop_notice",
    },
  },
  {
    // El aviso que el cliente pidió. `{{3}}` es lo que se sabe de esa
    // bicicleta («La última fue en diciembre», y qué quedó pendiente);
    // `{{4}}`, el horario de atención.
    name: workshopMaintenanceTemplateName,
    language: "es_CL",
    category: "UTILITY",
    headerText: "El aviso que nos pediste",
    body:
      "Hola {{1}}, nos pediste que te avisáramos cuando a tu {{2}} le tocara mantención, y ya llegó la fecha. {{3}}. Puedes traerla {{4}}. Si prefieres otro momento, respóndenos por aquí.",
    examples: [
      "Camila",
      "Trek Marlin 7",
      "La última fue en diciembre y quedó pendiente: cadena",
      "de lunes a viernes de 10:30 a 19:00 y los sábados de 10:30 a 15:30",
    ],
    footer: workshopNoticeFooter,
    buttons: [
      { type: "QUICK_REPLY", text: "La llevo esta semana" },
      { type: "QUICK_REPLY", text: "Más adelante" },
      { type: "QUICK_REPLY", text: "No avisarme más" },
    ],
    allowCategoryChange: false,
  },
  {
    // Todo lo que falta ya está pedido. `{{3}}` es la pieza con su artículo, como
    // la nombra el presupuesto; `{{4}}`, el día más tarde en que puede llegar.
    name: workshopPartOrderedTemplateName,
    language: "es_CL",
    category: "UTILITY",
    headerText: "Actualización de tu servicio",
    body:
      "Hola {{1}}, para seguir con tu {{2}} estamos esperando {{3}}. Ya hicimos el pedido y llega a más tardar el {{4}}. Apenas terminemos te avisamos por aquí.",
    examples: ["Camila", "Trek Marlin 7", "el volante", "viernes 20"],
    footer: workshopNoticeFooter,
    allowCategoryChange: false,
  },
  {
    // La fecha que se le dijo ya no se cumple: ésta es la nueva.
    name: workshopPartLateTemplateName,
    language: "es_CL",
    category: "UTILITY",
    headerText: "Actualización de tu servicio",
    body:
      "Hola {{1}}, tenemos un atraso con tu {{2}}: seguimos esperando {{3}}. La nueva fecha es a más tardar el {{4}}. Disculpa la espera; apenas terminemos te avisamos por aquí.",
    examples: ["Camila", "Trek Marlin 7", "el volante", "miércoles 25"],
    footer: workshopNoticeFooter,
    allowCategoryChange: false,
  },
  {
    // B3.3: un cambio que necesita el sí antes de hacerse. `{{3}}` es lo que
    // se encontró, como lo escribe el taller («la cadena gastada»); `{{4}}`,
    // lo que cuesta el cambio. «Sí, háganlo» lo aprueba y «No, gracias» deja
    // sus líneas como no aceptadas (`apply_whatsapp_job_action`).
    name: workshopChangeApprovalTemplateName,
    language: "es_CL",
    category: "UTILITY",
    headerText: "Actualización de tu servicio",
    body:
      "Hola {{1}}, durante el servicio de tu {{2}} encontramos {{3}}. Este cambio tiene un valor de {{4}} y necesitamos tu confirmación antes de hacerlo.",
    examples: ["Camila", "Trek Marlin 7", "la cadena gastada", "$12.000"],
    footer: workshopNoticeFooter,
    buttons: [
      { type: "QUICK_REPLY", text: "Sí, háganlo", action: "approve_change" },
      { type: "QUICK_REPLY", text: "No, gracias", action: "decline_change" },
      { type: "QUICK_REPLY", text: "Tengo una consulta" },
    ],
    allowCategoryChange: false,
  },
  {
    // B3.3: un cambio que el cliente no tiene que aprobar, contado. `{{3}}` es
    // lo que se hizo; `{{4}}`, el total del trabajo con el cambio.
    name: workshopChangeNoticeTemplateName,
    language: "es_CL",
    category: "UTILITY",
    headerText: "Actualización de tu servicio",
    body:
      "Hola {{1}}, hicimos un cambio en el servicio de tu {{2}} y te lo contamos: {{3}}. Con esto, el total queda en {{4}}. Si tienes alguna duda, lo conversamos por aquí.",
    examples: ["Camila", "Trek Marlin 7", "cambiamos la cadena por una KMC de 8 velocidades", "$40.000"],
    footer: workshopNoticeFooter,
    buttons: [{ type: "QUICK_REPLY", text: "Tengo una consulta" }],
    allowCategoryChange: false,
  },
  {
    // B6.1: «Puede retirarla», con el mapa del taller; `{{3}}` es el horario.
    name: workshopReleasedTemplateName,
    language: "es_CL",
    category: "UTILITY",
    headerLocation: true,
    body:
      "Hola {{1}}, tu {{2}} ya está disponible para el retiro en el taller. Puedes pasar {{3}}. Si necesitas coordinar el retiro, avísanos por aquí.",
    examples: [
      "Camila",
      "Trek Marlin 7",
      "de lunes a viernes de 10:30 a 19:00 y los sábados de 10:30 a 15:30",
    ],
    footer: workshopNoticeFooter,
    buttons: [{
      type: "URL",
      text: "Ver mi trabajo",
      url: workshopNoticeClaimUrl,
      example: workshopNoticeClaimExample,
    }],
    allowCategoryChange: false,
  },
  {
    // B6.2: a los 2 días del presupuesto, si el cliente no respondió. Los
    // mismos botones del presupuesto: «Revisar y aprobar» pide el resumen.
    name: workshopQuoteReminderTemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, te escribimos por el presupuesto de tu {{2}} que te enviamos hace unos días y que todavía está pendiente. Si tienes dudas o quieres ajustar algo, lo conversamos por aquí.",
    examples: ["Camila", "Trek Marlin 7"],
    footer: workshopNoticeFooter,
    buttons: [
      { type: "QUICK_REPLY", text: "Revisar y aprobar", action: "review_quote" },
      { type: "QUICK_REPLY", text: "Tengo una consulta" },
    ],
    allowCategoryChange: false,
  },
  {
    // B6.2: la bici lista sin retirar a los 3, 10 y 30 días, con el mapa;
    // `{{3}}` es el horario.
    name: workshopPickupReminderTemplateName,
    language: "es_CL",
    category: "UTILITY",
    headerLocation: true,
    body:
      "Hola {{1}}, te recordamos que el trabajo de tu {{2}} está terminado y listo para el retiro. Puedes pasar {{3}}. Si necesitas coordinar el retiro, avísanos por aquí.",
    examples: [
      "Camila",
      "Trek Marlin 7",
      "de lunes a viernes de 10:30 a 19:00 y los sábados de 10:30 a 15:30",
    ],
    footer: workshopNoticeFooter,
    buttons: [{
      type: "URL",
      text: "Ver mi trabajo",
      url: workshopNoticeClaimUrl,
      example: workshopNoticeClaimExample,
    }],
    allowCategoryChange: false,
  },
  {
    // Contrato: docs/architecture/documentos-para-el-cliente.md. El botón lleva
    // la clave `accept_reception` y acepta la versión de este mismo mensaje.
    name: workshopReceptionPdfTemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, ya tenemos tu {{2}} en el taller. Arriba va el comprobante, con el estado en que llegó y las condiciones del servicio: plazo de retiro, bodegaje y garantía. Revísalo con calma y, si tienes alguna duda, la vemos por aquí.",
    examples: ["Camila", "Trek 3700"],
    footer: "Viñabike · Viña del Mar",
    buttons: [
      { type: "QUICK_REPLY", text: "Acepto las condiciones", action: "accept_reception" },
      { type: "QUICK_REPLY", text: "Tengo una consulta" },
    ],
    allowCategoryChange: false,
    header: {
      format: "DOCUMENT",
      acceptedContentTypes: ["application/pdf"],
      sampleFilename: "recepcion_PG-00671.pdf",
      sampleLines: [
        "Vinabike - Taller de bicicletas",
        "Recepcion PG-00671: Trek 3700 azul, talla M",
        "Retiro sin costo: 15 dias desde el aviso de que esta lista",
        "Bodegaje: $1.000 por dia desde el dia 16, tope $30.000",
        "Garantia: trabajo 45 dias, repuestos nuevos 6 meses",
      ],
      serverDocument: "workshop_notice",
    },
  },
  {
    // Un toque o el dedo. «Tengo una consulta» no va: se escribe en el mismo chat.
    name: workshopReceptionPdfV2TemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, ya tenemos tu {{2}} en el taller. Arriba va el comprobante, con el estado en que llegó y las condiciones del servicio: plazo de retiro, bodegaje y garantía. Puedes aceptarlas con un toque o firmar con el dedo. Si tienes alguna duda, la vemos por aquí.",
    examples: ["Camila", "Trek 3700"],
    footer: "Viñabike · Viña del Mar",
    buttons: [
      { type: "QUICK_REPLY", text: "Acepto las condiciones", action: "accept_reception" },
      {
        type: "URL",
        text: "Firmar con el dedo",
        url: workshopReceptionSignUrl,
        example: workshopNoticeClaimExample,
      },
    ],
    allowCategoryChange: false,
    header: {
      format: "DOCUMENT",
      acceptedContentTypes: ["application/pdf"],
      sampleFilename: "recepcion_PG-00671.pdf",
      sampleLines: [
        "Vinabike - Taller de bicicletas",
        "Recepcion PG-00671: Trek 3700 azul, talla M",
        "Retiro sin costo: 15 dias desde el aviso de que esta lista",
        "Bodegaje: $1.000 por dia desde el dia 16, tope $30.000",
        "Garantia: trabajo 45 dias, repuestos nuevos 6 meses",
      ],
      serverDocument: "workshop_notice",
    },
  },
  {
    // Firmó en el taller: es su copia.
    name: workshopReceptionSignedTemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, ya tenemos tu {{2}} en el taller. Arriba va tu copia del comprobante que firmaste, con el estado en que llegó y las condiciones del servicio. Te iremos contando por aquí cómo va el trabajo y, si tienes alguna duda, la vemos en este mismo chat.",
    examples: ["Camila", "Trek 3700"],
    footer: "Viñabike · Viña del Mar",
    buttons: [{
      type: "URL",
      text: "Seguir mi trabajo",
      url: workshopNoticeClaimUrl,
      example: workshopNoticeClaimExample,
    }],
    allowCategoryChange: false,
    header: {
      format: "DOCUMENT",
      acceptedContentTypes: ["application/pdf"],
      sampleFilename: "recepcion_PG-00671.pdf",
      sampleLines: [
        "Vinabike - Taller de bicicletas",
        "Recepcion PG-00671: Trek 3700 azul, talla M",
        "Retiro sin costo: 15 dias desde el aviso de que esta lista",
        "Garantia: trabajo 45 dias, repuestos nuevos 6 meses",
        "Firmado en el taller",
      ],
      serverDocument: "workshop_notice",
    },
  },
  {
    // La v4 con el último día sin costo (`{{4}}`), para quien aceptó sus
    // condiciones.
    name: workshopReadyV5TemplateName,
    language: "es_CL",
    category: "UTILITY",
    headerLocation: true,
    body:
      "Hola {{1}}, terminamos el trabajo en tu {{2}} y ya está todo listo para el retiro. Puedes pasar {{3}}. El retiro es sin costo hasta el {{4}}. Si necesitas coordinarlo, avísanos por aquí.",
    examples: [
      "Camila",
      "Trek 3700",
      "de lunes a viernes de 10:30 a 19:00 y los sábados de 10:30 a 15:30",
      "12 de enero",
    ],
    footer: workshopNoticeFooter,
    buttons: [{
      type: "URL",
      text: "Ver mi trabajo",
      url: workshopNoticeClaimUrl,
      example: workshopNoticeClaimExample,
    }],
    allowCategoryChange: false,
  },
  {
    // Tres días antes del bodegaje. `{{4}}` concuerda con lo que se dejó
    // («lista», «listo»); `{{6}}` es el día siguiente al último sin costo.
    // Nombra el trabajo y lo que el cliente aceptó: la v1 no, y Meta la dejó
    // como publicidad.
    name: workshopStorageNoticeTemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, tu {{2}} (trabajo {{3}}) sigue {{4}} para el retiro. Según las condiciones que aceptaste, el retiro es sin costo hasta el {{5}} y desde el {{6}} se aplica el bodegaje, {{7}} por día. Si necesitas más tiempo, cuéntanos y lo conversamos.",
    examples: ["Camila", "Trek 3700", "PG-00671", "lista", "12 de enero", "13", "$1.000"],
    footer: "Viñabike · Viña del Mar",
    buttons: [
      { type: "QUICK_REPLY", text: "Voy a retirarla" },
      { type: "QUICK_REPLY", text: "Necesito más tiempo" },
    ],
    allowCategoryChange: false,
  },
  {
    // La reseña nombrando la bici. Como las anteriores, Meta decide la
    // categoría al aprobarla.
    name: reviewRequestV3TemplateName,
    language: "es_CL",
    category: "UTILITY",
    body:
      "Hola {{1}}, ojalá estés disfrutando tu {{2}}. Si quedaste conforme con el servicio, una reseña en Google nos ayuda mucho.",
    examples: ["Camila", "Trek Marlin 7"],
    footer: workshopNoticeFooter,
    buttons: [{
      type: "URL",
      text: "Dejar una reseña",
      url: "https://search.google.com/local/writereview?placeid={{1}}",
      example: "ChIJY-oKKDDdiZYRhWzM_W5dB-A",
    }],
  },
  {
    // El código con que una cuenta del portal confirma su teléfono para
    // quedar con su ficha del taller (`customer-phone-verification`,
    // 20261105010000). Meta fija el texto de una plantilla de autenticación:
    // `body` sólo muestra en el ERP lo que llega, con el código como `{{1}}`.
    name: phoneVerificationTemplateName,
    language: "es_CL",
    category: "AUTHENTICATION",
    body: "{{1}} es tu código de verificación. Por tu seguridad, no lo compartas.",
    examples: ["482913"],
    authentication: {
      codeExpirationMinutes: 10,
      addSecurityRecommendation: true,
      copyCodeButtonText: "Copiar código",
    },
  },
];

/// Lo que Meta pide para crear una plantilla de autenticación: su texto lo
/// pone Meta; aquí van la recomendación, el vencimiento y el botón.
export function buildAuthenticationTemplateComponents(
  authentication: TemplateAuthenticationDefinition,
): Record<string, unknown>[] {
  return [
    {
      type: "BODY",
      add_security_recommendation: authentication.addSecurityRecommendation,
    },
    {
      type: "FOOTER",
      code_expiration_minutes: authentication.codeExpirationMinutes,
    },
    {
      type: "BUTTONS",
      buttons: [{
        type: "OTP",
        otp_type: "COPY_CODE",
        text: authentication.copyCodeButtonText,
      }],
    },
  ];
}

/// El mensaje que manda [code] con una plantilla de autenticación: el código
/// va en el texto y en el botón que lo copia.
export function buildAuthenticationTemplateMessage(params: {
  to: string;
  template: TemplateDefinition;
  code: string;
}): Record<string, unknown> {
  return {
    messaging_product: "whatsapp",
    recipient_type: "individual",
    to: params.to,
    type: "template",
    template: {
      name: params.template.name,
      language: { code: params.template.language },
      components: [
        { type: "body", parameters: [{ type: "text", text: params.code }] },
        {
          type: "button",
          sub_type: "url",
          index: "0",
          parameters: [{ type: "text", text: params.code }],
        },
      ],
    },
  };
}

/// La definición de una plantilla por nombre e idioma (sin idioma, la primera
/// con ese nombre).
export function findWhatsAppTemplate(
  name: string | undefined | null,
  language?: string | null,
): TemplateDefinition | undefined {
  if (!name) return undefined;
  return defaultWhatsAppTemplates.find((template) =>
    template.name === name && (!language || template.language === language)
  ) ?? defaultWhatsAppTemplates.find((template) => template.name === name);
}

/// Un PDF de una página con [lines], para el ejemplo que Meta revisa junto a
/// una plantilla con encabezado de documento. Texto ASCII: Helvetica estándar
/// sin incrustar fuentes.
export function buildSamplePdf(lines: readonly string[]): Uint8Array {
  const escape = (value: string) =>
    value.replace(/[^\x20-\x7e]/g, "?").replace(/([\\()])/g, "\\$1");
  const text = lines
    .map((line, index) =>
      `BT /F1 ${index === 0 ? 20 : 14} Tf 72 ${760 - index * 32} Td (${escape(line)}) Tj ET`
    )
    .join("\n");
  const objects = [
    "<< /Type /Catalog /Pages 2 0 R >>",
    "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
    "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R " +
    "/Resources << /Font << /F1 5 0 R >> >> >>",
    `<< /Length ${text.length} >>\nstream\n${text}\nendstream`,
    "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
  ];
  let pdf = "%PDF-1.4\n";
  const offsets: number[] = [];
  objects.forEach((body, index) => {
    offsets.push(pdf.length);
    pdf += `${index + 1} 0 obj\n${body}\nendobj\n`;
  });
  const xref = pdf.length;
  pdf += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n`;
  for (const offset of offsets) {
    pdf += `${String(offset).padStart(10, "0")} 00000 n \n`;
  }
  pdf += `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n` +
    `startxref\n${xref}\n%%EOF\n`;
  return new TextEncoder().encode(pdf);
}

/// Reemplaza los parámetros posicionales `{{1}}`, `{{2}}`… por valores reales.
/// Lo que queda sin valor se deja visible como marcador, nunca en blanco: el
/// operador tiene que ver que ahí falta algo antes de confirmar.
export function renderWhatsAppTemplateBody(
  body: string,
  parameters: readonly string[],
): string {
  return body.replace(/\{\{(\d+)\}\}/g, (match, index) => {
    const value = parameters[Number(index) - 1];
    return value && value.trim() ? value.trim() : match;
  });
}
