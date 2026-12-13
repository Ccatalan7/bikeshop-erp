import { assertEquals } from "jsr:@std/assert@1";
import { installedContractQuery, toolReceiptExpectations } from "./tool_receipt_expectations.ts";

// La base guarda su propia lista de herramientas del asistente
// (assistant_tool_receipt_contract_internal_v1) y rechaza el recibo de una
// herramienta que no está en ella, o que devuelve más de su tope: el turno
// muere después de haber gastado la llamada al modelo. Pasó el 2026-08-16
// (sin fila), el 2026-08-23 (el tope decía 4 y el esquema dejaba pedir 5) y el
// 2026-12-13 (check_supplier_stock sin fila, en un turno real del dueño), con
// la regla escrita en un documento las tres veces. Esta prueba lee la última
// migración que define la lista y exige que cada herramienta que el gateway
// puede ofrecer tenga su fila, con el mismo riesgo, la misma política y un
// tope que alcance para lo que su esquema deja pedir.

const contractFunction = "assistant_runtime.assistant_tool_receipt_contract_internal_v1";

interface ContractRow {
  risk: string;
  policyDecision: string;
  maxResultCount: number;
}

async function latestReceiptContract(): Promise<{ file: string; rows: Map<string, ContractRow> }> {
  const directory = new URL("../../../migrations/", import.meta.url);
  const files: string[] = [];
  for await (const entry of Deno.readDir(directory)) {
    if (entry.isFile && /^\d{14}_.+\.sql$/.test(entry.name)) files.push(entry.name);
  }
  files.sort();
  for (const file of files.reverse()) {
    const text = await Deno.readTextFile(new URL(file, directory));
    const start = text.toLowerCase().indexOf(`function ${contractFunction}(`);
    if (start < 0) continue;
    // El cuerpo termina en `$function$;` (pg_get_functiondef) o en `$$;`.
    const tail = text.slice(start);
    const end = tail.search(/\$(function)?\$;/);
    const body = end < 0 ? tail : tail.slice(0, end);
    const rows = new Map<string, ContractRow>();
    for (
      const match of body.matchAll(
        /\(\s*'([a-z][a-z0-9_]*)',\s*'([a-z_]+)',\s*'([a-z_]+)',\s*(\d+)\s*\)/g,
      )
    ) {
      rows.set(match[1], {
        risk: match[2],
        policyDecision: match[3],
        maxResultCount: Number(match[4]),
      });
    }
    return { file, rows };
  }
  throw new Error(`No migration defines ${contractFunction}`);
}

Deno.test("every tool the gateway can offer has its receipt row in the database", async () => {
  const { file, rows } = await latestReceiptContract();
  const offered = toolReceiptExpectations();
  assertEquals(offered.length > 20, true, "the registry lists its tools");
  assertEquals(
    offered.filter((tool) => !rows.has(tool.name)).map((tool) => tool.name),
    [],
    `tools without a receipt row in ${file}`,
  );
  for (const tool of offered) {
    const row = rows.get(tool.name)!;
    assertEquals(row.risk, tool.risk, `${tool.name}: risk in ${file}`);
    assertEquals(row.policyDecision, tool.policyDecision, `${tool.name}: policy in ${file}`);
    assertEquals(
      row.maxResultCount >= tool.minimumCeiling,
      true,
      `${tool.name}: its schema lets the model ask for ${tool.minimumCeiling} results and ` +
        `${file} accepts ${row.maxResultCount}`,
    );
  }
});

Deno.test("the stock check fits its receipt ceiling", async () => {
  const { rows } = await latestReceiptContract();
  // Hasta 5 archivos de proveedor y 5 tiendas por llamada (tool_executor.ts).
  assertEquals(rows.get("check_supplier_stock")?.maxResultCount, 10);
});

Deno.test("the installed-contract query names every offered tool and nothing free-form", () => {
  const offered = toolReceiptExpectations();
  const query = installedContractQuery(offered);
  for (const tool of offered) {
    assertEquals(
      query.includes(`('${tool.name}', '${tool.risk}', '${tool.policyDecision}', `),
      true,
    );
  }
  assertEquals(query.includes("('search_inventory', 'read', 'allowed', 10)"), true);
  assertEquals(query.includes("('research_public_web', 'public_research', 'allowed', 1)"), true);
  assertEquals(query.includes("('prepare_task', 'draft', 'approval_required', 1)"), true);
  assertEquals(/;[^;]*;/.test(query), false, "one statement");
});
