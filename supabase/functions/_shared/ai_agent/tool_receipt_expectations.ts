import { type AgentAuthority, agentCapabilities } from "./contracts.ts";
import { toolPolicyDecision, toolRisk } from "./runtime.ts";
import { createDefaultAgentToolRegistry, MAX_FIT_ROWS } from "./tool_registry.ts";

/// Lo que la base tiene que saber de cada herramienta que el gateway puede
/// ofrecer, para aceptar su recibo
/// (assistant_runtime.assistant_tool_receipt_contract_internal_v1).
///
/// Si falta la fila, o el tope es menor que lo que el esquema deja pedir, la
/// herramienta corre bien y el turno muere igual al anotar el recibo
/// (2026-08-16, 2026-08-23 y 2026-12-13: tres veces con la regla sólo escrita
/// en un documento). Esta lista sale del registro mismo; la usan
/// tool_receipt_contract_test.ts contra la última migración y
/// scripts/db/check_assistant_tool_receipts.sh contra la base instalada,
/// antes de cada despliegue del gateway.
export interface ToolReceiptExpectation {
  name: string;
  risk: string;
  policyDecision: string;
  /// El mayor límite de filas que puede devolver la lectura.
  minimumCeiling: number;
}

const everyCapability: AgentAuthority = {
  userId: "11111111-1111-4111-8111-111111111111",
  tenantId: "22222222-2222-4222-8222-222222222222",
  role: "owner",
  permissions: {},
  capabilities: [...agentCapabilities],
  authorityFingerprint: "a".repeat(64),
};

export function toolReceiptExpectations(): ToolReceiptExpectation[] {
  return createDefaultAgentToolRegistry({ publicResearch: true })
    .advertisedFor(everyCapability)
    .map((tool) => ({
      name: tool.name,
      risk: toolRisk(tool.name),
      policyDecision: toolPolicyDecision(tool.name),
      minimumCeiling: tool.name === "what_fits"
        ? MAX_FIT_ROWS
        : tool.parameters.properties?.limit?.maximum ?? 1,
    }));
}

/// Una fila por herramienta que la base instalada no puede anotar. Los nombres
/// son identificadores snake_case que el registro ya validó y el resto sale de
/// dos funciones con valores fijos: no hay texto libre que escapar.
export function installedContractQuery(expectations: readonly ToolReceiptExpectation[]): string {
  const rows = expectations.map((tool) => {
    for (const value of [tool.name, tool.risk, tool.policyDecision]) {
      if (!/^[a-z][a-z0-9_]{1,63}$/.test(value)) throw new Error("unexpected receipt value");
    }
    if (!Number.isSafeInteger(tool.minimumCeiling) || tool.minimumCeiling < 1) {
      throw new Error("unexpected receipt ceiling");
    }
    return `('${tool.name}', '${tool.risk}', '${tool.policyDecision}', ${tool.minimumCeiling})`;
  });
  return [
    "select expected.tool_name,",
    "       case when found.risk is null then 'sin fila'",
    "            when found.risk <> expected.risk then 'riesgo ' || found.risk",
    "            when found.policy_decision <> expected.policy_decision",
    "              then 'politica ' || found.policy_decision",
    "            else 'tope ' || found.max_result_count end as problema",
    "from (values",
    `  ${rows.join(",\n  ")}`,
    ") expected(tool_name, risk, policy_decision, minimum_ceiling)",
    "left join lateral assistant_runtime.assistant_tool_receipt_contract_internal_v1(",
    "  expected.tool_name) found on true",
    "where found.risk is null",
    "   or found.risk <> expected.risk",
    "   or found.policy_decision <> expected.policy_decision",
    "   or found.max_result_count < expected.minimum_ceiling",
    "order by expected.tool_name;",
  ].join("\n");
}

if (import.meta.main) console.log(installedContractQuery(toolReceiptExpectations()));
