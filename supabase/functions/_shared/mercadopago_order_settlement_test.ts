import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  parseSettlementClaims,
  paymentSearchUrl,
  settlementVerdict,
  settleUnpaidMercadoPagoOrders,
} from "./mercadopago_order_settlement.ts";

const TENANT = "5443b130-cc28-45af-a420-cd500b288890";
const ORDER = "f75c5828-42bc-4f06-9325-4884adae84ef";
const OTHER_ORDER = "11111111-2222-4333-8444-555555555555";
const LEASE = "0b0b0b0b-0000-4000-8000-000000000001";
const REFERENCE = `vb1:${TENANT}:${ORDER}:1`;

Deno.test("what Mercado Pago's payments mean for an unpaid order", () => {
  assertEquals(settlementVerdict([]), "none");
  assertEquals(settlementVerdict(["rejected", "cancelled"]), "none");
  assertEquals(settlementVerdict(["rejected", "in_process"]), "in_review");
  assertEquals(settlementVerdict(["pending"]), "in_review");
  assertEquals(settlementVerdict(["rejected", "APPROVED"]), "paid");
});

Deno.test("the search asks for one reference, newest first", () => {
  const url = new URL(paymentSearchUrl(REFERENCE));
  assertEquals(url.host, "api.mercadopago.com");
  assertEquals(url.pathname, "/v1/payments/search");
  assertEquals(url.searchParams.get("external_reference"), REFERENCE);
  assertEquals(url.searchParams.get("sort"), "date_created");
});

Deno.test("only well-formed claims are settled", () => {
  assertEquals(
    parseSettlementClaims([
      { order_id: ORDER, tenant_id: TENANT, lease_token: LEASE, external_references: [REFERENCE, ORDER, REFERENCE] },
      { order_id: "not-a-uuid", tenant_id: TENANT, lease_token: LEASE, external_references: [ORDER] },
      { order_id: ORDER, tenant_id: TENANT, lease_token: LEASE, external_references: [] },
    ]),
    [{ order_id: ORDER, tenant_id: TENANT, lease_token: LEASE, external_references: [REFERENCE, ORDER] }],
  );
  assertEquals(parseSettlementClaims(null), []);
});

type Call = { name: string; args: Record<string, unknown> };

function fakeDatabase(options: { token?: string | null; completionState?: string } = {}) {
  const calls: Call[] = [];
  const client = {
    rpc(name: string, args: Record<string, unknown>) {
      calls.push({ name, args });
      if (name === "claim_mercadopago_order_settlements_v1") {
        return Promise.resolve({
          data: [{
            order_id: ORDER,
            tenant_id: TENANT,
            lease_token: LEASE,
            external_references: [REFERENCE, ORDER],
          }],
          error: null,
        });
      }
      const verdict = String(args.p_verdict);
      const state = options.completionState ??
        ({ none: "closed", paid: "paid", in_review: "in_review", retry: "retry" } as Record<string, string>)[verdict];
      return Promise.resolve({ data: { accepted: true, state }, error: null });
    },
    from(_table: string) {
      const token = options.token === undefined ? "APP_USR-test-token" : options.token;
      const chain = {
        select: () => chain,
        eq: () => chain,
        limit: () => Promise.resolve({ data: token == null ? [] : [{ value: token }], error: null }),
      };
      return chain;
    },
  };
  return { client, calls };
}

function payment(id: number, status: string, orderId = ORDER) {
  return {
    id,
    status,
    external_reference: `vb1:${TENANT}:${orderId}:1`,
    transaction_amount: 25490,
    currency_id: "CLP",
  };
}

function fakeMercadoPago(searchResults: Record<string, unknown[]>, options: { failSearch?: number } = {}) {
  const requests: Array<{ url: string; auth: string | null }> = [];
  const fetchImpl = (url: string, init?: RequestInit) => {
    requests.push({ url, auth: new Headers(init?.headers).get("authorization") });
    const parsed = new URL(url);
    if (parsed.pathname === "/v1/payments/search") {
      if (options.failSearch) {
        return Promise.resolve(Response.json({ message: "down" }, { status: options.failSearch }));
      }
      const reference = parsed.searchParams.get("external_reference") ?? "";
      return Promise.resolve(Response.json({ results: searchResults[reference] ?? [] }));
    }
    const id = decodeURIComponent(parsed.pathname.split("/").pop() ?? "");
    for (const results of Object.values(searchResults)) {
      for (const result of results as Array<{ id: number }>) {
        if (String(result.id) === id) return Promise.resolve(Response.json(result));
      }
    }
    return Promise.resolve(Response.json({}, { status: 404 }));
  };
  return { requests, fetchImpl };
}

function completion(calls: Call[]) {
  return calls.find((call) => call.name === "complete_mercadopago_order_settlement_v1")?.args;
}

Deno.test("no payment at Mercado Pago closes the order", async () => {
  const { client, calls } = fakeDatabase();
  const { requests, fetchImpl } = fakeMercadoPago({});
  const applied: string[] = [];
  const summary = await settleUnpaidMercadoPagoOrders({
    supabase: client,
    workerId: "test",
    fetchImpl,
    applyPayment: (_payment, _claim, id) => {
      applied.push(id);
      return Promise.resolve();
    },
  });
  assertEquals(summary, { claimed: 1, closed: 1, paid: 0, in_review: 0, retry: 0, skipped: 0 });
  assertEquals(applied, []);
  // Every reference of the order is asked.
  assertEquals(requests.map((request) => new URL(request.url).searchParams.get("external_reference")), [REFERENCE, ORDER]);
  assertEquals(completion(calls), {
    p_order_id: ORDER,
    p_lease_token: LEASE,
    p_verdict: "none",
    p_provider_payments: [],
    p_error: null,
  });
});

Deno.test("an approved payment found by asking is recorded, never closed", async () => {
  const { client, calls } = fakeDatabase();
  const { requests, fetchImpl } = fakeMercadoPago({
    [REFERENCE]: [payment(901, "rejected"), payment(902, "approved")],
  });
  const applied: string[] = [];
  const summary = await settleUnpaidMercadoPagoOrders({
    supabase: client,
    workerId: "test",
    fetchImpl,
    applyPayment: (_payment, _claim, id) => {
      applied.push(id);
      return Promise.resolve();
    },
  });
  assertEquals(summary.paid, 1);
  assertEquals(summary.closed, 0);
  // Each one goes through the webhook's own path, read again by its id.
  assertEquals(applied, ["901", "902"]);
  assertEquals(requests.filter((request) => request.url.includes("/v1/payments/90")).length, 2);
  assertEquals(completion(calls)?.p_verdict, "paid");
  assertEquals(completion(calls)?.p_provider_payments, [
    { id: "901", status: "rejected" },
    { id: "902", status: "approved" },
  ]);
  // The token only travels to Mercado Pago's API.
  for (const request of requests) {
    assertEquals(new URL(request.url).host, "api.mercadopago.com");
    assertEquals(request.auth, "Bearer APP_USR-test-token");
  }
});

Deno.test("a payment in review keeps the order open", async () => {
  const { client, calls } = fakeDatabase();
  const { fetchImpl } = fakeMercadoPago({ [REFERENCE]: [payment(903, "in_process")] });
  const summary = await settleUnpaidMercadoPagoOrders({
    supabase: client,
    workerId: "test",
    fetchImpl,
    applyPayment: () => Promise.resolve(),
  });
  assertEquals(summary.in_review, 1);
  assertEquals(completion(calls)?.p_verdict, "in_review");
});

Deno.test("another order's payment is not this order's", async () => {
  const { client, calls } = fakeDatabase();
  const { fetchImpl } = fakeMercadoPago({ [REFERENCE]: [payment(904, "approved", OTHER_ORDER)] });
  const applied: string[] = [];
  await settleUnpaidMercadoPagoOrders({
    supabase: client,
    workerId: "test",
    fetchImpl,
    applyPayment: (_payment, _claim, id) => {
      applied.push(id);
      return Promise.resolve();
    },
  });
  assertEquals(applied, []);
  assertEquals(completion(calls)?.p_verdict, "none");
});

Deno.test("when Mercado Pago cannot be asked, nothing closes", async () => {
  const { client, calls } = fakeDatabase();
  const { fetchImpl } = fakeMercadoPago({}, { failSearch: 500 });
  const summary = await settleUnpaidMercadoPagoOrders({
    supabase: client,
    workerId: "test",
    fetchImpl,
    applyPayment: () => Promise.resolve(),
  });
  assertEquals(summary.retry, 1);
  assertEquals(summary.closed, 0);
  assertEquals(completion(calls)?.p_verdict, "retry");
  assertEquals(completion(calls)?.p_error, "search_http_500");
});

Deno.test("a payment that cannot be recorded is a retry, not a close", async () => {
  const { client, calls } = fakeDatabase();
  const { fetchImpl } = fakeMercadoPago({ [REFERENCE]: [payment(905, "approved")] });
  await settleUnpaidMercadoPagoOrders({
    supabase: client,
    workerId: "test",
    fetchImpl,
    applyPayment: () => Promise.reject(new Error("database down")),
  });
  assertEquals(completion(calls)?.p_verdict, "retry");
  assertEquals(completion(calls)?.p_error, "settlement_unexpected_error");
});

Deno.test("without the shop's Mercado Pago key, Mercado Pago is not asked", async () => {
  const { client, calls } = fakeDatabase({ token: null });
  const { requests, fetchImpl } = fakeMercadoPago({});
  await settleUnpaidMercadoPagoOrders({
    supabase: client,
    workerId: "test",
    fetchImpl,
    applyPayment: () => Promise.resolve(),
  });
  assertEquals(requests, []);
  assertEquals(completion(calls)?.p_verdict, "retry");
  assertEquals(completion(calls)?.p_error, "credential_unavailable");
});
