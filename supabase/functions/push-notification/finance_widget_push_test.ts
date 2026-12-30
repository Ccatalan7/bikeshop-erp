import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  buildFinanceWidgetMessage,
  financeWidgetTokens,
} from "./finance_widget_push.ts";

const device = { user_id: "u1", device_key: "phone-a" };

Deno.test("only the installation that reads is told, and once", () => {
  const tokens = financeWidgetTokens([device], [
    { user_id: "u1", device_key: "phone-a", fcm_token: "t1" },
    { user_id: "u1", device_key: "phone-a", fcm_token: "t1" },
    // The same person's Mac, and a phone from before it said its key.
    { user_id: "u1", device_key: "mac", fcm_token: "t2" },
    { user_id: "u1", device_key: null, fcm_token: "t3" },
    // Another person signed in on that phone.
    { user_id: "u2", device_key: "phone-a", fcm_token: "t4" },
  ]);
  assertEquals(tokens.map((token) => token.fcm_token), ["t1"]);
});

Deno.test("the signal carries no figure and nothing to show", () => {
  const message = buildFinanceWidgetMessage("t1") as Record<string, unknown>;
  assertEquals(message.data, { kind: "finance_widget" });
  assertEquals("notification" in message, false);
});

Deno.test("the signal waits for a phone with its screen off", () => {
  const message = buildFinanceWidgetMessage("t1");
  // A night, or a morning asleep: the last sale still arrives on waking up.
  assertEquals(parseInt(message.android.ttl) >= 12 * 60 * 60, true);
  // Several may be waiting. A shared key would take one of the four that FCM
  // keeps for this app, and the chats use them.
  assertEquals("collapse_key" in message.android, false);
});
