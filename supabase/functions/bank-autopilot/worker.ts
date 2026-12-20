import { UUID } from "../_shared/mail_attachment.ts";
import type { PdfReading } from "./statement_pdf.ts";

type Json = Record<string, unknown>;
type Ticket = { job_id: string; token: string };
type Claim = {
  lease_id: string;
  tenant_id?: string;
  message_id?: string;
  attachment_id?: string;
  company_rut?: string;
  mode?: string;
  facts?: Json;
  facts_hash?: string;
  done?: boolean;
};
type Rpc = (name: string, args: Json) => PromiseLike<{ data: unknown; error: unknown }>;
export type Dependencies = {
  rpc: Rpc;
  download: (tenantId: string, messageId: string, attachmentId: string) => Promise<Uint8Array>;
  read: (bytes: Uint8Array, messageId: string, companyRut: string | null) => Promise<PdfReading>;
  decide: (facts: string) => string;
  engineVersion: string;
};

function json(status: number, code?: string): Response {
  return Response.json(code ? { ok: false, error: code } : { ok: true }, { status });
}

async function parseTicket(req: Request): Promise<Ticket | null> {
  if (!req.body) return null;
  const bytes = new Uint8Array(512);
  let length = 0;
  try {
    for await (const part of req.body) {
      if (length + part.length > bytes.length) return null;
      bytes.set(part, length);
      length += part.length;
    }
    const input = JSON.parse(new TextDecoder().decode(bytes.subarray(0, length)));
    if (
      !input || Object.keys(input).length !== 2 ||
      typeof input.job_id !== "string" || !UUID.test(input.job_id) ||
      typeof input.token !== "string" || !/^[0-9a-f]{64}$/.test(input.token)
    ) return null;
    return { job_id: input.job_id, token: input.token };
  } catch {
    return null;
  }
}

// Sólo se usan el taller, el correo y el adjunto que entrega la base. No se
// devuelve información del trabajo, ni se propagan excepciones de terceros.
export async function dispatchBankAutopilot(
  req: Request,
  deps: Dependencies,
  waitUntil?: (work: Promise<void>) => void,
): Promise<Response> {
  if (req.method !== "POST") return json(405, "method_not_allowed");
  const ticket = await parseTicket(req);
  if (!ticket) return json(400, "invalid_ticket");
  let claim: Claim;
  try {
    const { data, error } = await deps.rpc("claim_bank_autopilot_v1", {
      p_job_id: ticket.job_id,
      p_token: ticket.token,
    });
    if (error) return json(503, "claim_failed");
    if (!data || typeof data !== "object") return json(403, "invalid_ticket");
    claim = data as Claim;
    if (claim.done || claim.mode === "off") return json(202);
    if (typeof claim.lease_id !== "string" || !UUID.test(claim.lease_id)) {
      return json(503, "claim_failed");
    }
  } catch {
    return json(503, "claim_failed");
  }

  const work = runClaimedJob(deps, ticket.job_id, claim);
  if (waitUntil) waitUntil(work);
  else await work;
  return json(202);
}

async function runClaimedJob(deps: Dependencies, jobId: string, claim: Claim): Promise<void> {
  const lease = { p_job_id: jobId, p_lease_id: claim.lease_id };
  const fail = async (code: string) => {
    try {
      await deps.rpc("fail_bank_autopilot_v1", { ...lease, p_code: code });
    } catch {
      // La base recupera el trabajo al vencer el arriendo.
    }
  };

  let phase = "attachment_unavailable";
  try {
    let review: Pick<Claim, "facts" | "facts_hash" | "done"> = claim;
    if (claim.mode === "check" && !claim.message_id) return fail("read_failed");
    if (claim.message_id) {
      if (!claim.tenant_id || !claim.attachment_id) return fail("attachment_unavailable");
      const bytes = await deps.download(claim.tenant_id, claim.message_id, claim.attachment_id);
      phase = "read_failed";
      const read = await deps.read(bytes, claim.message_id, claim.company_rut ?? null);
      if (!read.ok) return fail(read.code);
      const { data, error } = await deps.rpc("read_bank_autopilot_v1", {
        ...lease,
        p_statement: read.statement,
      });
      if (error || !data || typeof data !== "object") return fail(phase);
      review = data;
      if (review.done || claim.mode === "check") return;
    }
    if (!review.facts || !review.facts_hash) return fail("read_failed");
    phase = "engine_failed";
    const result = JSON.parse(deps.decide(JSON.stringify(review.facts)));
    if (!result || typeof result !== "object" || result.error) return fail(phase);
    phase = "apply_failed";
    const { data, error } = await deps.rpc("apply_bank_autopilot_v1", {
      ...lease,
      p_facts_hash: review.facts_hash,
      p_result: result,
      p_engine_version: deps.engineVersion,
    });
    if (error || !(data as { done?: boolean } | null)?.done) return fail(phase);
  } catch {
    await fail(phase);
  }
}
