/// Las herramientas que corren en la app y no en el servidor (2026-12-13).
///
/// Hay cosas que sólo la app puede hacer: leer el portal de un proveedor en el
/// navegador del ERP, que tiene la sesión del taller, es un navegador de
/// verdad y sale por la red del taller. El servidor no puede: no tiene la
/// sesión, Cloudflare lo frena y algunas tiendas sólo contestan desde Chile.
///
/// Cómo viaja: la app dice en un encabezado qué sabe hacer; el gateway manda
/// el pedido por la respuesta que ya está abierta (evento `client_tool`, con
/// un id) y la app deja el resultado en la base con ese id. Aquí no se espera
/// nada: quien pide sabe dónde recoger.
import type { AgentClientToolRequest, AgentRunEvents } from "./run_events.ts";

/// Leer la tienda o el portal de un proveedor en el navegador del ERP.
export const SUPPLIER_STORE_BROWSER_TOOL = "supplier_store_browser";

/// La app, además, dice con qué sesión leyó (la cuenta del taller o
/// ninguna) e inicia esa sesión con la clave guardada. Es una capacidad de
/// la herramienta de arriba, no un pedido aparte: el servidor nunca la pide
/// sola, y una app que no la declara sigue leyendo como antes.
export const SUPPLIER_ACCOUNT_SESSION_CAPABILITY = "supplier_account_session";

const knownClientTools: ReadonlySet<string> = new Set([
  SUPPLIER_STORE_BROWSER_TOOL,
  SUPPLIER_ACCOUNT_SESSION_CAPABILITY,
]);

/// Un aviso de estado cabe en una línea de la app.
const MAX_STATUS_LABEL_LENGTH = 80;

export interface AgentClientToolBridge {
  supports(tool: string): boolean;
  /// Manda el pedido y devuelve su id, o null si no hay por dónde mandarlo.
  request(tool: string, input: Record<string, unknown>): string | null;
  /// Qué se está haciendo, para la línea de estado de la app.
  status(label: string): void;
}

/// Lo que la app dijo que sabe hacer: sólo nombres que este servidor conoce.
export function parseClientToolsHeader(value: string | null): ReadonlySet<string> {
  if (!value || value.length > 400) return new Set();
  return new Set(
    value.split(",").map((name) => name.trim()).filter((name) => knownClientTools.has(name)),
  );
}

/// Sin la respuesta por partes no hay por dónde pedirle nada a la app.
export function createClientToolBridge(
  declared: ReadonlySet<string> | undefined,
  events: AgentRunEvents | undefined,
  idFactory: () => string = () => crypto.randomUUID(),
): AgentClientToolBridge | undefined {
  const send = events?.clientTool?.bind(events);
  if (!events || !send || !declared || declared.size === 0) return undefined;
  return {
    supports: (tool) => declared.has(tool),
    request(tool, input) {
      if (!declared.has(tool)) return null;
      const request: AgentClientToolRequest = { id: idFactory(), tool, input };
      send(request);
      return request.id;
    },
    status(label) {
      const text = label.trim();
      if (!text) return;
      events.status(
        text.length > MAX_STATUS_LABEL_LENGTH
          ? `${text.slice(0, MAX_STATUS_LABEL_LENGTH - 1)}…`
          : text,
      );
    },
  };
}
