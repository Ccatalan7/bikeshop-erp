// An unpaid Mercado Pago order closes by itself when its payment window is
// over, but only after asking Mercado Pago whether a payment exists for it
// (2026-12-01, the owner: «Hazlo como lo hacen todas las empresas»).
//
// The database names the orders whose window ended
// (`claim_mercadopago_order_settlements_v1`, with every external reference
// the order's links used). For each one this asks Mercado Pago's payment
// search, reads every payment it finds again by its id, hands each to the
// same code the webhook runs (`applyMercadoPagoPayment`), and tells the
// database the verdict (`complete_mercadopago_order_settlement_v1`):
//
//   * an approved payment → «paid»: the order was paid and is now recorded,
//     even if Mercado Pago's notice never arrived;
//   * a payment still in review → «in_review»: ask again in half an hour;
//   * nothing, or only refused payments → «none»: the database closes the
//     order after checking everything again under its lock;
//   * Mercado Pago could not be asked → «retry»: nothing closes.
//
// The access token goes only to api.mercadopago.com and never leaves in the
// worker's answer.
import { paymentOrderIdentity } from "./mercadopago_preference.ts";

export type SettlementClaim = {
  order_id: string;
  tenant_id: string;
  lease_token: string;
  external_references: string[];
};

export type SettlementVerdict = "none" | "paid" | "in_review" | "retry";

export type SettlementSummary = {
  claimed: number;
  closed: number;
  paid: number;
  in_review: number;
  retry: number;
  skipped: number;
};

type FetchLike = (input: string, init?: RequestInit) => Promise<Response>;

type QueryResult = { data: any; error: { message: string } | null };

export type SettlementClient = {
  rpc(name: string, args: Record<string, unknown>): PromiseLike<QueryResult>;
  from(table: string): any;
};

export type ApplyPayment = (
  payment: Record<string, any>,
  claim: SettlementClaim,
  paymentId: string,
) => Promise<unknown>;

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const inReview = new Set(["pending", "in_process", "authorized", "in_mediation"]);

/** What a set of Mercado Pago payment states means for an unpaid order. */
export function settlementVerdict(
  statuses: string[],
): Exclude<SettlementVerdict, "retry"> {
  const normalized = statuses.map((status) => status.trim().toLowerCase());
  if (normalized.includes("approved")) return "paid";
  if (normalized.some((status) => inReview.has(status))) return "in_review";
  return "none";
}

export function paymentSearchUrl(externalReference: string): string {
  const url = new URL("https://api.mercadopago.com/v1/payments/search");
  url.searchParams.set("external_reference", externalReference);
  url.searchParams.set("sort", "date_created");
  url.searchParams.set("criteria", "desc");
  url.searchParams.set("limit", "50");
  return url.toString();
}

export function paymentUrl(paymentId: string): string {
  return `https://api.mercadopago.com/v1/payments/${encodeURIComponent(paymentId)}`;
}

/** The claims the database handed out, or none when they do not look right. */
export function parseSettlementClaims(data: unknown): SettlementClaim[] {
  if (!Array.isArray(data)) return [];
  const claims: SettlementClaim[] = [];
  for (const raw of data) {
    if (raw == null || typeof raw !== "object") continue;
    const row = raw as Record<string, unknown>;
    const orderId = typeof row.order_id === "string" ? row.order_id : "";
    const tenantId = typeof row.tenant_id === "string" ? row.tenant_id : "";
    const leaseToken = typeof row.lease_token === "string" ? row.lease_token : "";
    if (!uuidPattern.test(orderId) || !uuidPattern.test(tenantId) || !uuidPattern.test(leaseToken)) {
      continue;
    }
    const references = Array.isArray(row.external_references)
      ? [...new Set(
        row.external_references
          .filter((value): value is string => typeof value === "string")
          .map((value) => value.trim())
          .filter((value) => value.length > 0 && value.length <= 200),
      )]
      : [];
    if (references.length === 0) continue;
    claims.push({
      order_id: orderId.toLowerCase(),
      tenant_id: tenantId.toLowerCase(),
      lease_token: leaseToken,
      external_references: references,
    });
  }
  return claims;
}

class SettlementError extends Error {
  constructor(readonly code: string) {
    super(code);
  }
}

async function tenantAccessToken(
  supabase: SettlementClient,
  tenantId: string,
): Promise<string> {
  const { data, error } = await supabase
    .from("website_settings")
    .select("value")
    .eq("tenant_id", tenantId)
    .eq("key", "mercadopago_access_token")
    .limit(1);
  if (error) throw new SettlementError("credential_lookup_failed");
  const token = typeof data?.[0]?.value === "string" ? data[0].value.trim() : "";
  if (!token) throw new SettlementError("credential_unavailable");
  return token;
}

async function readJson(response: Response): Promise<any> {
  try {
    return await response.json();
  } catch {
    return null;
  }
}

/** Whether a payment Mercado Pago returned is this claim's order. */
function belongsToClaim(payment: unknown, claim: SettlementClaim): boolean {
  const identity = paymentOrderIdentity(payment);
  return identity != null &&
    identity.orderId === claim.order_id &&
    (identity.tenantId == null || identity.tenantId === claim.tenant_id);
}

async function settleOne(
  claim: SettlementClaim,
  token: string,
  fetchImpl: FetchLike,
  applyPayment: ApplyPayment,
): Promise<{ verdict: Exclude<SettlementVerdict, "retry">; payments: Array<{ id: string; status: string }> }> {
  const headers = { Authorization: `Bearer ${token}` };
  const found = new Set<string>();
  for (const reference of claim.external_references) {
    const response = await fetchImpl(paymentSearchUrl(reference), { headers });
    if (!response.ok) throw new SettlementError(`search_http_${response.status}`);
    const body = await readJson(response);
    const results = Array.isArray(body?.results) ? body.results : null;
    if (results == null) throw new SettlementError("search_unreadable");
    for (const result of results) {
      const id = result?.id == null ? "" : String(result.id).trim();
      if (id && id.length <= 40 && belongsToClaim(result, claim)) found.add(id);
    }
  }

  const payments: Array<{ id: string; status: string }> = [];
  for (const paymentId of found) {
    // Read it again by its id, as the webhook does with a notice.
    const response = await fetchImpl(paymentUrl(paymentId), { headers });
    if (!response.ok) throw new SettlementError(`payment_http_${response.status}`);
    const payment = await readJson(response);
    if (payment == null || typeof payment !== "object" || !belongsToClaim(payment, claim)) {
      throw new SettlementError("payment_identity_changed");
    }
    await applyPayment(payment, claim, paymentId);
    payments.push({ id: paymentId, status: String(payment.status ?? "").trim().toLowerCase() });
  }

  return {
    verdict: settlementVerdict(payments.map((payment) => payment.status)),
    payments,
  };
}

export async function settleUnpaidMercadoPagoOrders(params: {
  supabase: SettlementClient;
  workerId: string;
  applyPayment: ApplyPayment;
  limit?: number;
  fetchImpl?: FetchLike;
}): Promise<SettlementSummary> {
  const fetchImpl = params.fetchImpl ?? fetch;
  const summary: SettlementSummary = {
    claimed: 0,
    closed: 0,
    paid: 0,
    in_review: 0,
    retry: 0,
    skipped: 0,
  };

  const { data, error } = await params.supabase.rpc(
    "claim_mercadopago_order_settlements_v1",
    { p_worker_id: params.workerId, p_limit: params.limit ?? 5, p_lease_seconds: 120 },
  );
  if (error) throw new Error("Could not claim unpaid orders");
  const claims = parseSettlementClaims(data);
  summary.claimed = claims.length;

  for (const claim of claims) {
    let verdict: SettlementVerdict = "retry";
    let payments: Array<{ id: string; status: string }> = [];
    let errorCode: string | null = null;
    try {
      const token = await tenantAccessToken(params.supabase, claim.tenant_id);
      ({ verdict, payments } = await settleOne(claim, token, fetchImpl, params.applyPayment));
    } catch (settlementError) {
      verdict = "retry";
      payments = [];
      errorCode = settlementError instanceof SettlementError
        ? settlementError.code
        : "settlement_unexpected_error";
    }

    const { data: completion, error: completionError } = await params.supabase.rpc(
      "complete_mercadopago_order_settlement_v1",
      {
        p_order_id: claim.order_id,
        p_lease_token: claim.lease_token,
        p_verdict: verdict,
        p_provider_payments: payments,
        p_error: errorCode,
      },
    );
    if (completionError || completion?.accepted !== true) {
      summary.retry += 1;
      continue;
    }
    switch (completion.state) {
      case "closed":
        summary.closed += 1;
        break;
      case "paid":
        summary.paid += 1;
        break;
      case "in_review":
        summary.in_review += 1;
        break;
      case "skipped":
        summary.skipped += 1;
        break;
      default:
        summary.retry += 1;
    }
  }

  return summary;
}
