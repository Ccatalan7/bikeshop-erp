// What happens to a payment Mercado Pago confirmed and that belongs to an
// order: the observation is recorded durably, then processed into the sale,
// then its voucher (when Mercado Pago published one) is kept. The webhook and
// the settlement of an unpaid order (`mercadopago_order_settlement.ts`) both
// go through here, so a payment found by asking Mercado Pago is handled
// exactly like one Mercado Pago announced (2026-12-01).
import { buildMercadoPagoPaymentEvidence } from "./mercadopago_payment_evidence.ts";
import { mercadoPagoOrderPaidAmount } from "./mercadopago_paid_amount.ts";
import { recordMercadoPagoPaymentVoucherIfAvailable } from "./mercadopago_payment_voucher.ts";

type RpcResult = { data: any; error: { message: string } | null };

export type MercadoPagoPaymentRpcClient = {
  rpc(name: string, args: Record<string, unknown>): PromiseLike<RpcResult>;
};

export type AppliedMercadoPagoPayment = {
  eventResult: any;
  processingResult: any;
  paymentVoucher: unknown;
};

export async function applyMercadoPagoPayment(
  supabase: MercadoPagoPaymentRpcClient,
  params: {
    // The payment as Mercado Pago returned it, its identity already checked
    // against the order (`paymentOrderIdentity`).
    payment: Record<string, any>;
    paymentId: string;
    orderId: string;
    tenantId: string;
  },
): Promise<AppliedMercadoPagoPayment> {
  const { payment, paymentId, orderId, tenantId } = params;
  const amount = mercadoPagoOrderPaidAmount(payment);
  const currency = String(payment.currency_id ?? "");
  if (!Number.isFinite(amount)) throw new Error("Payment amount is invalid");

  const { data: eventResult, error: eventError } = await supabase.rpc(
    "record_mercadopago_payment_observation",
    {
      p_order_id: orderId,
      p_tenant_id: tenantId,
      p_payment_id: paymentId,
      p_provider_status: payment.status,
      p_amount: amount,
      p_currency: currency,
      p_paid_at: payment.date_approved ?? null,
      p_provider_payload: buildMercadoPagoPaymentEvidence(payment),
    },
  );
  if (eventError) {
    throw new Error(`Failed to record payment observation: ${eventError.message}`);
  }

  const paymentEventId = eventResult?.event_id;
  if (paymentEventId == null) {
    throw new Error("Payment observation returned no durable event identifier");
  }

  const { data: processingResult, error: processingError } = await supabase.rpc(
    "process_mercadopago_payment_observation",
    { p_payment_event_id: paymentEventId },
  );
  if (processingError) {
    throw new Error(
      `Failed to process durable payment observation: ${processingError.message}`,
    );
  }

  const paymentVoucher = await recordMercadoPagoPaymentVoucherIfAvailable({
    supabase: supabase as any,
    payment,
    tenantId,
    orderId,
    eventResult,
    processingResult,
  });

  return { eventResult, processingResult, paymentVoucher };
}
