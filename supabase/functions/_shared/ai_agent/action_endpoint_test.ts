import {
  AgentApprovalActionError,
  createSupabaseAgentApprovalActionExecutor,
  parseApprovalActionRequest,
} from "./action_endpoint.ts";
import type { AgentAuthority, JsonObject } from "./contracts.ts";
import { SupabaseUserDataError } from "./supabase_user_data.ts";

const tenantId = "22222222-2222-4222-8222-222222222222";
const userId = "33333333-3333-4333-8333-333333333333";
const approvalId = "44444444-4444-4444-8444-444444444444";
const clientActionId = "55555555-5555-4555-8555-555555555555";
const taskId = "66666666-6666-4666-8666-666666666666";
const jobId = "77777777-7777-4777-8777-777777777777";
const jobBikeId = "88888888-8888-4888-8888-888888888888";
const jobItemId = "99999999-9999-4999-8999-999999999999";
const authority: AgentAuthority = {
  tenantId,
  userId,
  role: "manager",
  permissions: {},
  capabilities: ["ai.read.operational"],
  authorityFingerprint: "a".repeat(64),
};

function request(action: "approve" | "discard" = "approve") {
  return parseApprovalActionRequest({
    version: 1,
    operation: "approval_action",
    approvalId,
    approvalAction: action,
    clientActionId,
  });
}

function assertEquals(actual: unknown, expected: unknown, message: string): void {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(`${message}: ${JSON.stringify(actual)} != ${JSON.stringify(expected)}`);
  }
}

Deno.test("approval parser accepts only the exact post-click wire", () => {
  assertEquals(request(), {
    version: 1,
    operation: "approval_action",
    approvalId,
    approvalAction: "approve",
    clientActionId,
  }, "exact request");
  for (
    const invalid of [
      {},
      { ...request(), payload: { title: "injected" } },
      { ...request(), approvalId: "not-a-uuid" },
      { ...request(), approvalAction: "execute" },
      { ...request(), clientActionId: approvalId, version: 2 },
    ]
  ) {
    let rejected = false;
    try {
      parseApprovalActionRequest(invalid);
    } catch (error) {
      rejected = error instanceof AgentApprovalActionError &&
        error.code === "approval_invalid";
    }
    assertEquals(rejected, true, "invalid request is closed");
  }
});

Deno.test("approved task uses only server read-back and yields one task card", async () => {
  let parameters: JsonObject | null = null;
  const executor = createSupabaseAgentApprovalActionExecutor({
    rpc(name, next) {
      assertEquals(name, "assistant_apply_approval_v2", "fixed RPC");
      parameters = next;
      return Promise.resolve({
        authorityTenantId: tenantId,
        actorUserId: userId,
        approvalId,
        clientActionId,
        approvalState: "approved",
        action: "create_task",
        result: {
          entityId: taskId,
          title: "Llamar al cliente",
          description: "Confirmar retiro",
          status: "pending",
          priority: "high",
          dueAt: "2026-08-12T18:00:00.000000Z",
          assigneeName: "Tú",
        },
      });
    },
  });
  const response = await executor.apply(request(), authority, new AbortController().signal);
  assertEquals(parameters, {
    p_approval_id: approvalId,
    p_action: "approve",
    p_client_action_id: clientActionId,
  }, "client cannot send a task payload");
  assertEquals(response.approvalState, "approved", "terminal state");
  assertEquals(response.cards.length, 1, "one committed task card");
  assertEquals(response.cards[0].kind, "task", "preview is replaced");
  assertEquals(response.cards[0].title, "Llamar al cliente", "read-back title");
  assertEquals(response.cards[0].approvalRef ?? null, null, "committed card has no approval");
});

Deno.test("approved workshop actions use exact read-back and open the affected job", async () => {
  for (
    const [action, result, expectedDescription] of [
      [
        "update_diagnosis",
        {
          entityId: jobId,
          jobBikeId,
          jobNumber: "PG-00420",
          bikeLabel: "Trek Marlin 7",
          field: "drivetrain.chain_wear_percent",
          fieldLabel: "Desgaste de cadena",
          newValue: "0.60",
          updatedAt: "2026-08-14T01:00:00.000000Z",
        },
        "Desgaste de cadena · 0.60",
      ],
      [
        "add_workshop_item",
        {
          entityId: jobId,
          jobItemId,
          jobBikeId,
          jobNumber: "PG-00420",
          bikeLabel: "Trek Marlin 7",
          itemName: "Cambio de cadena",
          itemType: "service",
          quantity: 1,
          unitPrice: 15000,
          lineTotal: 15000,
          invoiceNumber: "FV-00420",
        },
        "Cambio de cadena · Total línea $15.000",
      ],
    ] as const
  ) {
    const executor = createSupabaseAgentApprovalActionExecutor({
      rpc() {
        return Promise.resolve({
          authorityTenantId: tenantId,
          actorUserId: userId,
          approvalId,
          clientActionId,
          approvalState: "approved",
          action,
          result,
        });
      },
    });
    const response = await executor.apply(
      request(),
      authority,
      new AbortController().signal,
    );
    assertEquals(response.cards.length, 1, `${action} produces one card`);
    assertEquals(response.cards[0].kind, "job", `${action} opens a job`);
    assertEquals(response.cards[0].entityRef?.id, jobId, `${action} binds job UUID`);
    assertEquals(
      response.cards[0].description,
      expectedDescription,
      `${action} renders server read-back`,
    );
  }
});

Deno.test("discard and expiry are terminal and never fabricate task cards", async () => {
  for (const state of ["discarded", "expired"] as const) {
    const executor = createSupabaseAgentApprovalActionExecutor({
      rpc() {
        return Promise.resolve({
          authorityTenantId: tenantId,
          actorUserId: userId,
          approvalId,
          clientActionId,
          approvalState: state,
          action: "create_task",
          result: null,
        });
      },
    });
    const response = await executor.apply(
      request("discard"),
      authority,
      new AbortController().signal,
    );
    assertEquals(response.approvalState, state, `${state} state`);
    assertEquals(response.cards, [], `${state} has no task card`);
  }
});

Deno.test("approval response is authority-bound and upstream details stay closed", async () => {
  const wrongTenant = createSupabaseAgentApprovalActionExecutor({
    rpc() {
      return Promise.resolve({
        authorityTenantId: "77777777-7777-4777-8777-777777777777",
        actorUserId: userId,
        approvalId,
        clientActionId,
        approvalState: "discarded",
        action: "create_task",
        result: null,
      });
    },
  });
  let invalidResponse = false;
  try {
    await wrongTenant.apply(request(), authority, new AbortController().signal);
  } catch (error) {
    invalidResponse = error instanceof AgentApprovalActionError &&
      error.code === "approval_unavailable";
  }
  assertEquals(invalidResponse, true, "cross-tenant response rejected");

  const malformedWrite = createSupabaseAgentApprovalActionExecutor({
    rpc() {
      return Promise.resolve({
        authorityTenantId: tenantId,
        actorUserId: userId,
        approvalId,
        clientActionId,
        approvalState: "approved",
        action: "update_diagnosis",
        result: {
          entityId: jobId,
          claimedSuccess: true,
        },
      });
    },
  });
  invalidResponse = false;
  try {
    await malformedWrite.apply(request(), authority, new AbortController().signal);
  } catch (error) {
    invalidResponse = error instanceof AgentApprovalActionError &&
      error.code === "approval_unavailable";
  }
  assertEquals(invalidResponse, true, "unverified write read-back rejected");

  for (
    const [outcome, code] of [
      ["forbidden", "approval_forbidden"],
      ["idempotency_conflict", "approval_idempotency_conflict"],
      ["unavailable", "approval_unavailable"],
    ] as const
  ) {
    const executor = createSupabaseAgentApprovalActionExecutor({
      rpc() {
        return Promise.reject(new SupabaseUserDataError("rpc_unavailable", false, outcome));
      },
    });
    let actual: string | null = null;
    try {
      await executor.apply(request(), authority, new AbortController().signal);
    } catch (error) {
      actual = error instanceof AgentApprovalActionError ? error.code : null;
    }
    assertEquals(actual, code, `${outcome} maps without upstream text`);
  }
});

Deno.test("an approved report opens the report and a discarded one keeps talking", async () => {
  const reportId = "abababab-abab-4bab-8bab-abababababab";
  const approved = await createSupabaseAgentApprovalActionExecutor({
    rpc() {
      return Promise.resolve({
        authorityTenantId: tenantId,
        actorUserId: userId,
        approvalId,
        clientActionId,
        approvalState: "approved",
        action: "create_problem_report",
        result: {
          entityId: reportId,
          reportNo: 7,
          title: "Nada pide la fecha de entrega",
          status: "agreed",
          createdAt: "2026-12-05T00:41:00.000000Z",
        },
      });
    },
  }).apply(request(), authority, new AbortController().signal);
  assertEquals(approved.cards.length, 1, "one report card");
  assertEquals(approved.cards[0].kind, "problem_report", "the draft becomes the report");
  assertEquals(approved.cards[0].eyebrow, "Reporte 7", "it says its number");
  assertEquals(
    approved.cards[0].entityRef,
    { kind: "problemReport", id: reportId },
    "it opens the report",
  );
  assertEquals(
    approved.cards[0].approvalRef ?? null,
    null,
    "a created report has nothing left to approve",
  );

  const discarded = await createSupabaseAgentApprovalActionExecutor({
    rpc() {
      return Promise.resolve({
        authorityTenantId: tenantId,
        actorUserId: userId,
        approvalId,
        clientActionId,
        approvalState: "discarded",
        action: "create_problem_report",
        result: null,
      });
    },
  }).apply(request("discard"), authority, new AbortController().signal);
  assertEquals(discarded.cards.length, 0, "«No, falta algo» creates nothing");
  assertEquals(
    discarded.text,
    "Bien, sigamos: ¿qué falta o qué no está bien dicho?",
    "and the conversation goes on",
  );

  let rejected = false;
  try {
    await createSupabaseAgentApprovalActionExecutor({
      rpc() {
        return Promise.resolve({
          authorityTenantId: tenantId,
          actorUserId: userId,
          approvalId,
          clientActionId,
          approvalState: "approved",
          action: "create_problem_report",
          result: {
            entityId: reportId,
            reportNo: 7,
            title: "x",
            status: "resolved",
            createdAt: "2026-12-05T00:41:00Z",
          },
        });
      },
    }).apply(request(), authority, new AbortController().signal);
  } catch (error) {
    rejected = error instanceof AgentApprovalActionError;
  }
  assertEquals(rejected, true, "a read-back that is not a fresh agreed report is refused");
});

Deno.test("la confirmación de un evento devuelve su tarjeta y el descarte ninguna", async () => {
  for (const approve of [true, false]) {
    const response = await createSupabaseAgentApprovalActionExecutor({
      rpc: () =>
        Promise.resolve({
          authorityTenantId: tenantId,
          actorUserId: userId,
          approvalId,
          clientActionId,
          action: "create_stock_event",
          approvalState: approve ? "approved" : "discarded",
          result: approve
            ? {
              entityId: taskId,
              name: "Paseo",
              day: "2027-02-03",
              startsOn: "2027-02-01",
              endsOn: "2027-02-03",
              annual: false,
              source: "Equipo del taller",
            }
            : null,
        }),
    }).apply(request(approve ? "approve" : "discard"), authority, new AbortController().signal);
    assertEquals(response.cards.length, approve ? 1 : 0, "tarjetas");
    if (approve) {
      assertEquals(response.cards[0].kind, "stock_event", "confirmado");
      assertEquals(response.cards[0].destination, "stock_needs", "abre la lista");
      assertEquals(response.cards[0].approvalRef, undefined, "sin nuevo botón de confirmación");
    }
  }
});
