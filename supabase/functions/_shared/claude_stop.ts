/// Claude deja de atender al ERP por dos razones de plata. Ninguna se arregla
/// reintentando, y las dos se le dicen a la persona con su nombre:
///
/// - `credit_exhausted`: se acabó el crédito de la organización (el del plan
///   llega una vez al mes). La API responde 400 «Your credit balance is too
///   low…»; un 402 `billing_error` es un problema de cobro de la misma clase.
///   Vuelve cuando llega el crédito nuevo o cuando alguien compra créditos.
/// - `spend_limit_reached`: el ERP llegó a un tope de gasto del mes. El que
///   fija una persona (el del espacio «ERP Viñabike» o el de la organización)
///   responde 400 «You have reached your specified (workspace) API usage
///   limits…»; el tope del nivel de uso responde 429 con
///   `error.details.error_code = "enforced_spend_limit_reached"` y sin
///   `retry-after`. Vuelve el día 1 a las 00:00 UTC o cuando alguien sube el
///   tope en la Consola.
///
/// Fuentes: platform.claude.com/docs/en/api/rate-limits («Spend limits»,
/// leída el 2026-12-05) y la página de créditos de API para suscriptores. Un
/// 429 sin ese código sigue siendo un límite por minuto, que sí se reintenta.
export type ClaudeStop = "credit_exhausted" | "spend_limit_reached";

/// Lo que se mira de un error de la API. `message` lo escribe la API, no el
/// pedido; aun así sólo se usa para reconocer estas dos frases y nunca se
/// guarda ni se reenvía.
export interface ClaudeErrorFacts {
  readonly status?: number | null;
  readonly type?: string | null;
  readonly message?: string | null;
  readonly errorCode?: string | null;
}

export function claudeStopFor(facts: ClaudeErrorFacts): ClaudeStop | null {
  const status = typeof facts.status === "number" ? facts.status : null;
  const message = typeof facts.message === "string" ? facts.message : "";
  if (status === 402 || facts.type === "billing_error") return "credit_exhausted";
  if (status === 429 && facts.errorCode === "enforced_spend_limit_reached") {
    return "spend_limit_reached";
  }
  if (status === 400) {
    if (/credit balance (?:is )?too low/i.test(message)) return "credit_exhausted";
    if (/reached your specified (?:workspace )?API usage limits?/i.test(message)) {
      return "spend_limit_reached";
    }
  }
  return null;
}

/// Los datos de un cuerpo de error de la API (`{"error":{"type","message",
/// "details":{"error_code"}}}`). Un cuerpo ilegible o enorme no dice nada.
export function claudeErrorFactsFromBody(
  status: number,
  raw: string,
): ClaudeErrorFacts {
  if (raw.length > 8192) return { status };
  try {
    const parsed = JSON.parse(raw) as {
      error?: { type?: unknown; message?: unknown; details?: { error_code?: unknown } };
    };
    const error = parsed?.error;
    return {
      status,
      type: typeof error?.type === "string" ? error.type : null,
      message: typeof error?.message === "string" ? error.message : null,
      errorCode: typeof error?.details?.error_code === "string" ? error.details.error_code : null,
    };
  } catch (_) {
    return { status };
  }
}

/// Los datos de un error del SDK oficial (`Anthropic.APIError`: `status`,
/// `type`, `apiMessage`, `errorCode`). Se lee por forma para no atar este
/// archivo a una versión del SDK; `message` cubre los SDK que no separan el
/// texto de la API.
export function claudeErrorFactsFromSdkError(error: unknown): ClaudeErrorFacts {
  if (!error || typeof error !== "object") return {};
  const record = error as Record<string, unknown>;
  const text = (value: unknown) => typeof value === "string" ? value : null;
  return {
    status: typeof record.status === "number" ? record.status : null,
    type: text(record.type),
    message: text(record.apiMessage) ?? text(record.message),
    errorCode: text(record.errorCode),
  };
}

/// Por qué no sirvió una llamada a Claude, con el código que guarda la base. Lo
/// usan las funciones que atienden los chats, el buscador y las tareas del ERP.
export type ClaudeCallError =
  | "sin_saldo"
  | "tope_mensual"
  | "clave_invalida"
  | "sin_permiso"
  | "modelo_no_disponible"
  | "peticion_invalida"
  | "limite"
  | "proveedor_caido"
  | "sin_conexion"
  | "rechazo"
  | "respuesta_cortada"
  | "respuesta_invalida";

/// El código de un error del SDK. Sólo mira el estado HTTP y el tipo de error;
/// el texto de la API sirve únicamente para reconocer que Claude se detuvo por
/// plata. Hasta el 2026-12-05 el tope caía en «peticion_invalida» o «limite»: se
/// reintentaba cada media hora y nadie se enteraba de por qué.
export function claudeCallError(error: unknown): ClaudeCallError {
  const facts = claudeErrorFactsFromSdkError(error);
  const status = facts.status ?? undefined;
  if (status === undefined) return "sin_conexion";
  const stop = claudeStopFor(facts);
  if (stop === "credit_exhausted") return "sin_saldo";
  if (stop === "spend_limit_reached") return "tope_mensual";
  if (status === 401) return "clave_invalida";
  if (status === 403) return "sin_permiso";
  if (status === 404) return "modelo_no_disponible";
  if (status === 429) return "limite";
  if (status >= 500) return "proveedor_caido";
  return "peticion_invalida";
}

/// Una respuesta con estado 200 que igual no sirve, por su `stop_reason`. Puede
/// traer una consulta a medias: no se corre. `schema_enforcement_failed` es de
/// los modelos 5.6: la salida no calzó con el esquema que se pidió.
export function claudeStopReasonError(stopReason: unknown): ClaudeCallError | null {
  switch (stopReason) {
    case "refusal":
      return "rechazo";
    case "max_tokens":
      return "respuesta_cortada";
    case "schema_enforcement_failed":
      return "respuesta_invalida";
    default:
      return null;
  }
}
