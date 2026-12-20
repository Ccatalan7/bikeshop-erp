import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { type Dependencies, dispatchBankAutopilot } from "./worker.ts";
import { readStatementPdf } from "./statement_pdf.ts";

const ticket = { job_id: crypto.randomUUID(), token: "c".repeat(64) };
const lease_id = crypto.randomUUID();
const tenant_id = crypto.randomUUID();
const message_id = crypto.randomUUID();
const mail = {
  lease_id,
  tenant_id,
  message_id,
  attachment_id: "2",
  company_rut: "empresa_de_prueba",
};
const review = { facts: { rows: [{ reference: "factura" }] }, facts_hash: "h" };
const statement = { rows: [{ fingerprint: "f" }] };
const output = { decisions: [{ evidence: "unica" }], questions: [] };
const claimRpc = "claim_bank_autopilot_v1";
const readRpc = "read_bank_autopilot_v1";
const applyRpc = "apply_bank_autopilot_v1";
const failRpc = "fail_bank_autopilot_v1";
type Json = Record<string, unknown>;

function request(payload: unknown = ticket) {
  return new Request("https://banco.invalid", { method: "POST", body: JSON.stringify(payload) });
}

function fixture(claim: Json | null = mail, read: Json = { ...review }) {
  const calls: { fn: string; args: Json }[] = [];
  const downloads: string[][] = [];
  const deps: Dependencies = {
    rpc(fn, args) {
      calls.push({ fn, args });
      const data = fn === claimRpc ? claim : fn === readRpc ? read : { done: true };
      return Promise.resolve({ data, error: null });
    },
    download(...ids) {
      downloads.push(ids);
      return Promise.resolve(new Uint8Array([1, 2, 3]));
    },
    read(bytes, id, rut) {
      assertEquals(bytes, new Uint8Array([1, 2, 3]));
      assertEquals(id, message_id);
      assertEquals(rut, mail.company_rut);
      return Promise.resolve({ ok: true, statement });
    },
    decide(input) {
      assertEquals(JSON.parse(input), review.facts);
      return JSON.stringify(output);
    },
    engineVersion: "test-v1",
  };
  return { deps, calls, downloads };
}

Deno.test("sin boleto, con parámetros ajenos o más de 512 bytes no se consulta la base", async () => {
  const { deps, calls } = fixture();
  for (
    const input of [null, {}, { ...ticket, tenant_id }, { ...ticket, token: "x".repeat(64) }, {
      job_id: "x",
      token: ticket.token,
    }, "x".repeat(513)]
  ) {
    assertEquals((await dispatchBankAutopilot(request(input), deps)).status, 400);
  }
  assertEquals(
    (await dispatchBankAutopilot(new Request("https://banco.invalid"), deps)).status,
    405,
  );
  assertEquals(calls, []);
});

Deno.test("boleto consumido o vencido, y modo sin trabajo, nunca descargan un adjunto", async () => {
  for (const claim of [null, { done: true }]) {
    const { deps, calls, downloads } = fixture(claim);
    const response = await dispatchBankAutopilot(request(), deps);
    assertEquals(response.status, claim ? 202 : 403);
    assertEquals(calls.map((c) => c.fn), [claimRpc]);
    assertEquals(downloads, []);
  }
});

Deno.test("leer, mirar y escribir con el arriendo original sin devolver hechos ni datos del correo", async () => {
  const { deps, calls, downloads } = fixture();
  const tasks: Promise<void>[] = [];
  const response = await dispatchBankAutopilot(request(), deps, (work) => tasks.push(work));
  assertEquals(response.status, 202);
  assertEquals(await response.json(), { ok: true });
  assertEquals(tasks.length, 1);
  await Promise.all(tasks);
  assertEquals(downloads, [[tenant_id, message_id, "2"]]);
  const lease = { p_job_id: ticket.job_id, p_lease_id: lease_id };
  assertEquals(calls, [
    { fn: claimRpc, args: { p_job_id: ticket.job_id, p_token: ticket.token } },
    { fn: readRpc, args: { ...lease, p_statement: statement } },
    {
      fn: applyRpc,
      args: {
        ...lease,
        p_facts_hash: review.facts_hash,
        p_result: output,
        p_engine_version: "test-v1",
      },
    },
  ]);
});

Deno.test("comprobar una importación o esperar otra cartola termina al leer, sin escribir decisiones", async () => {
  for (const claim of [{ ...mail, mode: "check" }, mail]) {
    const { deps, calls } = fixture(claim, { done: true });
    await dispatchBankAutopilot(request(), deps);
    assertEquals(calls.map((c) => c.fn), [claimRpc, readRpc]);
  }
});

Deno.test("mirada por reloj, sin correo, conserva la huella y la versión", async () => {
  const { deps, calls, downloads } = fixture({ lease_id, ...review });
  await dispatchBankAutopilot(request(), deps);
  assertEquals(downloads, []);
  assertEquals(calls.map((c) => c.fn), [claimRpc, applyRpc]);
  assertEquals(calls[1].args.p_facts_hash, review.facts_hash);
  assertEquals(calls[1].args.p_engine_version, deps.engineVersion);
});

Deno.test("errores cortos, sin datos del adjunto, empresa ni mensajes del proveedor", async () => {
  const fail = () => {
    throw new Error("detalle privado");
  };
  for (
    const [phase, code] of Object.entries({
      download: "attachment_unavailable",
      read: "read_failed",
      decide: "engine_failed",
      balance: "reader_balance_mismatch",
      facts: "engine_failed",
      apply: "apply_failed",
    })
  ) {
    const { deps, calls } = fixture();
    if (phase === "download") deps.download = fail;
    if (phase === "read") deps.read = fail;
    if (phase === "decide") deps.decide = fail;
    if (phase === "balance") {
      deps.read = () => Promise.resolve({ ok: false, code: "reader_balance_mismatch" });
    }
    if (phase === "facts") deps.decide = () => JSON.stringify({ error: "invalid_facts" });
    if (phase === "apply") {
      const rpc = deps.rpc;
      deps.rpc = (fn, args) => fn === applyRpc ? fail() : rpc(fn, args);
    }
    const response = await dispatchBankAutopilot(request(), deps);
    assertEquals(await response.json(), { ok: true });
    assertEquals(calls.at(-1), {
      fn: failRpc,
      args: { p_job_id: ticket.job_id, p_lease_id: lease_id, p_code: code },
    });
    assert(!JSON.stringify(calls).includes(mail.company_rut));
  }
});

Deno.test("no se consulta una clave para un archivo inválido o demasiado grande", async () => {
  const reject = () => {
    throw new Error("no se debe pedir clave");
  };
  const invalid = await readStatementPdf(new Uint8Array(1), message_id, null, reject);
  assertEquals(invalid, { ok: false, code: "pdf_invalid" });
  const huge = await readStatementPdf(
    new Uint8Array(12 * 1024 * 1024 + 1),
    message_id,
    null,
    reject,
  );
  assertEquals(huge, { ok: false, code: "pdf_too_large" });
});
