/**
 * The home-screen widget reads its own figures (20261223500000). Money moved,
 * so the phones with one look again: the push says only that, carries no
 * figure and shows nothing (`FinanceWidgetPing` in FinanceWidgetFeed.kt).
 *
 * Pure rules, tested in `finance_widget_push_test.ts`.
 */
export interface FinanceWidgetDevice {
  user_id: string;
  device_key: string;
}

export interface FinanceWidgetToken {
  user_id: string;
  device_key: string | null;
  fcm_token: string;
}

/** A widget nobody has on the screen stops reading, and is not told. */
export const FINANCE_WIDGET_SEEN_DAYS = 3;

/** Later than this the phone looks by itself when it wakes up. */
export const FINANCE_WIDGET_TTL_SECONDS = 10 * 60;

/** The tokens of those installations, each once. */
export function financeWidgetTokens(
  devices: readonly FinanceWidgetDevice[],
  tokens: readonly FinanceWidgetToken[],
): FinanceWidgetToken[] {
  const wanted = new Set(
    devices.map((device) => `${device.user_id}/${device.device_key}`),
  );
  const seen = new Set<string>();
  return tokens.filter((token) => {
    if (!wanted.has(`${token.user_id}/${token.device_key}`)) return false;
    if (seen.has(token.fcm_token)) return false;
    seen.add(token.fcm_token);
    return true;
  });
}

export function buildFinanceWidgetMessage(fcmToken: string) {
  return {
    token: fcmToken,
    data: { kind: "finance_widget" },
    android: {
      // Normal, not high: it shows nothing, and FCM would delay the real
      // alerts of an app whose urgent messages show nothing. With the screen
      // on, which is when somebody sees the widget, it arrives at once.
      priority: "normal",
      ttl: `${FINANCE_WIDGET_TTL_SECONDS}s`,
    },
  };
}
