import { assertEquals } from "jsr:@std/assert@1";
import {
  claudeErrorFactsFromBody,
  claudeErrorFactsFromSdkError,
  claudeStopFor,
  claudeStopReasonError,
} from "./claude_stop.ts";

const body = (type: string, message: string, errorCode?: string) =>
  JSON.stringify({
    type: "error",
    error: {
      type,
      message,
      ...(errorCode ? { details: { error_code: errorCode } } : {}),
    },
  });

Deno.test("the credit running out stops Claude until the next credit", () => {
  const facts = claudeErrorFactsFromBody(
    400,
    body(
      "invalid_request_error",
      "Your credit balance is too low to access the Anthropic API. Please go to Plans & Billing to upgrade or purchase credits.",
    ),
  );
  assertEquals(claudeStopFor(facts), "credit_exhausted");
  assertEquals(claudeStopFor({ status: 402, type: "billing_error" }), "credit_exhausted");
});

Deno.test("the workspace cap and the organization cap stop Claude until the 1st", () => {
  for (
    const message of [
      "You have reached your specified workspace API usage limits. You will regain access on 2027-01-01 at 00:00 UTC.",
      "You have reached your specified API usage limits. You will regain access on 2027-01-01 at 00:00 UTC.",
    ]
  ) {
    const facts = claudeErrorFactsFromBody(400, body("invalid_request_error", message));
    assertEquals(claudeStopFor(facts), "spend_limit_reached");
  }
  const tierCap = claudeErrorFactsFromBody(
    429,
    body(
      "rate_limit_error",
      "You have reached your API usage limits: your organization has crossed its monthly API usage threshold.",
      "enforced_spend_limit_reached",
    ),
  );
  assertEquals(claudeStopFor(tierCap), "spend_limit_reached");
});

Deno.test("a per-minute limit or an invalid field is not a money stop", () => {
  assertEquals(
    claudeStopFor(
      claudeErrorFactsFromBody(
        429,
        body(
          "rate_limit_error",
          "Number of request tokens has exceeded your per-minute rate limit",
        ),
      ),
    ),
    null,
  );
  assertEquals(
    claudeStopFor(
      claudeErrorFactsFromBody(429, body("rate_limit_error", "ramp", "ramp_limit_exceeded")),
    ),
    null,
  );
  assertEquals(
    claudeStopFor(
      claudeErrorFactsFromBody(
        400,
        body("invalid_request_error", "messages.0.content: Input should be a valid list"),
      ),
    ),
    null,
  );
  assertEquals(claudeStopFor(claudeErrorFactsFromBody(400, "not json")), null);
  assertEquals(claudeStopFor({}), null);
});

Deno.test("the SDK error is read by shape: status, type, API message and code", () => {
  const sdkError = Object.assign(new Error("400 {...}"), {
    status: 400,
    type: "invalid_request_error",
    apiMessage: "You have reached your specified workspace API usage limits.",
    errorCode: null,
  });
  assertEquals(claudeStopFor(claudeErrorFactsFromSdkError(sdkError)), "spend_limit_reached");
  const tierCap = Object.assign(new Error("429"), {
    status: 429,
    type: "rate_limit_error",
    apiMessage: "monthly API usage threshold",
    errorCode: "enforced_spend_limit_reached",
  });
  assertEquals(claudeStopFor(claudeErrorFactsFromSdkError(tierCap)), "spend_limit_reached");
  // Un SDK que sólo trae `message` también se lee.
  assertEquals(
    claudeStopFor(claudeErrorFactsFromSdkError({
      status: 400,
      message: "400 Your credit balance is too low to access the Anthropic API.",
    })),
    "credit_exhausted",
  );
  assertEquals(claudeErrorFactsFromSdkError(null), {});
});

Deno.test("a reply that came back but is of no use says why", () => {
  assertEquals(claudeStopReasonError("refusal"), "rechazo");
  assertEquals(claudeStopReasonError("max_tokens"), "respuesta_cortada");
  assertEquals(claudeStopReasonError("schema_enforcement_failed"), "respuesta_invalida");
  assertEquals(claudeStopReasonError("end_turn"), null);
  assertEquals(claudeStopReasonError("tool_use"), null);
});
