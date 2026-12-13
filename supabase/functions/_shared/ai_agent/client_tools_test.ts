import { assertEquals } from "jsr:@std/assert@1";
import {
  createClientToolBridge,
  parseClientToolsHeader,
  SUPPLIER_ACCOUNT_SESSION_CAPABILITY,
  SUPPLIER_STORE_BROWSER_TOOL,
} from "./client_tools.ts";
import { type AgentClientToolRequest, type AgentRunEvents, safeRunEvents } from "./run_events.ts";

function events(extra: Partial<AgentRunEvents> = {}) {
  const labels: string[] = [];
  const requests: AgentClientToolRequest[] = [];
  const value: AgentRunEvents = {
    status: (label) => labels.push(label),
    text: () => {},
    reset: () => {},
    clientTool: (request) => requests.push(request),
    ...extra,
  };
  return { value, labels, requests };
}

Deno.test("the app says what it can do, and only known names count", () => {
  assertEquals([...parseClientToolsHeader("supplier_store_browser")], [
    SUPPLIER_STORE_BROWSER_TOOL,
  ]);
  assertEquals(
    [...parseClientToolsHeader(" supplier_store_browser , borrar_todo ")],
    [SUPPLIER_STORE_BROWSER_TOOL],
  );
  assertEquals([...parseClientToolsHeader(null)], []);
  assertEquals([...parseClientToolsHeader("")], []);
  assertEquals([...parseClientToolsHeader("x".repeat(401))], []);
});

Deno.test("an app that signs in to the taller's account says so next to the tool", () => {
  assertEquals(
    [...parseClientToolsHeader("supplier_store_browser, supplier_account_session")],
    [SUPPLIER_STORE_BROWSER_TOOL, SUPPLIER_ACCOUNT_SESSION_CAPABILITY],
  );
});

Deno.test("a request travels through the open answer with its own id", () => {
  const { value, requests, labels } = events();
  const bridge = createClientToolBridge(
    new Set([SUPPLIER_STORE_BROWSER_TOOL]),
    value,
    () => "55555555-5555-4555-8555-555555555555",
  )!;
  assertEquals(bridge.supports(SUPPLIER_STORE_BROWSER_TOOL), true);
  assertEquals(bridge.supports("otra"), false);
  assertEquals(
    bridge.request(SUPPLIER_STORE_BROWSER_TOOL, { query: "cadena 11v" }),
    "55555555-5555-4555-8555-555555555555",
  );
  assertEquals(requests, [{
    id: "55555555-5555-4555-8555-555555555555",
    tool: SUPPLIER_STORE_BROWSER_TOOL,
    input: { query: "cadena 11v" },
  }]);
  assertEquals(bridge.request("otra", {}), null, "what the app did not declare is never asked");
  bridge.status(`Revisando ${"proveedor ".repeat(12)}en el navegador del ERP…`);
  assertEquals(labels[0].length, 80, "a status line fits in the app");
  assertEquals(labels[0].endsWith("…"), true);
});

Deno.test("without the streamed answer there is nowhere to ask", () => {
  const declared = new Set([SUPPLIER_STORE_BROWSER_TOOL]);
  assertEquals(createClientToolBridge(declared, undefined), undefined);
  const { value } = events({ clientTool: undefined });
  assertEquals(createClientToolBridge(declared, value), undefined);
  assertEquals(createClientToolBridge(new Set(), events().value), undefined);
  assertEquals(createClientToolBridge(undefined, events().value), undefined);
});

Deno.test("a listener that breaks never breaks the answer", () => {
  const safe = safeRunEvents({
    status: () => {},
    text: () => {},
    reset: () => {},
    clientTool: () => {
      throw new Error("la app cerró");
    },
  })!;
  const bridge = createClientToolBridge(new Set([SUPPLIER_STORE_BROWSER_TOOL]), safe)!;
  // No lanza: el pedido se pierde y quien espera se queda sin lectura.
  bridge.request(SUPPLIER_STORE_BROWSER_TOOL, {});
  bridge.status("Revisando…");
});
