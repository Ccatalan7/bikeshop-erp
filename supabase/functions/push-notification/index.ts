import { createClient } from "@supabase/supabase-js";
import { JWT } from "google-auth-library";
import { pushWebhookAuthorized } from "../_shared/push_notification_auth.ts";
import { customerNameOf, externalSenderName } from "./external_sender_name.ts";
import { keep } from "./kept.ts";
import { type MessageAudience, messageAudience } from "./message_audience.ts";
import {
  buildConversationReadPushData,
  buildMessagingPushData,
  isSilentMessagingRow,
  messagePushBody,
  readSignalIsStale,
  resolveMessagingRecipientIds,
} from "./recipient_policy.ts";
import type {
  PushConversation,
  PushMessageRecord,
} from "./recipient_policy.ts";
import {
  buildOnlineOrderPush,
  onlineOrderPushEvent,
} from "./online_order_push.ts";
import type {
  OnlineOrderPush,
  OnlineOrderPushRow,
} from "./online_order_push.ts";
import {
  buildCustomerQuotePush,
  customerQuotePushEvent,
} from "./customer_quote_push.ts";
import type { CustomerQuotePushRow } from "./customer_quote_push.ts";
import {
  buildMailSummaryPush,
  MAIL_SUMMARY_ROLES,
} from "./mail_summary_push.ts";
import type { MailMorningSummary } from "./mail_summary_push.ts";
import {
  buildSupplierOrderPush,
  SUPPLIER_ORDER_ALERT_ROLES,
  supplierOrderDispatchIsNews,
} from "./supplier_order_push.ts";
import type {
  SupplierOrderDispatchPushRow,
  SupplierOrderNoticeRow,
} from "./supplier_order_push.ts";
import {
  buildPayrollVoucherPush,
  payrollPayerIds,
  payrollPeople,
  payrollVoucherIsNew,
} from "./payroll_voucher_push.ts";
import type {
  PayrollPayerProfile,
  PayrollVoucherPushLine,
  PayrollVoucherPushRow,
} from "./payroll_voucher_push.ts";
import {
  buildDatabaseStrainPush,
  DATABASE_STRAIN_ALERT_ROLES,
  databaseStrainNoticeIsNews,
} from "./database_strain_push.ts";
import type { DatabaseStrainNoticeRow } from "./database_strain_push.ts";
import {
  buildProblemReportPush,
  problemReportNoticeIsNews,
} from "./problem_report_push.ts";
import {
  buildClaudeStoppedPush,
  CLAUDE_STOPPED_NOTICE_TYPE,
  claudeStoppedNoticeIsNews,
} from "./claude_stopped_push.ts";
import {
  buildCashCountedPush,
  CASH_COUNTED_NOTICE_TYPE,
  cashCountedNoticeIsNews,
} from "./cash_counted_push.ts";
import type { CashCountedNoticeRow } from "./cash_counted_push.ts";

import {
  buildPhoneHandoffPush,
  PHONE_HANDOFF_TTL_SECONDS,
} from "./phone_handoff_push.ts";
import type { PhoneHandoffRow } from "./phone_handoff_push.ts";
import {
  buildDayClosedPush,
  DAY_CLOSED_NOTICE_TYPE,
} from "./day_closed_push.ts";
import {
  buildStockOrderPush,
  STOCK_ORDER_NOTICE_TYPE,
} from "./stock_order_push.ts";
import {
  buildTodayHandoffPush,
  TODAY_HANDOFF_NOTICE_TYPE,
} from "./today_handoff_push.ts";
import {
  buildTeamMessagesPush,
  chatAfterListening,
  isVoiceNote,
  TEAM_MESSAGE_LENGTH,
  teamChatRoute,
  teamMessageDevices,
  type TeamMessagesPush,
  type TeamMessagesRecord,
  tellWhoHeard,
  voiceNoteWords,
  withWhatItIsAbout,
} from "./team_message_push.ts";
import {
  answerKeys,
  buildChatNoticeData,
  drawsChats,
  saidInNotice,
  unreadChat,
  unreadInOneText,
  unreadWords,
  waitedNotice,
  writerOf,
} from "./chat_message_push.ts";
import {
  buildShopAccountPush,
  buildShopSignInPush,
  SHOP_ACCOUNT_NOTICE_TYPES,
  SHOP_SIGN_IN_TTL_SECONDS,
  type ShopSignInRow,
} from "./shop_sign_in_push.ts";
import {
  BANK_TRANSFER_TTL_SECONDS,
  type BankTransferRow,
  buildBankTransferPush,
  hasButtons,
  newButtonKey,
  routeForOlderApps,
} from "./bank_transfer_push.ts";
import {
  buildFinanceWidgetMessage,
  FINANCE_WIDGET_SEEN_DAYS,
  financeWidgetTokens,
} from "./finance_widget_push.ts";
import type {
  FinanceWidgetDevice,
  FinanceWidgetToken,
} from "./finance_widget_push.ts";

import { newPushIdentity } from "./browser_push.ts";
import {
  CHAT_ROUTE,
  expiresIn,
  isPhone,
  type NoticeDevice,
  noticeDevices,
  noticeSeconds,
  pushIdentity,
  ringBrowsers,
} from "./notice_devices.ts";

interface NotificationPayload {
  type: "INSERT";
  table: "messages";
  record: PushMessageRecord;
  schema: "public";
}

/** A teammate read a conversation: other devices drop its notification. */
interface ConversationReadPayload {
  type: "READ";
  table: "conversations";
  record: {
    id?: string;
    tenant_id?: string;
    staff_last_read_message_sequence?: number | null;
  };
  schema: "public";
}

/** Someone read a chat of the team (20261231430000): their phones drop it. */
interface TeamReadPayload {
  type: "READ";
  table: "conversation_participants";
  record: {
    conversation_id?: string;
    user_id?: string;
    tenant_id?: string;
    last_read_message_sequence?: number | null;
  };
  schema: "public";
}

/** A web order needs the team (20261009020000): ring the staff phones. */
interface OnlineOrderPayload {
  type: "ONLINE_ORDER";
  table: "online_orders";
  event?: string;
  record: { id?: string; tenant_id?: string };
  schema: "public";
}

/** A quote needs the team (20261103020000): ring the staff phones. */
interface CustomerQuotePayload {
  type: "CUSTOMER_QUOTE";
  table: "customer_quotes";
  event?: string;
  record: { id?: string; tenant_id?: string };
  schema: "public";
}

/** The morning summary of the mail (20261106290000): ring the office. */
interface MailSummaryPayload {
  type: "MAIL_SUMMARY";
  table: "mail_messages";
  record: { tenant_id?: string };
  schema: "public";
}

/** A payroll saved as a draft (20261121150000): ring whoever pays it. */
interface PayrollVoucherPayload {
  type: "PAYROLL_VOUCHER";
  table: "payroll_vouchers";
  record: { id?: string; tenant_id?: string };
  schema: "public";
  /**
   * Builds the alert of any draft, also an old one, and answers with it and
   * its recipients without sending anything: how a real payroll is checked
   * in production without saving a fake one. The trigger never sets it.
   */
  dry_run?: boolean;
}

/**
 * A supplier's open order settled its morning dispatch (20261122030000): it
 * left, it did not, or WhatsApp did not say. Ring who buys.
 */
interface SupplierOrderDispatchPayload {
  type: "SUPPLIER_ORDER_DISPATCH";
  table: "supplier_order_dispatches";
  record: { id?: string; tenant_id?: string };
  schema: "public";
}

/**
 * The database is not keeping up (20261204020000) and left a notice for an
 * administrator: ring that phone.
 */
interface DatabaseStrainPayload {
  type: "DATABASE_STRAIN";
  table: "erp_notifications";
  record: { id?: string; tenant_id?: string };
  schema: "public";
  /**
   * Builds the alert of any strain notice, also an old one, and answers with
   * it and its recipients without sending anything: how the path is checked
   * in production without ringing a phone. The database never sets it.
   */
  dry_run?: boolean;
}

/**
 * A problem report closed (20261205003000) and left a notice for the
 * reporter or the owner: ring that phone.
 */
interface ErpNoticePayload {
  type: "ERP_NOTICE";
  table: "erp_notifications";
  record: { id?: string; tenant_id?: string };
  schema: "public";
}

/** A task passed to a phone (20261222130000): ring that person's. */
interface PhoneHandoffPayload {
  type: "PHONE_HANDOFF";
  table: "phone_handoffs";
  record: { id?: string; tenant_id?: string };
  schema: "public";
}

/** The shop's computer waits for someone (20261231090000): ring their phone. */
interface ShopSignInPayload {
  type: "SHOP_SIGN_IN";
  table: "shop_sign_ins";
  record: { id?: string; tenant_id?: string };
  schema: "public";
}

/** A customer's transfer arrived (20261231420000): ask whoever charges. */
interface BankTransferPayload {
  type: "BANK_TRANSFER";
  table: "bank_notice_payments";
  record: { id?: string; tenant_id?: string };
  schema: "public";
}

/** Money moved (20261223500000): the widgets on the home screen look again. */
interface FinanceWidgetPayload {
  type: "FINANCE_WIDGET";
  table: "finance_widget_devices";
  record: { tenant_id?: string };
  schema: "public";
}

/** The signature for browsers is born here, once (20261226200000). */
interface WebPushIdentityPayload {
  type: "WEB_PUSH_IDENTITY";
  table: "web_push_identity";
  schema: "public";
}

/** A browser just turned its notices on (20261226220000): it gets one. */
interface WebPushConfirmPayload {
  type: "WEB_PUSH_CONFIRM";
  table: "web_push_devices";
  record: {
    user_id?: string;
    address?: string;
    p256dh?: string;
    auth?: string;
    origin?: string;
    at_all_hours?: boolean;
  };
  schema: "public";
}

/** Team messages that could not ring when written (20261231044000). */
interface TeamMessagesPayload {
  type: "TEAM_MESSAGES";
  table: "messages";
  record: TeamMessagesRecord;
  schema: "public";
}

interface TenantMemberRow {
  user_id?: string | null;
  auth_user_id?: string | null;
  name?: string | null;
}

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

function cleanText(value: unknown, fallback: string) {
  if (typeof value !== "string") return fallback;
  const clean = value.replaceAll(/[\r\n\t]+/g, " ").trim().slice(0, 120);
  return clean || fallback;
}

function metadataRecord(value: unknown): Record<string, unknown> {
  return value != null && typeof value === "object" && !Array.isArray(value)
    ? value as Record<string, unknown>
    : {};
}

async function resolveSenderName(params: {
  supabase: ReturnType<typeof createClient>;
  record: PushMessageRecord;
  conversation: PushConversation;
  activeStaffUserIds: Set<string>;
  customerNamesByUserId: Map<string, string>;
}) {
  const { supabase, record, conversation } = params;
  const metadata = metadataRecord(record.metadata);

  if (!record.sender_id) {
    return externalSenderName({
      provider: record.external_provider,
      metadata,
      conversationTitle: conversation.title,
    });
  }

  const customerName = customerNameOf(
    record.sender_id,
    conversation.type === "internal",
    params.customerNamesByUserId,
  );
  if (customerName) return cleanText(customerName, "Cliente");

  if (!params.activeStaffUserIds.has(record.sender_id)) return "Cliente";

  try {
    const { data: rawUserProfile } = await supabase
      .from("user_profiles")
      .select("employee_id")
      .eq("user_id", record.sender_id)
      .eq("tenant_id", conversation.tenant_id)
      .or("is_active.eq.true,is_active.is.null")
      .maybeSingle();
    const userProfile = rawUserProfile as
      | { employee_id?: string | null }
      | null;

    if (userProfile?.employee_id) {
      const { data: rawEmployee } = await supabase
        .from("employees")
        .select("first_name, last_name")
        .eq("id", userProfile.employee_id)
        .eq("tenant_id", conversation.tenant_id)
        .eq("status", "active")
        .maybeSingle();
      const employee = rawEmployee as {
        first_name?: string | null;
        last_name?: string | null;
      } | null;

      if (employee) {
        const fullName = `${employee.first_name ?? ""} ${
          employee.last_name ?? ""
        }`.trim();
        if (fullName) return cleanText(fullName, "Equipo Viñabike");
      }
    }
  } catch (error) {
    console.error("Sender display-name lookup failed", error);
  }

  return "Equipo Viñabike";
}

/** Google's key for Firebase, kept while it serves: it lasts an hour. */
const firebaseKey = keep(async () => {
  const serviceAccount = JSON.parse(
    Deno.env.get("FIREBASE_SERVICE_ACCOUNT") || "{}",
  );
  if (!serviceAccount.private_key) {
    throw new Error("FIREBASE_SERVICE_ACCOUNT secret is missing or invalid");
  }

  const client = new JWT({
    email: serviceAccount.client_email,
    key: serviceAccount.private_key,
    scopes: ["https://www.googleapis.com/auth/firebase.messaging"],
  });

  const result = await client.authorize();
  if (!result.access_token) {
    throw new Error("Firebase authorization returned no access token");
  }
  return {
    value: result.access_token,
    // Five minutes early: nothing leaves with a key about to end.
    until: (result.expiry_date ?? Date.now()) - 5 * 60 * 1000,
  };
});

console.log("Push Notification Function Initialized");

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const webhookSecret = Deno.env.get("PUSH_NOTIFICATION_WEBHOOK_SECRET");
  if (!pushWebhookAuthorized(req.headers, webhookSecret)) {
    return jsonResponse({ error: "Unauthorized" }, 401);
  }

  let payload:
    | NotificationPayload
    | ConversationReadPayload
    | TeamReadPayload
    | OnlineOrderPayload
    | CustomerQuotePayload
    | MailSummaryPayload
    | PayrollVoucherPayload
    | SupplierOrderDispatchPayload
    | DatabaseStrainPayload
    | ErpNoticePayload
    | PhoneHandoffPayload
    | ShopSignInPayload
    | BankTransferPayload
    | FinanceWidgetPayload
    | WebPushIdentityPayload
    | WebPushConfirmPayload
    | TeamMessagesPayload;
  try {
    payload = await req.json();
  } catch (_) {
    return jsonResponse({ error: "Invalid JSON body" }, 400);
  }

  if (payload.type === "READ" && payload.table === "conversations") {
    return await handleConversationRead(payload);
  }
  if (
    payload.type === "READ" && payload.table === "conversation_participants"
  ) {
    return await handleTeamRead(payload);
  }
  if (payload.type === "ONLINE_ORDER" && payload.table === "online_orders") {
    return await handleOnlineOrder(payload);
  }
  if (
    payload.type === "CUSTOMER_QUOTE" && payload.table === "customer_quotes"
  ) {
    return await handleCustomerQuote(payload);
  }
  if (payload.type === "MAIL_SUMMARY" && payload.table === "mail_messages") {
    return await handleMailSummary(payload);
  }
  if (
    payload.type === "PAYROLL_VOUCHER" && payload.table === "payroll_vouchers"
  ) {
    return await handlePayrollVoucher(payload);
  }
  if (
    payload.type === "SUPPLIER_ORDER_DISPATCH" &&
    payload.table === "supplier_order_dispatches"
  ) {
    return await handleSupplierOrderDispatch(payload);
  }
  if (
    payload.type === "DATABASE_STRAIN" && payload.table === "erp_notifications"
  ) {
    return await handleDatabaseStrain(payload);
  }
  if (payload.type === "ERP_NOTICE" && payload.table === "erp_notifications") {
    return await handleErpNotice(payload);
  }
  if (payload.type === "PHONE_HANDOFF" && payload.table === "phone_handoffs") {
    return await handlePhoneHandoff(payload);
  }
  if (payload.type === "SHOP_SIGN_IN" && payload.table === "shop_sign_ins") {
    return await handleShopSignIn(payload);
  }
  if (
    payload.type === "BANK_TRANSFER" && payload.table === "bank_notice_payments"
  ) {
    return await handleBankTransfer(payload);
  }
  if (
    payload.type === "FINANCE_WIDGET" &&
    payload.table === "finance_widget_devices"
  ) {
    return await handleFinanceWidget(payload);
  }
  if (
    payload.type === "WEB_PUSH_IDENTITY" &&
    payload.table === "web_push_identity"
  ) {
    return await handleWebPushIdentity();
  }
  if (
    payload.type === "WEB_PUSH_CONFIRM" &&
    payload.table === "web_push_devices"
  ) {
    return await handleWebPushConfirm(payload);
  }
  if (payload.type === "TEAM_MESSAGES" && payload.table === "messages") {
    return await handleTeamMessages(payload);
  }

  if (payload.type !== "INSERT" || payload.table !== "messages") {
    return jsonResponse({ message: "Ignored non-message insert" });
  }

  const record = payload.record;
  if (!record?.id || !record.conversation_id) {
    return jsonResponse({
      error: "Message id and conversation_id are required",
    }, 400);
  }
  if (isSilentMessagingRow(record)) {
    return jsonResponse({
      message: "Ignored silent messaging row",
      message_id: record.id,
    });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({
      error: "Supabase service configuration is incomplete",
    }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);

  // The parent conversation is the authoritative tenant boundary. Never fan
  // out using a tenant or participant list supplied by the webhook payload.
  const audience = await messageAudience(supabase, record);
  if (audience.is === "failed") {
    console.error(`Message ${audience.what} lookup failed`, audience.error);
    return jsonResponse({
      error: audience.what === "chat"
        ? "Could not resolve conversation scope"
        : "Could not resolve notification recipients",
    }, 500);
  }
  if (audience.is === "not_a_chat") {
    return jsonResponse({
      message: "Ignored invalid conversation scope",
      message_id: record.id,
    });
  }
  if (audience.is === "another_shop") {
    console.error("Rejected cross-tenant message webhook", {
      message_id: record.id,
      conversation_id: record.conversation_id,
    });
    return jsonResponse({
      message: "Ignored tenant mismatch",
      message_id: record.id,
    });
  }

  const recipientIds = resolveMessagingRecipientIds({
    record,
    conversation: audience.conversation,
    participants: audience.participants,
    activeStaffUserIds: audience.staffIds,
    activeCustomerUserIds: [...audience.customers.keys()],
  });
  if (recipientIds.length === 0) {
    return jsonResponse({
      message: "No eligible recipients",
      message_id: record.id,
    });
  }

  const ringing = ringForMessage(supabase, record, audience, recipientIds);
  // What a voice note says can take fifteen seconds. The database hangs up at
  // five, and sends no other notice until this one answers.
  return audience.conversation.type === "internal" && isVoiceNote(record)
    ? answerAndGoOn(ringing, { message_id: record.id })
    : await ringing;
});

/** Answers now and keeps working; how it went stays in the log. */
async function answerAndGoOn(
  work: Promise<Response>,
  ids: Record<string, string>,
): Promise<Response> {
  const runtime = (globalThis as {
    EdgeRuntime?: { waitUntil?: (work: Promise<unknown>) => void };
  }).EdgeRuntime;
  if (!runtime?.waitUntil) return await work;
  runtime.waitUntil(
    work
      .then(async (answer) =>
        console.log("After answering", answer.status, await answer.text())
      )
      .catch((error) => console.error("Failed after answering", error)),
  );
  return jsonResponse({ message: "Ringing once it is heard", ...ids }, 202);
}

/** Rings the devices of [recipientIds] with a message, as each one shows it. */
async function ringForMessage(
  supabase: ReturnType<typeof createClient>,
  record: PushMessageRecord,
  audience: Extract<MessageAudience, { is: "found" }>,
  recipientIds: string[],
): Promise<Response> {
  const { conversation } = audience;
  const betweenTeammates = conversation.type === "internal";
  const spoken = betweenTeammates && isVoiceNote(record);
  // What each one has unread is asked for together with their devices, except
  // for a voice note: that is read after it is heard.
  const unreadSoon = spoken
    ? null
    : unreadChat(supabase, record.id, recipientIds);
  let devices: NoticeDevice[];
  try {
    devices = betweenTeammates
      ? await teamMessageDevices(
        supabase,
        conversation.tenant_id,
        recipientIds,
      )
      : await noticeDevices(
        supabase,
        conversation.tenant_id,
        recipientIds,
        CHAT_ROUTE,
      );
  } catch (error) {
    console.error("Notice device lookup failed", error);
    return jsonResponse(
      { error: "Could not resolve notification devices" },
      500,
    );
  }
  const heard = new Set<string>();
  if (devices.length === 0) {
    if (betweenTeammates) {
      await tellWhoHeard(supabase, [record.id], recipientIds, heard);
    }
    return jsonResponse({
      message: "No device to ring now",
      message_id: record.id,
      recipient_count: recipientIds.length,
    });
  }
  getKeysReady(supabase, devices);

  let note = record;
  let last = record;
  let words: string | null = null;
  if (spoken) {
    words = await voiceNoteWords(
      (id) =>
        supabase.from("message_transcripts").select("state, text")
          .eq("message_id", id).maybeSingle(),
      record.id,
    );
    const after = await chatAfterListening(
      supabase,
      conversation.tenant_id,
      record,
    );
    ({ note, last } = after);
    recipientIds = recipientIds.filter((person) => !after.readBy.has(person));
    devices = devices.filter((device) => !after.readBy.has(device.user_id));
    if (devices.length === 0) {
      if (recipientIds.length > 0) {
        await tellWhoHeard(supabase, [record.id], recipientIds, heard);
      }
      return jsonResponse({
        message: "Read before it could ring",
        message_id: record.id,
      });
    }
  }
  const [unread, keys] = await Promise.all([
    unreadSoon ?? unreadChat(supabase, last.id, recipientIds),
    answerKeys(
      supabase,
      last.id,
      devices.filter(drawsChats).map((phone) => phone.user_id),
    ),
  ]);
  const senderName = writerOf(unread, record.id) ?? await resolveSenderName({
    supabase,
    record,
    conversation,
    activeStaffUserIds: new Set(audience.staffIds),
    customerNamesByUserId: new Map(
      [...audience.customers].flatMap(([userId, name]) =>
        name ? [[userId, name] as const] : []
      ),
    ),
  });
  const body = betweenTeammates
    ? withWhatItIsAbout(
      messagePushBody(
        words ? { ...note, type: "text", content: `🎤 ${words}` } : note,
        TEAM_MESSAGE_LENGTH,
      ),
      note.metadata,
    )
    : messagePushBody(record);
  const data = buildMessagingPushData(
    record,
    senderName,
    body,
    conversation.counterparty_type ?? null,
  );
  const route = betweenTeammates
    ? teamChatRoute(record.conversation_id)
    : `/chat?conversation=${record.conversation_id}`;
  const wordsFor = (userId: string) =>
    unreadWords(
      unread,
      userId,
      {
        id: record.id,
        created_at: record.created_at,
        title: senderName,
        body: betweenTeammates ? body : saidInNotice(record, false),
        who: senderName,
      },
      betweenTeammates,
    );

  const answer = await ringDevices(supabase, devices, {
    subject: "Message",
    ids: { message_id: record.id, conversation_id: record.conversation_id },
    recipients: recipientIds.length,
    title: senderName,
    body,
    toEach: (userId) => {
      const words = wordsFor(userId);
      return { title: words.title, body: unreadInOneText(words) };
    },
    route,
    tag: record.conversation_id,
    heard,
    app: (expires, phone) =>
      drawsChats(phone)
        ? chatNotice(
          buildChatNoticeData(
            last,
            wordsFor(phone.user_id),
            betweenTeammates
              ? route
              : `${route}&counterparty=${
                conversation.counterparty_type ?? "customer"
              }`,
            {
              counterpartyType: conversation.counterparty_type,
              key: keys.get(phone.user_id),
            },
          ),
          expires,
        )
        : chatAlert(record.conversation_id, senderName, body, data, expires),
  });
  if (betweenTeammates) {
    await tellWhoHeard(supabase, [record.id], recipientIds, heard);
  }
  return answer;
}

/**
 * For the app that draws its own (`ChatNotice.kt`): only what it says. High,
 * like a message with its alert: this one always shows something.
 */
function chatNotice(
  data: Record<string, string>,
  expires: ReturnType<typeof expiresIn>,
) {
  return { data, android: { priority: "high", ...expires.android } };
}

/** How the other apps show it: one alert per chat, in the chat channel. */
function chatAlert(
  conversationId: string,
  title: string,
  body: string,
  data: Record<string, string>,
  expires: ReturnType<typeof expiresIn>,
) {
  return {
    data,
    android: {
      priority: "high",
      ...expires.android,
      notification: {
        title,
        body,
        channel_id: "chat_messages",
        tag: conversationId,
      },
    },
    apns: {
      headers: expires.apns,
      payload: {
        aps: {
          contentAvailable: true,
          mutableContent: true,
          alert: { title, body },
          threadId: conversationId,
        },
      },
    },
  };
}

/** What waited rings once, together (20261231044000). */
async function handleTeamMessages(payload: TeamMessagesPayload) {
  const push = buildTeamMessagesPush(payload.record);
  if (!push) {
    return jsonResponse({ error: "Complete team messages are required" }, 400);
  }
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({
      error: "Supabase service configuration is incomplete",
    }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);
  let devices: NoticeDevice[];
  try {
    devices = await teamMessageDevices(supabase, push.tenantId, [push.userId]);
  } catch (error) {
    console.error("Team message device lookup failed", error);
    return jsonResponse({ error: "Could not resolve devices" }, 500);
  }
  if (devices.length === 0) {
    return jsonResponse({ message: "No device to ring now" });
  }
  const heard = new Set<string>();
  // The app that draws its own gets one per chat, like when they are written.
  const own = devices.filter(drawsChats);
  const chats = own.length > 0
    ? await waitedChats(supabase, push, payload.record.note ?? null)
    : [];
  const others = chats.length > 0
    ? devices.filter((device) => !drawsChats(device))
    : devices;
  const [answer] = await Promise.all([
    ...(others.length > 0
      ? [ringDevices(supabase, others, {
        subject: "Team messages",
        ids: { conversation_id: push.tag },
        title: push.title,
        body: push.body,
        route: push.route,
        tag: push.tag,
        heard,
        app: (expires) =>
          chatAlert(push.tag, push.title, push.body, push.data, expires),
      })]
      : []),
    ...chats.map((data) =>
      ringDevices(supabase, own, {
        subject: "Team messages",
        ids: { conversation_id: data.conversation_id },
        title: data.title,
        body: data.body,
        route: data.route,
        tag: data.conversation_id,
        heard,
        app: (expires) => chatNotice(data, expires),
      })
    ),
  ]);
  await tellWhoHeard(supabase, push.messageIds, [push.userId], heard);
  return answer;
}

/**
 * What waited, one notice per chat with everything unread in it. A question
 * that rings again says so ([note]) and rings even if the phone still shows it.
 */
async function waitedChats(
  supabase: ReturnType<typeof createClient>,
  push: TeamMessagesPush,
  note: string | null,
): Promise<Record<string, string>[]> {
  const { data, error } = await supabase
    .from("messages")
    .select(
      "id, conversation_id, tenant_id, sender_id, content, type, metadata, created_at, message_sequence",
    )
    .in("id", push.messageIds)
    .eq("tenant_id", push.tenantId)
    .order("message_sequence", { ascending: true });
  if (error) {
    console.error("Waiting messages lookup failed", error);
    return [];
  }
  const byChat = new Map<string, PushMessageRecord[]>();
  for (const message of (data ?? []) as PushMessageRecord[]) {
    const chat = byChat.get(message.conversation_id) ?? [];
    byChat.set(message.conversation_id, [...chat, message]);
  }
  return await Promise.all([...byChat].map(async ([chat, asked]) => {
    // What was written after a question goes too: the notice shows the chat.
    const { data: newest } = await supabase
      .from("messages")
      .select(
        "id, conversation_id, tenant_id, sender_id, content, type, metadata, created_at, message_sequence",
      )
      .eq("conversation_id", chat)
      .eq("tenant_id", push.tenantId)
      .neq("sender_id", push.userId)
      .order("message_sequence", { ascending: false })
      .limit(1)
      .maybeSingle();
    const last = (newest ?? asked[asked.length - 1]) as PushMessageRecord;
    const [unread, keys] = await Promise.all([
      unreadChat(supabase, last.id, [push.userId]),
      answerKeys(supabase, last.id, [push.userId]),
    ]);
    return waitedNotice(push, asked, last, unread, note, keys.get(push.userId));
  }));
}

/**
 * Rings [devices], the phones with the app through Firebase and the browsers
 * directly, and answers with how many got it. Neither waits for the other:
 * a Firebase failure does not silence a browser.
 */
async function ringDevices(
  supabase: ReturnType<typeof createClient>,
  devices: NoticeDevice[],
  notice: {
    subject: string;
    ids: Record<string, string>;
    recipients?: number;
    title: string;
    body: string;
    route: string;
    tag: string;
    /** What a browser says to each person, when it is not the same for all. */
    toEach?: (userId: string) => { title: string; body: string };
    urgency?: "high" | "normal";
    ttlSeconds?: number;
    /** Gets the owner of every device that took it. */
    heard?: Set<string>;
    /** The Firebase message for that phone, without its token. */
    app: (
      expires: ReturnType<typeof expiresIn>,
      phone: NoticeDevice,
    ) => Record<string, unknown>;
  },
) {
  const phones = devices.filter((device) => device.kind === "app");
  const [onPhones, onBrowsers] = await Promise.all([
    ringPhones(supabase, phones, notice),
    ringBrowsers(
      supabase,
      devices.filter((device) => device.kind === "browser"),
      {
        title: notice.title,
        body: notice.body,
        route: notice.route,
        tag: notice.tag,
        toEach: notice.toEach,
      },
      {
        urgency: notice.urgency ?? "high",
        ttlSeconds: notice.ttlSeconds,
        heard: notice.heard,
      },
    ),
  ]);
  if (onPhones == null && onBrowsers === 0) {
    return jsonResponse(
      { error: "Could not authorize Firebase delivery" },
      500,
    );
  }
  const delivered = (onPhones ?? 0) + onBrowsers;
  return jsonResponse({
    message: delivered === devices.length
      ? `${notice.subject} alert sent`
      : `${notice.subject} alert delivery incomplete`,
    ...notice.ids,
    ...(notice.recipients == null
      ? {}
      : { recipient_count: notice.recipients }),
    device_count: devices.length,
    delivered,
    failed: devices.length - delivered,
  }, delivered > 0 ? 200 : 502);
}

/** `null`: Firebase did not let us in. */
async function ringPhones(
  supabase: ReturnType<typeof createClient>,
  phones: NoticeDevice[],
  notice: {
    subject: string;
    ids: Record<string, string>;
    ttlSeconds?: number;
    heard?: Set<string>;
    app: (
      expires: ReturnType<typeof expiresIn>,
      phone: NoticeDevice,
    ) => Record<string, unknown>;
  },
): Promise<number | null> {
  if (phones.length === 0) return 0;
  let accessToken: string;
  try {
    accessToken = await firebaseKey.get();
  } catch (error) {
    console.error("Firebase authorization failed", error);
    return null;
  }
  const now = new Date();
  const rang = await Promise.all(phones.map(async (phone) => {
    try {
      const response = await sendFcmMessage(accessToken, {
        token: phone.address,
        ...notice.app(
          expiresIn(noticeSeconds(phone, now, notice.ttlSeconds ?? null), now),
          phone,
        ),
      });
      if (!response.ok) {
        console.error(`${notice.subject} alert delivery rejected`, {
          ...notice.ids,
          status: response.status,
        });
        await pruneIfUnregistered(supabase, response, {
          fcm_token: phone.address,
          user_id: phone.user_id,
        });
      } else {
        notice.heard?.add(phone.user_id);
      }
      return response.ok;
    } catch (error) {
      console.error(`${notice.subject} alert delivery failed`, error);
      return false;
    }
  }));
  return rang.filter(Boolean).length;
}

/**
 * The one notice that says the rest will arrive, and when. Opening it is the
 * proof that this browser rings: `/settings/avisos` notes it (20261231043000).
 */
async function handleWebPushConfirm(payload: WebPushConfirmPayload) {
  const { user_id, address, p256dh, auth, origin, at_all_hours } =
    payload.record ?? {};
  if (!user_id || !address || !p256dh || !auth || !origin) {
    return jsonResponse({ error: "A browser address is required" }, 400);
  }
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({
      error: "Supabase service configuration is incomplete",
    }, 500);
  }
  const rang = await ringBrowsers(
    createClient(supabaseUrl, serviceRoleKey),
    [{
      user_id,
      kind: "browser",
      address,
      p256dh,
      auth,
      origin,
      device_type: "web",
      device_name: null,
      device_key: null,
      updated_at: new Date().toISOString(),
      rings_until: null,
    }],
    {
      title: "Avisos activados",
      body: `Tocar para terminar · suenan ${
        at_all_hours ? "a toda hora" : "con el taller abierto"
      }`,
      route: "/settings/avisos?llego=1",
      tag: "avisos-activados",
    },
    { urgency: "high", ttlSeconds: 120 },
  );
  return jsonResponse({ message: "Browser told", delivered: rang });
}

/**
 * Creates the pair that signs what goes to a browser, if there is none. Its
 * private half goes straight to the vault and is never answered.
 */
async function handleWebPushIdentity() {
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({
      error: "Supabase service configuration is incomplete",
    }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);
  const { data: known, error: readError } = await supabase.rpc(
    "web_push_identity_v1",
  );
  if (readError) {
    console.error("Browser push identity lookup failed", readError);
    return jsonResponse({ error: "Could not read the identity" }, 500);
  }
  if (known) return jsonResponse({ message: "Identity already there" });
  const born = await newPushIdentity();
  const { error } = await supabase.rpc("web_push_identity_create_v1", {
    p_public_key: born.publicKey,
    p_private_key: born.privateKey,
  });
  if (error) {
    console.error("Browser push identity not saved", error);
    return jsonResponse({ error: "Could not save the identity" }, 500);
  }
  return jsonResponse({ message: "Identity created" });
}

async function sendFcmMessage(
  accessToken: string,
  message: Record<string, unknown>,
): Promise<Response> {
  const response = await postToFcm(accessToken, message);
  if (response.status !== 401) return response;
  // The kept key stopped serving before its time.
  firebaseKey.forget();
  return await postToFcm(await firebaseKey.get(), message);
}

async function postToFcm(
  accessToken: string,
  message: Record<string, unknown>,
) {
  return await fetch(
    `https://fcm.googleapis.com/v1/projects/${
      Deno.env.get("FIREBASE_PROJECT_ID")
    }/messages:send`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "Authorization": `Bearer ${accessToken}`,
      },
      body: JSON.stringify({ message }),
    },
  );
}

/**
 * Removes a device token FCM reports as no longer registered.
 *
 * El 2026-10-08 cada aviso iba a 68 dispositivos de 3 personas y llegaba a 4:
 * los otros eran instalaciones borradas o reinstaladas desde diciembre, que FCM
 * contesta con 404 `UNREGISTERED`. Nadie los quitaba. Sólo ese código borra:
 * cualquier otro error deja el token como estaba.
 */
async function pruneIfUnregistered(
  supabase: ReturnType<typeof createClient>,
  response: Response,
  tokenRow: { fcm_token: string; user_id: string },
) {
  if (response.status !== 404) {
    await response.body?.cancel();
    return;
  }
  let unregistered = false;
  try {
    const body = await response.json() as {
      error?: { details?: Array<{ errorCode?: string }> };
    };
    unregistered = (body.error?.details ?? []).some((detail) =>
      detail.errorCode === "UNREGISTERED"
    );
  } catch (_) {
    unregistered = false;
  }
  if (!unregistered) return;
  const { error } = await supabase
    .from("user_fcm_tokens")
    .delete()
    .eq("user_id", tokenRow.user_id)
    .eq("fcm_token", tokenRow.fcm_token);
  if (error) console.error("Unregistered token cleanup failed", error);
}

/**
 * Someone at Viñabike read a support conversation. Every staff device gets a
 * silent signal and drops that chat's notification, so a message read on the
 * desktop stops waiting on the phone (owner, 2026-10-08: «cuando se lee en
 * uno, que actualice eso automáticamente para todos, como lo hace WhatsApp»).
 * The conversation row read here, not the payload, decides the tenant.
 */
async function handleConversationRead(payload: ConversationReadPayload) {
  const conversationId = payload.record?.id;
  if (!conversationId) {
    return jsonResponse({ error: "Conversation id is required" }, 400);
  }
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({
      error: "Supabase service configuration is incomplete",
    }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);
  const { data: rawConversation, error: conversationError } = await supabase
    .from("conversations")
    .select("id, tenant_id, type, staff_last_read_message_sequence")
    .eq("id", conversationId)
    .maybeSingle();
  if (conversationError) {
    console.error("Read signal conversation lookup failed", conversationError);
    return jsonResponse({ error: "Could not resolve conversation scope" }, 500);
  }
  const conversation = rawConversation as {
    id: string;
    tenant_id: string | null;
    type: string;
    staff_last_read_message_sequence: number | null;
  } | null;
  if (!conversation?.tenant_id || conversation.type !== "support") {
    return jsonResponse({ message: "Ignored read outside support" });
  }
  if (
    payload.record?.tenant_id != null &&
    payload.record.tenant_id !== conversation.tenant_id
  ) {
    return jsonResponse({ message: "Ignored tenant mismatch" });
  }
  // The cursor this read reached, as the trigger saw it. The live cursor may
  // already be another read, which sends its own signal.
  const readThrough = Number(
    payload.record?.staff_last_read_message_sequence ??
      conversation.staff_last_read_message_sequence,
  );
  if (!Number.isFinite(readThrough)) {
    return jsonResponse({ message: "Ignored read without a cursor" });
  }

  const { data: staffRows, error: staffError } = await supabase
    .from("user_profiles")
    .select("user_id")
    .eq("tenant_id", conversation.tenant_id)
    .or("is_active.eq.true,is_active.is.null");
  if (staffError) {
    console.error("Read signal staff lookup failed", staffError);
    return jsonResponse({ error: "Could not resolve staff" }, 500);
  }
  const staffIds = ((staffRows ?? []) as TenantMemberRow[])
    .map((row) => row.user_id)
    .filter((userId): userId is string => Boolean(userId));
  if (staffIds.length === 0) {
    return jsonResponse({ message: "No staff to signal" });
  }

  // Something the customer side wrote after this read is unread again: its
  // alert must stay on every device. Staff replies are skipped in the query
  // and the rest is read in order, page by page: a fixed window could miss
  // the supplier's message behind a run of team rows.
  const staffSet = new Set(staffIds);
  const pageSize = 200;
  const maxRows = 2000;
  let stale = false;
  for (let from = 0; from < maxRows && !stale; from += pageSize) {
    const { data: laterRows, error: laterError } = await supabase
      .from("messages")
      .select("sender_id, message_direction, type, metadata")
      .eq("conversation_id", conversation.id)
      .eq("tenant_id", conversation.tenant_id)
      .gt("message_sequence", readThrough)
      .or("message_direction.is.null,message_direction.neq.outbound")
      .order("message_sequence", { ascending: true })
      .range(from, from + pageSize - 1);
    if (laterError) {
      console.error("Read signal later-message lookup failed", laterError);
      return jsonResponse({ error: "Could not resolve later messages" }, 500);
    }
    const rows = (laterRows ?? []) as PushMessageRecord[];
    stale = readSignalIsStale(rows, staffSet);
    if (rows.length < pageSize) break;
    // Too many rows to prove the chat is read: keep the alerts.
    if (from + pageSize >= maxRows) stale = true;
  }
  if (stale) {
    return jsonResponse({
      message: "Ignored read overtaken by an unread message",
      conversation_id: conversation.id,
    });
  }

  return await signalRead(supabase, staffIds, conversation.id, readThrough);
}

/**
 * Someone read a chat of the team on one device: their own phones drop it.
 * Between teammates each one reads for themselves, so nobody else is told.
 */
async function handleTeamRead(payload: TeamReadPayload) {
  const { conversation_id, user_id, last_read_message_sequence } =
    payload.record ?? {};
  const readThrough = Number(last_read_message_sequence);
  if (!conversation_id || !user_id || !(readThrough > 0)) {
    return jsonResponse({ error: "Who read what is required" }, 400);
  }
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({
      error: "Supabase service configuration is incomplete",
    }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);
  const { data: reader, error } = await supabase
    .from("conversation_participants")
    .select("user_id, conversation:conversations!inner(type)")
    .eq("conversation_id", conversation_id)
    .eq("user_id", user_id)
    .maybeSingle();
  if (error) {
    console.error("Team read lookup failed", error);
    return jsonResponse({ error: "Could not resolve the reader" }, 500);
  }
  const chat = (reader as { conversation?: { type?: string } } | null)
    ?.conversation;
  if (chat?.type !== "internal") {
    return jsonResponse({ message: "Ignored read outside the team" });
  }
  return await signalRead(supabase, [user_id], conversation_id, readThrough);
}

/** Tells the phones of [userIds] that a chat is read through [readThrough]. */
async function signalRead(
  supabase: ReturnType<typeof createClient>,
  userIds: string[],
  conversationId: string,
  readThrough: number,
) {
  const { data: tokenRows, error: tokenError } = await supabase
    .from("user_fcm_tokens")
    .select("fcm_token, user_id")
    .in("user_id", userIds)
    // Only installations that declare they understand the signal: a browser
    // must show something for every push, and the app published before
    // 2026-10-08 does not send device_type.
    .in("device_type", ["android", "ios"]);
  if (tokenError) {
    console.error("Read signal token lookup failed", tokenError);
    return jsonResponse({ error: "Could not resolve devices" }, 500);
  }
  const tokens = (tokenRows ?? []) as { fcm_token: string; user_id: string }[];
  if (tokens.length === 0) {
    return jsonResponse({ message: "No phones to tell" });
  }

  let accessToken: string;
  try {
    accessToken = await firebaseKey.get();
  } catch (error) {
    console.error("Firebase authorization failed", error);
    return jsonResponse(
      { error: "Could not authorize Firebase delivery" },
      500,
    );
  }

  const data = buildConversationReadPushData(conversationId, readThrough);
  const results = await Promise.all(tokens.map(async (tokenRow) => {
    try {
      const response = await sendFcmMessage(accessToken, {
        token: tokenRow.fcm_token,
        data,
        android: {
          // Normal, not high: FCM deprioritizes an app whose high-priority
          // messages show nothing, and that would delay real message alerts.
          priority: "normal",
          // A newer read of the same chat replaces a pending one.
          collapse_key: `read-${conversationId}`,
        },
        apns: {
          headers: { "apns-push-type": "background", "apns-priority": "5" },
          payload: { aps: { "content-available": 1 } },
        },
      });
      if (!response.ok) {
        await pruneIfUnregistered(supabase, response, tokenRow);
      }
      return response.ok;
    } catch (error) {
      console.error("Read signal delivery failed", error);
      return false;
    }
  }));
  const delivered = results.filter((result) => result).length;
  return jsonResponse({
    message: "Read signal sent",
    conversation_id: conversationId,
    device_count: tokens.length,
    delivered,
  });
}

/**
 * A web order needs the team: every staff device shows it, also with the app
 * closed (owner, 2026-10-09). The order row read here decides the tenant and
 * whether there is still something to do; the payload only says which order.
 */
async function handleOnlineOrder(payload: OnlineOrderPayload) {
  const orderId = payload.record?.id;
  if (!orderId) {
    return jsonResponse({ error: "Order id is required" }, 400);
  }
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({
      error: "Supabase service configuration is incomplete",
    }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);
  const { data: rawOrder, error: orderError } = await supabase
    .from("online_orders")
    .select(
      "id, tenant_id, order_number, customer_name, total, payment_method, payment_status, delivery_type, status",
    )
    .eq("id", orderId)
    .maybeSingle();
  if (orderError) {
    console.error("Online order lookup failed", orderError);
    return jsonResponse({ error: "Could not resolve order" }, 500);
  }
  const order = rawOrder as OnlineOrderPushRow | null;
  if (!order?.tenant_id) {
    return jsonResponse({ message: "Ignored unknown order" });
  }
  if (
    payload.record?.tenant_id != null &&
    payload.record.tenant_id !== order.tenant_id
  ) {
    return jsonResponse({ message: "Ignored tenant mismatch" });
  }
  const event = onlineOrderPushEvent(order);
  if (event == null || event !== payload.event) {
    return jsonResponse({
      message: "Ignored order with nothing to do",
      order_id: order.id,
    });
  }
  // An order accepted from a quote that waits for what comes on order
  // (20261103010000) is not ready to prepare yet.
  const { count: waitingLines, error: waitingError } = await supabase
    .from("online_order_items")
    .select("id", { count: "exact", head: true })
    .eq("order_id", order.id)
    .eq("tenant_id", order.tenant_id)
    .eq("fulfillment", "on_order")
    .is("arrived_at", null);
  if (waitingError) {
    console.error("Order alert waiting lookup failed", waitingError);
  }
  order.waiting_on_order = (waitingLines ?? 0) > 0;
  if (event === "awaiting_payment" && order.payment_method === "transfer") {
    const { data: waits, error: waitsError } = await supabase.rpc(
      "online_order_waits_for_stock_v1",
      { p_order_id: order.id },
    );
    if (waitsError) {
      console.error("Order alert stock lookup failed", waitsError);
    }
    order.waiting_stock = waits === true;
  }

  const push = buildOnlineOrderPush(order, event);
  return await deliverStaffAlert(supabase, order.tenant_id, push, {
    subject: "Order",
    ids: { order_id: order.id, event },
  });
}

/**
 * A new quote or the customer's changes (20261103020000): the team confirms
 * with the suppliers while the customer is still waiting.
 */
async function handleCustomerQuote(payload: CustomerQuotePayload) {
  const quoteId = payload.record?.id;
  if (!quoteId) {
    return jsonResponse({ error: "Quote id is required" }, 400);
  }
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({
      error: "Supabase service configuration is incomplete",
    }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);
  const { data: rawQuote, error: quoteError } = await supabase
    .from("customer_quotes")
    .select("id, tenant_id, quote_number, customer_name, status, source")
    .eq("id", quoteId)
    .maybeSingle();
  if (quoteError) {
    console.error("Quote lookup failed", quoteError);
    return jsonResponse({ error: "Could not resolve quote" }, 500);
  }
  const quote = rawQuote as CustomerQuotePushRow | null;
  if (!quote?.tenant_id) {
    return jsonResponse({ message: "Ignored unknown quote" });
  }
  if (
    payload.record?.tenant_id != null &&
    payload.record.tenant_id !== quote.tenant_id
  ) {
    return jsonResponse({ message: "Ignored tenant mismatch" });
  }
  const event = customerQuotePushEvent(quote, payload.event);
  if (event == null) {
    return jsonResponse({
      message: "Ignored quote with nothing to do",
      quote_id: quote.id,
    });
  }
  const { data: lines, error: linesError } = await supabase
    .from("customer_quote_lines")
    .select("quantity, unit_price_reference")
    .eq("quote_id", quote.id)
    .eq("tenant_id", quote.tenant_id);
  if (linesError) {
    console.error("Quote lines lookup failed", linesError);
  }
  const rows = (lines ?? []) as Array<{
    quantity?: number | null;
    unit_price_reference?: number | string | null;
  }>;
  const reference = rows.reduce(
    (sum, line) =>
      sum + Number(line.quantity ?? 0) * Number(line.unit_price_reference ?? 0),
    0,
  );
  const push = buildCustomerQuotePush(quote, event, {
    lines: rows.length,
    reference: event === "requested" ? reference : null,
  });
  return await deliverStaffAlert(supabase, quote.tenant_id, push, {
    subject: "Quote",
    ids: { quote_id: quote.id, event },
  });
}

/**
 * The morning summary of the mail (20261106290000). The database sends only
 * the tenant, once a day at 8:00 local time; the summary is read here again
 * with the service key, and with nothing to do no phone rings.
 */
async function handleMailSummary(payload: MailSummaryPayload) {
  const tenantId = payload.record?.tenant_id;
  if (!tenantId) {
    return jsonResponse({ error: "Tenant id is required" }, 400);
  }
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({
      error: "Supabase service configuration is incomplete",
    }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);
  const { data: summary, error: summaryError } = await supabase.rpc(
    "mail_morning_summary_internal",
    { p_tenant: tenantId },
  );
  if (summaryError) {
    console.error("Mail summary lookup failed", summaryError);
    return jsonResponse({ error: "Could not read the mail summary" }, 500);
  }
  const localDate = new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Santiago",
  }).format(new Date());
  const push = buildMailSummaryPush(
    (summary ?? {}) as MailMorningSummary,
    localDate,
  );
  if (push == null) {
    return jsonResponse({ message: "Ignored summary with nothing to do" });
  }
  return await deliverStaffAlert(supabase, tenantId, push, {
    subject: "Mail summary",
    ids: { tenant_id: tenantId },
    roles: MAIL_SUMMARY_ROLES,
    priority: "normal",
  });
}

/**
 * A payroll was just saved as a draft (20261121150000; owner, 2026-11-21:
 * «así yo puedo transferirles en ese momento»). The voucher read here decides
 * the tenant and whether it still waits to be paid; whoever saved it is not
 * told, and the alert names the people, not an amount (see
 * `payroll_voucher_push.ts`).
 */
async function handlePayrollVoucher(payload: PayrollVoucherPayload) {
  const voucherId = payload.record?.id;
  if (!voucherId) {
    return jsonResponse({ error: "Payroll voucher id is required" }, 400);
  }
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({
      error: "Supabase service configuration is incomplete",
    }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);
  const { data: rawVoucher, error: voucherError } = await supabase
    .from("payroll_vouchers")
    .select(
      "id, tenant_id, voucher_number, period_label, status, created_by, created_at",
    )
    .eq("id", voucherId)
    .maybeSingle();
  if (voucherError) {
    console.error("Payroll voucher lookup failed", voucherError);
    return jsonResponse({ error: "Could not resolve payroll" }, 500);
  }
  const voucher = rawVoucher as PayrollVoucherPushRow | null;
  if (!voucher?.tenant_id) {
    return jsonResponse({ message: "Ignored unknown payroll" });
  }
  if (
    payload.record?.tenant_id != null &&
    payload.record.tenant_id !== voucher.tenant_id
  ) {
    return jsonResponse({ message: "Ignored tenant mismatch" });
  }
  const dryRun = payload.dry_run === true;
  const wouldRing = payrollVoucherIsNew(voucher, new Date());
  if (!wouldRing && !(dryRun && voucher.status === "draft")) {
    return jsonResponse({
      message: "Ignored payroll with nothing to pay",
      voucher_id: voucher.id,
    });
  }

  const [linesResult, profilesResult] = await Promise.all([
    supabase
      .from("payroll_voucher_lines")
      .select("employee_name, payment_method, total_amount, is_included")
      .eq("voucher_id", voucher.id)
      .eq("tenant_id", voucher.tenant_id),
    supabase
      .from("user_profiles")
      .select("user_id, role, is_active, permissions, employee_id")
      .eq("tenant_id", voucher.tenant_id),
  ]);
  if (linesResult.error) {
    console.error("Payroll lines lookup failed", linesResult.error);
    return jsonResponse({ error: "Could not resolve payroll lines" }, 500);
  }
  if (profilesResult.error) {
    console.error("Payroll payers lookup failed", profilesResult.error);
    return jsonResponse({ error: "Could not resolve payroll payers" }, 500);
  }
  const people = payrollPeople(
    (linesResult.data ?? []) as PayrollVoucherPushLine[],
  );
  if (people.length === 0) {
    return jsonResponse({
      message: "Ignored payroll with nobody to pay",
      voucher_id: voucher.id,
    });
  }
  const profiles = (profilesResult.data ?? []) as Array<
    PayrollPayerProfile & { employee_id?: string | null }
  >;
  const payerIds = payrollPayerIds(profiles, voucher.created_by);
  if (payerIds.length === 0) {
    return jsonResponse({
      message: "No payroll payers to alert",
      voucher_id: voucher.id,
    });
  }

  let creatorName: string | null = null;
  const creatorEmployeeId = profiles.find((profile) =>
    profile.user_id != null && profile.user_id === voucher.created_by
  )?.employee_id;
  if (creatorEmployeeId) {
    const { data: rawEmployee, error: employeeError } = await supabase
      .from("employees")
      .select("first_name")
      .eq("id", creatorEmployeeId)
      .eq("tenant_id", voucher.tenant_id)
      .maybeSingle();
    if (employeeError) {
      console.error("Payroll author lookup failed", employeeError);
    }
    creatorName = (rawEmployee as { first_name?: string | null } | null)
      ?.first_name ?? null;
  }

  const push = buildPayrollVoucherPush(voucher, { people, creatorName });
  if (dryRun) {
    return jsonResponse({
      message: "Payroll alert dry run",
      voucher_id: voucher.id,
      would_ring: wouldRing,
      recipient_count: payerIds.length,
      title: push.title,
      body: push.body,
      route: push.route,
    });
  }
  return await deliverStaffAlert(supabase, voucher.tenant_id, push, {
    subject: "Payroll",
    ids: { voucher_id: voucher.id },
    recipientIds: payerIds,
  });
}

/**
 * The morning dispatch of a supplier's open order settled (20261122030000).
 * The dispatch row read here decides the tenant and whether it is news; the
 * words are those of its ERP notice, so the phone and the bell agree.
 */
async function handleSupplierOrderDispatch(
  payload: SupplierOrderDispatchPayload,
) {
  const dispatchId = payload.record?.id;
  if (!dispatchId) {
    return jsonResponse({ error: "Dispatch id is required" }, 400);
  }
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({
      error: "Supabase service configuration is incomplete",
    }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);
  const { data: rawDispatch, error: dispatchError } = await supabase
    .from("supplier_order_dispatches")
    .select("id, tenant_id, purchase_invoice_id, state, updated_at")
    .eq("id", dispatchId)
    .maybeSingle();
  if (dispatchError) {
    console.error("Supplier order dispatch lookup failed", dispatchError);
    return jsonResponse({ error: "Could not resolve dispatch" }, 500);
  }
  const dispatch = rawDispatch as SupplierOrderDispatchPushRow | null;
  if (!dispatch?.tenant_id) {
    return jsonResponse({ message: "Ignored unknown dispatch" });
  }
  if (
    payload.record?.tenant_id != null &&
    payload.record.tenant_id !== dispatch.tenant_id
  ) {
    return jsonResponse({ message: "Ignored tenant mismatch" });
  }
  if (!supplierOrderDispatchIsNews(dispatch, new Date())) {
    return jsonResponse({
      message: "Ignored dispatch that is not news",
      dispatch_id: dispatch.id,
    });
  }
  const { data: rawNotice, error: noticeError } = await supabase
    .from("erp_notifications")
    .select("title, body, route")
    .eq("tenant_id", dispatch.tenant_id)
    .eq("entity_type", "supplier_order_dispatch")
    .eq("entity_id", dispatch.id)
    .order("created_at", { ascending: false })
    .limit(1)
    .maybeSingle();
  if (noticeError) {
    console.error("Supplier order notice lookup failed", noticeError);
    return jsonResponse({ error: "Could not resolve notice" }, 500);
  }
  const push = buildSupplierOrderPush(
    dispatch,
    rawNotice as SupplierOrderNoticeRow | null,
  );
  if (push == null) {
    return jsonResponse({
      message: "Ignored dispatch without a notice",
      dispatch_id: dispatch.id,
    });
  }
  return await deliverStaffAlert(supabase, dispatch.tenant_id, push, {
    subject: "Supplier order",
    ids: { dispatch_id: dispatch.id },
    roles: SUPPLIER_ORDER_ALERT_ROLES,
  });
}

/**
 * The database left a notice that it is not keeping up: ring the
 * administrator it was written for. The notice is read again here, so a
 * request can only ring for a real one, of this kind and written just now.
 */
async function handleDatabaseStrain(payload: DatabaseStrainPayload) {
  const noticeId = payload.record?.id;
  if (!noticeId) {
    return jsonResponse({ error: "Notice id is required" }, 400);
  }
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({
      error: "Supabase service configuration is incomplete",
    }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);
  const { data: rawNotice, error: noticeError } = await supabase
    .from("erp_notifications")
    .select("id, tenant_id, type, title, body, recipient_user_id, created_at")
    .eq("id", noticeId)
    .maybeSingle();
  if (noticeError) {
    console.error("Database strain notice lookup failed", noticeError);
    return jsonResponse({ error: "Could not resolve notice" }, 500);
  }
  const notice = rawNotice as DatabaseStrainNoticeRow | null;
  if (!notice?.tenant_id) {
    return jsonResponse({ message: "Ignored unknown notice" });
  }
  if (
    payload.record?.tenant_id != null &&
    payload.record.tenant_id !== notice.tenant_id
  ) {
    return jsonResponse({ message: "Ignored tenant mismatch" });
  }
  const dryRun = payload.dry_run === true;
  const wouldRing = databaseStrainNoticeIsNews(notice, new Date());
  if (!wouldRing && !(dryRun && notice.type === "database_strain")) {
    return jsonResponse({
      message: "Ignored notice that is not news",
      notice_id: notice.id,
    });
  }
  const push = buildDatabaseStrainPush(notice);
  if (push == null) {
    return jsonResponse({
      message: "Ignored notice without a title",
      notice_id: notice.id,
    });
  }
  if (dryRun) {
    return jsonResponse({
      message: "Database strain alert dry run",
      notice_id: notice.id,
      would_ring: wouldRing,
      named_recipient: notice.recipient_user_id != null,
      title: push.title,
      body: push.body,
      route: push.route,
    });
  }
  return await deliverStaffAlert(supabase, notice.tenant_id, push, {
    subject: "Database",
    ids: { notice_id: notice.id },
    ...(notice.recipient_user_id
      ? { recipientIds: [notice.recipient_user_id] }
      : { roles: DATABASE_STRAIN_ALERT_ROLES }),
  });
}

async function handlePhoneHandoff(payload: PhoneHandoffPayload) {
  const id = payload.record?.id;
  if (!id) return jsonResponse({ error: "Handoff id is required" }, 400);
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({
      error: "Supabase service configuration is incomplete",
    }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);
  const { data, error } = await supabase
    .from("phone_handoffs")
    .select(
      "id, tenant_id, to_user, kind, bike_id, job_bike_id, state, created_at, customer:customers(name), link:phone_links(phone_key, opens, ended_at, in_browser)",
    )
    .eq("id", id)
    .maybeSingle();
  if (error) {
    console.error("Phone handoff lookup failed", error);
    return jsonResponse({ error: "Could not resolve handoff" }, 500);
  }
  const handoff = data as PhoneHandoffRow | null;
  const push = handoff ? buildPhoneHandoffPush(handoff, new Date()) : null;
  if (!handoff || !push) {
    return jsonResponse({ message: "Ignored handoff that is not news", id });
  }
  const rang = await deliverStaffAlert(supabase, handoff.tenant_id, push, {
    subject: "Phone handoff",
    ids: { handoff_id: handoff.id },
    recipientIds: [handoff.to_user],
    phonesOnly: true,
    deviceKey: push.deviceKey,
    dataOnly: push.opens,
    ttlSeconds: PHONE_HANDOFF_TTL_SECONDS,
  });
  // The computer says «Notificación enviada» only once a phone got it, and
  // offers the QR code when none did (20261222180000).
  const { delivered } = await rang.clone().json() as { delivered?: number };
  const { error: noteError } = await supabase.rpc("phone_handoff_rang_v1", {
    p_id: handoff.id,
    p_phones: delivered ?? 0,
  });
  if (noteError) console.error("Phone handoff delivery not noted", noteError);
  return rang;
}

/**
 * Someone stands at the shop's computer and asked to enter with their phone
 * (20261231090000). The database says whose phones and whether it still waits.
 * They asked for it themselves, so it rings with the shop closed too.
 */
async function handleShopSignIn(payload: ShopSignInPayload) {
  const id = payload.record?.id;
  if (!id) return jsonResponse({ error: "Sign-in id is required" }, 400);
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({
      error: "Supabase service configuration is incomplete",
    }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);
  const { data, error } = await supabase.rpc("shop_sign_in_push_v1", {
    p_id: id,
  });
  if (error) {
    console.error("Shop sign-in lookup failed", error);
    return jsonResponse({ error: "Could not resolve sign-in" }, 500);
  }
  const asked = data as ShopSignInRow | null;
  const push = buildShopSignInPush(asked);
  if (!asked || !push) {
    return jsonResponse({ message: "Ignored sign-in that is not news", id });
  }
  const phones = asked.devices.filter(isPhone);
  const rang = phones.length === 0
    ? jsonResponse({ message: "No phone to ring", delivered: 0 })
    : await ringDevices(supabase, phones, {
      subject: "Shop sign-in",
      ids: { sign_in_id: asked.id },
      title: push.title,
      body: push.body,
      route: push.route,
      tag: push.tag,
      urgency: "high",
      ttlSeconds: SHOP_SIGN_IN_TTL_SECONDS,
      app: (expires) => ({
        data: push.data,
        android: {
          priority: "high",
          collapse_key: push.tag,
          ...expires.android,
          notification: {
            title: push.title,
            body: push.body,
            channel_id: "chat_messages",
            tag: push.tag,
          },
        },
        apns: {
          headers: { "apns-collapse-id": push.tag, ...expires.apns },
          payload: {
            aps: {
              alert: { title: push.title, body: push.body },
              sound: "default",
              threadId: push.tag,
            },
          },
        },
      }),
    });
  // The computer says «Sonó en su teléfono» only once one got it, and points
  // at the QR code when none did.
  const { delivered } = await rang.clone().json() as { delivered?: number };
  const { error: noteError } = await supabase.rpc("shop_sign_in_rang_v1", {
    p_id: asked.id,
    p_phones: delivered ?? 0,
  });
  if (noteError) console.error("Shop sign-in delivery not noted", noteError);
  return rang;
}

/**
 * A bank told that a customer's transfer arrived (20261231420000). The database
 * says which sale it pays and who charges; nothing is written until one of them
 * presses «Confirmar». Each person's button has its own key, used once.
 */
async function handleBankTransfer(payload: BankTransferPayload) {
  const id = payload.record?.id;
  if (!id) return jsonResponse({ error: "Transfer id is required" }, 400);
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({
      error: "Supabase service configuration is incomplete",
    }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);
  const { data, error } = await supabase.rpc("bank_notice_push_v1", {
    p_notice_id: id,
  });
  if (error) {
    console.error("Bank transfer lookup failed", error);
    return jsonResponse({ error: "Could not resolve transfer" }, 500);
  }
  const row = data as BankTransferRow | null;
  const push = buildBankTransferPush(row);
  if (!row || !push) {
    return jsonResponse({ message: "Ignored transfer that is not news", id });
  }
  const people = row.people.map((person) => person.user_id);
  let devices: NoticeDevice[];
  try {
    devices = await noticeDevices(supabase, row.tenant_id, people);
  } catch (error) {
    console.error("Bank transfer device lookup failed", error);
    return jsonResponse({ error: "Could not resolve devices" }, 500);
  }
  // The same notice changed, or somebody answered it: only a phone that draws
  // its own can change it without ringing again.
  if (!row.sound) devices = devices.filter(hasButtons);
  const priority = row.sound ? "high" : "normal";
  const rang = await Promise.all(people.map(async (person) => {
    const theirs = devices.filter((device) => device.user_id === person);
    if (theirs.length === 0) return 0;
    let key = "";
    if (row.show === "confirm" && theirs.some(hasButtons)) {
      const made = await newButtonKey();
      const { data: kept, error: keyError } = await supabase.rpc(
        "bank_notice_key_v1",
        { p_notice_id: row.id, p_user_id: person, p_hash: made.hash },
      );
      // Without it the phone still shows «Revisar», which asks to sign in. The
      // answer is false when the notice changed while this was being sent: a
      // «Confirmar» with that key would only say that it no longer works.
      if (keyError) console.error("Bank transfer key not kept", keyError);
      else if (kept === true) key = made.key;
    }
    const answers = await Promise.all(
      [true, false].map(async (buttons) => {
        const some = theirs.filter((device) => hasButtons(device) === buttons);
        if (some.length === 0) return 0;
        const route = buttons || some.every((one) => one.kind === "browser")
          ? push.route
          : routeForOlderApps(row);
        const response = await ringDevices(supabase, some, {
          subject: "Bank transfer",
          ids: { notice_id: row.id },
          title: push.title,
          body: push.body,
          route,
          tag: push.tag,
          urgency: priority,
          ttlSeconds: BANK_TRANSFER_TTL_SECONDS,
          app: (expires) => ({
            data: buttons
              ? { ...push.data, ...(key ? { key } : {}) }
              : { ...push.data, route },
            android: {
              priority,
              collapse_key: push.tag,
              ...expires.android,
              ...(buttons ? {} : {
                notification: {
                  title: push.title,
                  body: push.body,
                  channel_id: "chat_messages",
                  tag: push.tag,
                },
              }),
            },
            apns: {
              headers: { "apns-collapse-id": push.tag, ...expires.apns },
              payload: {
                aps: {
                  alert: { title: push.title, body: push.body },
                  sound: "default",
                  threadId: push.tag,
                },
              },
            },
          }),
        });
        const { delivered } = await response.json() as { delivered?: number };
        return delivered ?? 0;
      }),
    );
    return answers.reduce((all, one) => all + one, 0);
  }));
  return jsonResponse({
    message: "Bank transfer alert sent",
    notice_id: row.id,
    step: push.data.step,
    people: people.length,
    delivered: rang.reduce((all, one) => all + one, 0),
  });
}

async function handleFinanceWidget(payload: FinanceWidgetPayload) {
  const tenantId = payload.record?.tenant_id;
  if (!tenantId) return jsonResponse({ error: "Tenant id is required" }, 400);
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({
      error: "Supabase service configuration is incomplete",
    }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);
  const seenSince = new Date(
    Date.now() - FINANCE_WIDGET_SEEN_DAYS * 24 * 60 * 60 * 1000,
  ).toISOString();
  const { data: rawDevices, error: deviceError } = await supabase
    .from("finance_widget_devices")
    .select("user_id, device_key")
    .eq("tenant_id", tenantId)
    .is("ended_at", null)
    .gt("seen_at", seenSince);
  if (deviceError) {
    console.error("Finance widget lookup failed", deviceError);
    return jsonResponse({ error: "Could not resolve widgets" }, 500);
  }
  const devices = (rawDevices ?? []) as FinanceWidgetDevice[];
  if (!devices.length) return jsonResponse({ message: "No widget is reading" });
  const { data: rawTokens, error: tokenError } = await supabase
    .from("user_fcm_tokens")
    .select("user_id, device_key, fcm_token")
    .in("user_id", [...new Set(devices.map((device) => device.user_id))])
    .eq("device_type", "android");
  if (tokenError) {
    console.error("Finance widget token lookup failed", tokenError);
    return jsonResponse({ error: "Could not resolve devices" }, 500);
  }
  const tokens = financeWidgetTokens(
    devices,
    (rawTokens ?? []) as FinanceWidgetToken[],
  );
  if (!tokens.length) return jsonResponse({ message: "No phone to tell" });
  let accessToken: string;
  try {
    accessToken = await firebaseKey.get();
  } catch (error) {
    console.error("Firebase authorization failed", error);
    return jsonResponse(
      { error: "Could not authorize Firebase delivery" },
      500,
    );
  }
  const results = await Promise.all(tokens.map(async (token) => {
    try {
      const response = await sendFcmMessage(
        accessToken,
        buildFinanceWidgetMessage(token.fcm_token),
      );
      if (!response.ok) await pruneIfUnregistered(supabase, response, token);
      return response.ok;
    } catch (error) {
      console.error("Finance widget delivery failed", error);
      return false;
    }
  }));
  return jsonResponse({
    message: "Finance widgets told",
    phones: tokens.length,
    delivered: results.filter(Boolean).length,
  });
}

async function handleErpNotice(payload: ErpNoticePayload) {
  const noticeId = payload.record?.id;
  if (!noticeId) {
    return jsonResponse({ error: "Notice id is required" }, 400);
  }
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceRoleKey) {
    return jsonResponse({
      error: "Supabase service configuration is incomplete",
    }, 500);
  }
  const supabase = createClient(supabaseUrl, serviceRoleKey);
  const { data: rawNotice, error: noticeError } = await supabase
    .from("erp_notifications")
    .select(
      "id, tenant_id, type, title, body, route, recipient_user_id, data, created_at, occurred_at",
    )
    .eq("id", noticeId)
    .maybeSingle();
  if (noticeError) {
    console.error("ERP notice lookup failed", noticeError);
    return jsonResponse({ error: "Could not resolve notice" }, 500);
  }
  const notice = rawNotice as CashCountedNoticeRow | null;
  if (!notice?.tenant_id) {
    return jsonResponse({ message: "Ignored unknown notice" });
  }
  if (
    payload.record?.tenant_id != null &&
    payload.record.tenant_id !== notice.tenant_id
  ) {
    return jsonResponse({ message: "Ignored tenant mismatch" });
  }
  // Claude se detuvo por plata (sin crédito o con el tope del mes): suena
  // sólo en el teléfono del dueño, con las palabras del aviso.
  if (notice.type === CLAUDE_STOPPED_NOTICE_TYPE) {
    if (!claudeStoppedNoticeIsNews(notice, new Date())) {
      return jsonResponse({
        message: "Ignored notice that is not news",
        notice_id: notice.id,
      });
    }
    const stopped = buildClaudeStoppedPush(notice);
    if (stopped == null || !notice.recipient_user_id) {
      return jsonResponse({
        message: "Ignored notice without a title or a recipient",
        notice_id: notice.id,
      });
    }
    return await deliverStaffAlert(supabase, notice.tenant_id, stopped, {
      subject: "Claude stopped",
      ids: { notice_id: notice.id },
      recipientIds: [notice.recipient_user_id],
    });
  }
  if (notice.type === DAY_CLOSED_NOTICE_TYPE) {
    const close = buildDayClosedPush(notice, new Date());
    if (close == null || !notice.recipient_user_id) {
      return jsonResponse({
        message: "Ignored day close that is not news",
        notice_id: notice.id,
      });
    }
    return await deliverStaffAlert(supabase, notice.tenant_id, close, {
      subject: "Day closed",
      ids: { notice_id: notice.id },
      recipientIds: [notice.recipient_user_id],
      priority: "normal",
    });
  }
  // A un proveedor le toca pedido y su carro está armado: suena a quien compra.
  if (notice.type === STOCK_ORDER_NOTICE_TYPE) {
    const order = buildStockOrderPush(notice, new Date());
    if (order == null) {
      return jsonResponse({
        message: "Ignored order that is not news",
        notice_id: notice.id,
      });
    }
    return await deliverStaffAlert(supabase, notice.tenant_id, order, {
      subject: "Purchase",
      ids: { notice_id: notice.id },
      priority: "normal",
    });
  }
  // Le dejaron cosas de «Hoy»: suena una vez y sólo a quien recibe.
  if (notice.type === TODAY_HANDOFF_NOTICE_TYPE) {
    const handoff = buildTodayHandoffPush(notice, new Date());
    if (handoff == null || !notice.recipient_user_id) {
      return jsonResponse({
        message: "Ignored handoff that is not news",
        notice_id: notice.id,
      });
    }
    return await deliverStaffAlert(supabase, notice.tenant_id, handoff, {
      subject: "Today handoff",
      ids: { notice_id: notice.id },
      recipientIds: [notice.recipient_user_id],
    });
  }
  // Abrieron su cuenta sin confirmarla, u otro teléfono puede entrar con ella.
  if (SHOP_ACCOUNT_NOTICE_TYPES.includes(notice.type ?? "")) {
    const account = buildShopAccountPush(notice, new Date());
    if (account == null || !notice.recipient_user_id) {
      return jsonResponse({
        message: "Ignored account notice that is not news",
        notice_id: notice.id,
      });
    }
    return await deliverStaffAlert(supabase, notice.tenant_id, account, {
      subject: "Shop account",
      ids: { notice_id: notice.id },
      recipientIds: [notice.recipient_user_id],
      phonesOnly: true,
    });
  }
  // El taller contó la caja: suena en el teléfono de quien manda.
  if (notice.type === CASH_COUNTED_NOTICE_TYPE) {
    const counted = cashCountedNoticeIsNews(notice, new Date())
      ? buildCashCountedPush(notice)
      : null;
    if (counted == null || !notice.recipient_user_id) {
      return jsonResponse({
        message: "Ignored count that is not news",
        notice_id: notice.id,
      });
    }
    return await deliverStaffAlert(supabase, notice.tenant_id, counted, {
      subject: "Cash count",
      ids: { notice_id: notice.id },
      recipientIds: [notice.recipient_user_id],
      priority: "normal",
    });
  }
  if (!problemReportNoticeIsNews(notice, new Date())) {
    return jsonResponse({
      message: "Ignored notice that is not news",
      notice_id: notice.id,
    });
  }
  const push = buildProblemReportPush(notice);
  if (push == null || !notice.recipient_user_id) {
    return jsonResponse({
      message: "Ignored notice without a title or a report",
      notice_id: notice.id,
    });
  }
  return await deliverStaffAlert(supabase, notice.tenant_id, push, {
    subject: "Report",
    ids: { notice_id: notice.id },
    recipientIds: [notice.recipient_user_id],
  });
}

/**
 * Rings every active staff member's devices with one alert (or only those of
 * [context.roles], or exactly [context.recipientIds] when the caller already
 * resolved them in the tenant). The same tag replaces an earlier alert of the
 * same record instead of stacking another.
 */
async function deliverStaffAlert(
  supabase: ReturnType<typeof createClient>,
  tenantId: string,
  push: OnlineOrderPush,
  context: {
    subject:
      | "Order"
      | "Quote"
      | "Mail summary"
      | "Payroll"
      | "Supplier order"
      | "Database"
      | "Report"
      | "Claude stopped"
      | "Cash count"
      | "Day closed"
      | "Purchase"
      | "Phone handoff"
      | "Shop account"
      | "Today handoff";
    ids: Record<string, string>;
    roles?: string[];
    recipientIds?: string[];
    /**
     * Only the phones in a pocket (`isPhone`). A computer already shows it.
     */
    phonesOnly?: boolean;
    /** Only this installation of the app, at its newest address (20261222200000). */
    deviceKey?: string | null;
    /** Android shows nothing by itself: the app does (PhoneHandoffReceiver.kt). */
    dataOnly?: boolean;
    /** Not delivered after this: whoever sent it is no longer waiting. */
    ttlSeconds?: number;
    priority?: "high" | "normal";
  },
) {
  let staffIds: string[];
  if (context.recipientIds != null) {
    staffIds = context.recipientIds;
  } else {
    let staffQuery = supabase
      .from("user_profiles")
      .select("user_id")
      .eq("tenant_id", tenantId)
      .or("is_active.eq.true,is_active.is.null");
    if (context.roles != null) {
      staffQuery = staffQuery.in("role", context.roles);
    }
    const { data: staffRows, error: staffError } = await staffQuery;
    if (staffError) {
      console.error(`${context.subject} alert staff lookup failed`, staffError);
      return jsonResponse({ error: "Could not resolve staff" }, 500);
    }
    staffIds = ((staffRows ?? []) as TenantMemberRow[])
      .map((row) => row.user_id)
      .filter((userId): userId is string => Boolean(userId));
  }
  if (staffIds.length === 0) {
    return jsonResponse({ message: "No staff to alert" });
  }

  let devices: NoticeDevice[];
  try {
    devices = await noticeDevices(
      supabase,
      tenantId,
      staffIds,
      // Someone named by the notice gets it whatever it opens, like the bell.
      context.recipientIds == null ? push.route : null,
    );
  } catch (error) {
    console.error(`${context.subject} alert device lookup failed`, error);
    return jsonResponse({ error: "Could not resolve devices" }, 500);
  }
  if (context.phonesOnly) {
    devices = devices.filter(isPhone);
  }
  if (context.deviceKey) {
    devices = devices
      .filter((device) => device.device_key === context.deviceKey)
      .sort((a, b) => Date.parse(b.updated_at) - Date.parse(a.updated_at))
      .slice(0, 1);
  }
  if (devices.length === 0) {
    return jsonResponse({ message: "No staff device to ring now" });
  }

  return await ringDevices(supabase, devices, {
    subject: context.subject,
    ids: context.ids,
    title: push.title,
    body: push.body,
    route: push.route,
    tag: push.tag,
    urgency: context.priority ?? "high",
    ttlSeconds: context.ttlSeconds,
    // A record has one alert at a time (a transfer order never gets the paid
    // one and Mercado Pago never the transfer one; a quote replaces its own),
    // so a repeated request for it replaces the shown alert: same tag on
    // Android and in a browser, and the same collapse id on iOS.
    app: (expires) => ({
      data: push.data,
      android: {
        // A morning summary can wait for the phone to wake; an order or a
        // quote cannot.
        priority: context.priority ?? "high",
        collapse_key: push.tag,
        ...expires.android,
        ...(context.dataOnly ? {} : {
          notification: {
            title: push.title,
            body: push.body,
            // The app's loud channel; an unknown one would land silent.
            channel_id: "chat_messages",
            tag: push.tag,
          },
        }),
      },
      apns: {
        headers: { "apns-collapse-id": push.tag, ...expires.apns },
        payload: {
          aps: {
            alert: { title: push.title, body: push.body },
            sound: "default",
            threadId: push.tag,
          },
        },
      },
    }),
  });
}

/** Asks for what [devices] need while the notice is being written. */
function getKeysReady(
  supabase: ReturnType<typeof createClient>,
  devices: NoticeDevice[],
) {
  const needs = new Set(devices.map((device) => device.kind));
  // Whoever rings them says what went wrong.
  if (needs.has("app")) firebaseKey.get().catch(() => {});
  if (needs.has("browser")) pushIdentity(supabase).catch(() => {});
}
