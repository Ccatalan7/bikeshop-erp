# Purchase Receiving, Returns, and Credit Notes Standard

**Status:** Implemented; Viñabike corrections, cash settlement, and gradual professional purchase receiving enforced
**Rule:** Payment, physical custody, supplier/customer settlement, tax document, and stock disposition are separate events connected by one trace.

## Current Rollout State

- Current clients use the immutable receipt command and can record partial or full accepted quantities independently of payment status.
- During the temporary rollout bridge, an old client may still use the legacy full-receipt status route only for an invoice with no professional receipt evidence.
- The repository now includes guided receipt, supplier-return, customer-return/disposition, and sales/purchase credit-note workspaces.
- The database documents and commands are installed and enforced for Viñabike. Any professional receipt permanently assigns receipt ownership for that invoice to the command; a later old-client status write is rejected atomically.

The legacy status toggle is temporary N/N-1 compatibility, not a concurrent stock owner. Its use is recorded append-only and will be retired after the reviewed observation window.

## Document Ownership

| Document | Owns | Must not own |
|---|---|---|
| Purchase invoice | Supplier charge, AP, recoverable tax | Physical quantity received |
| Purchase payment | Cash/bank settlement, invoice balance | Inventory movement |
| Goods receipt | Accepted physical quantity and receipt evidence | Supplier credit or payment |
| Supplier return | Quantity physically returned to supplier | Credit unless a credit note is posted |
| Purchase credit note | Supplier financial/tax correction | Stock unless linked disposition requires it |
| Sales return | Customer-returned physical quantity/disposition | Revenue correction by itself |
| Sales credit note | Revenue/AR/tax correction | Automatic restock without inspected return |
| Inventory loss | Owned stock written off after verified loss/damage | Supplier short-shipment correction |

Sales credit notes are available only after the invoice is posted
(`confirmed`, `paid`, or `overdue`). A merely sent invoice owns neither the
inventory exit nor the accounting posting and cannot receive a credit note.
For Viñabike's in-store consumer workflow, physical customer returns require a
`paid` invoice because payment and bicycle delivery happen together. Confirmed
but undelivered work can be financially corrected without recording a return.

## Goods Receipt Command

One tenant-scoped, idempotent database command must:

1. Lock the purchase invoice and affected products in deterministic order.
2. Resolve stable invoice line identities and the remaining receivable quantity.
3. Reject negative, duplicate, excessive, service, non-stock, or cross-tenant quantities unless an explicit approved variance path applies.
4. Insert an immutable receipt header and receipt lines containing expected, previously received, accepted, rejected/damaged, and remaining quantities.
5. Increase both stock columns only for accepted stock-tracked quantities.
6. Append exact before/after stock movements connected to the receipt operation and invoice line.
7. Record inspection/discrepancy checkpoints and finish only after invariants pass.
8. Derive invoice fulfilment state from receipts; never infer a receipt merely from payment status.

Multiple partial receipts are allowed. Retrying the same idempotency key returns the original receipt without additional stock.

## Receiving UI

The purchase invoice action becomes `Recibir productos` and opens a guided workspace:

- header: supplier, invoice, warehouse/location, receipt date, delivery reference;
- per line: expected, previously received, default `recibir ahora`, accepted, damaged/rejected, remaining;
- default `recibir ahora` is the remaining expected quantity;
- clear totals and warnings before confirmation;
- explicit discrepancy reason and evidence notes/attachments;
- review step showing exact stock and accounting effects;
- success screen linking the receipt, trace, remaining items, and next resolution actions.

The user can save a partial receipt without pretending the invoice was fully received.

## Discrepancy Resolution

- **Missing/not delivered:** keep as open supplier claim or backorder; no stock and no inventory-loss journal.
- **Damaged/rejected before acceptance:** quarantine or reject; no available stock until accepted.
- **Owned stock subsequently lost/damaged:** traced inventory-loss adjustment and approved balanced journal.
- **Return to supplier:** append a supplier-return document and linked stock reversal for the quantity actually shipped back.
- **Supplier financial correction:** post a purchase credit note referencing the original invoice and affected lines.
- **Over-delivery:** hold as unmatched receipt pending explicit acceptance/invoice correction; never silently increase the invoiced quantity.

## Credit Notes

Sales and purchase credit notes require:

- immutable header/line identifiers, tenant, actor, original document reference, reason, issue date, tax treatment, status, and operation ID;
- draft → approved → posted → voided/reversed lifecycle;
- partial quantities/amounts with cumulative limits against the original document;
- original account/tax context, balanced journals, and append-only reversal evidence;
- an explicit physical-disposition link when stock is affected;
- separate internal and official-DTE states.

These documents currently support internal Viñabike business control; the ERP
is not connected to SII and must not claim official DTE issuance. Original
document references, correction reasons, and separate internal/official states
remain structured so a future certified integration can be added without
redesigning the inventory or accounting controls.

## Cash Settlement Of Credit Balances

- A posted credit note creates a customer or supplier credit balance; it does not prove that cash moved.
- `sales_customer_refunds` and `purchase_supplier_refunds` record only money staff already verified externally.
- Every refund requires a whole-CLP amount, effective date, active cash/bank method, external reference, reason, actor, and idempotency key.
- Original payment rows and gross paid totals remain intact. Separate refunded totals reduce the credit balance without rewriting history.
- Customer refunds debit AR and credit the selected cash/bank account. Supplier refunds debit cash/bank and credit AP.
- Refunds own zero stock movements. Voids append linked balanced reversal journals and restore the credit balance.
- A credit note cannot be voided while it has a posted refund. Internal UI copy explicitly states that the ERP records but does not execute the bank movement.

## Required Tests Before Activation

- full, partial, repeated, concurrent, backdated, and multi-receipt cases;
- missing, damaged, rejected, over-delivered, service/non-stock, set/component, and cross-tenant lines;
- retry after timeout and duplicate employee submission;
- supplier return with and without later credit note;
- sales return with restock, quarantine, loss, and no-return financial credit;
- full/partial sales and purchase credit notes, cumulative over-credit rejection, void/reversal, and payment-balance effects;
- exact stock chain, dual-column equality, balanced journals, trace completeness, and N/N-1/N-2 client compatibility.

## Rollout

1. Add schema and read-only views with no writer activation.
2. Run production-shaped pgTAP and UI tests.
3. Deploy the idempotent receipt command behind a tenant feature flag.
4. Shadow-compare derived receipt totals without moving stock.
5. Activate the guided UI for one tenant after preflight.
6. Remove direct receipt status writes only after the command is stable and old-client compatibility is handled.
7. Under gradual `enforce`, record each old-client status-to-received transition in append-only compatibility evidence and allow it only for an untouched invoice.
8. Retire the bridge after 7-14 operating days with every workstation updated and no unexplained compatibility event.

## Deployed Implementation

- `purchase_receipts`, receipt lines, and receipt-to-movement mappings preserve one commercial line while recording every physical product/component movement.
- `purchase_supplier_returns`, return lines, and return-to-receipt movement mappings preserve the physical return independently from financial settlement.
- Receipt and supplier-return voids append exact linked reversals; they never delete evidence.
- A receipt cannot be voided while it has a posted downstream supplier return or an effective discrepancy resolution.
- **2026-12-29 (`20261231203000`), a void takes out everything the receipt brought in**, even if part was already sold: the product goes below zero and says so (`below_zero`), and receiving it again restores it. It used to refuse, and a part sells the day it arrives, so almost no receipt could be voided. It comes out of where it is today (`purchase_receipt_goods_internal`): the surviving record of a merge, the pieces of a product later converted into a set. Units reserved for a web order or a job are still protected.
- **A voided receipt does not move the average cost** (`product_cost_replay_v1`): its units pass through the warehouse as if they had never entered, and leave at what they cost, whatever the dates. Before, voiding a purchase dearer than the average after selling part of it left the warehouse and account 1105 apart, and the nightly settlement did not close it.
- **The purchase steps back last.** A posted purchase (`confirmed`, `received`, `paid`) with a posted receipt, credit note or payment cannot go to `draft`, `sent` or `cancelled` (`purchase_step_back_guard`, hints `purchase_receipt_still_posted`, `purchase_credit_note_still_posted` and `purchase_payment_still_posted`): its entry was deleted while its goods stayed in stock, or its payment kept settling a debt that was no longer there. The app asks what is inside (`purchase_goods_inside_v1`) and takes it out and steps back in one operation (`purchase_step_back_v1`): everything or nothing, and only the receipts and payments the person saw (hint `purchase_goods_changed`). Receiving it again proposes the day it really arrived: with that date nothing else changes its cost; dated today, what was sold in between keeps the cost of the rest.
- **An undone payment leaves everything in its place** (`purchase_payment_undone`, a trigger on `purchase_payments`, so it covers every screen and every installed version; `20261231204000`). One that had been corrected is voided with its history (`deleted_at`, `deleted_by`, `purchase_payment_edit_events`) instead of deleted: the history held it and the database answered an error. Every reader skips `deleted_at`. The bank movement that explained it returns as a question. An old payment written twice, with the double already reversed, counts its one live entry. Money transferred before the purchase existed (`supplier_advances`) stays in favor and is applied again when the purchase is confirmed. The payment behind money the supplier already gave back is not undone (`20261231205000`, hint `purchase_payment_already_refunded`): the refund is voided first.
- **The payment of a sale follows the same rules** (`sales_payment_undone`, a trigger on `sales_payments`; `20261231205000`). One that had been corrected is voided with its history (`sales_payment_edit_events`), and a draft with a voided payment inside is left `cancelled` instead of deleted (`sale_keeps_its_history`). A person who steps back a sale with a live payment is told to undo it first (hint `sales_payment_still_posted`). Two are not undone from the sale and say where they are corrected: the one of a paid web order (hint `sales_payment_of_online_order`) and the one behind money already given back to the customer (hint `sales_payment_already_refunded`). `company_settings.sales_payment_undo_guard` = `off` or `shadow` lets those two through without publishing, except the transfer an order points at (`manual_payment_id`), which its foreign key holds anyway. Both sides look at the refunds with the bank and the document already locked, in that order: two payments undone at once, or a refund posted meanwhile, wait their turn.
- **What a sale owes is its total less its credit notes, minus what was paid and not given back.** `recalculate_sales_invoice_settlement` had it right, but the last trigger to write the row (`normalize_sales_invoice_clp_amounts`) replaced it with total minus paid, and the payment trace (`complete_invoice_payment_trace`) demanded that same figure: undoing the payment of a sale with a credit note left it owing the whole. Both use the same formula since `20261231205000`, as purchases already did. A new writer of `balance` uses it too.
- A draft that had a voided payment is not deleted either: it is left `cancelled`, with that history (`purchase_keeps_its_history`).
- `company_settings.purchase_step_back_guard` = `off` or `shadow` turns off the guard and its window without publishing; it also rests where the receipt or credit-note commands are not `enforce`, because nothing could be voided there. Every step back stays in `inventory_accounting_operations` with its old and new status: what it would have stopped is read there.
- The guided receipt screen is connected from invoice detail and list actions and calls the receipt command in `enforce`; disabled, shadow, and older pre-schema backends retain the compatible legacy behavior.
- The supplier-return workspace selects an original posted receipt, shows only stock-backed unreturned quantities, records the physical return separately from financial credit, shows immutable history, and voids through linked stock restoration.
- Compatibility guards allow an old-client receipt under gradual enforcement only for an invoice without professional receipt evidence and block mixed ownership atomically thereafter.
- Physical returns own the inventory-value/COGS posting. Linked credit notes own AP/AR, revenue/purchase, and tax settlement and therefore do not duplicate inventory effects.
- Customer quarantine is a valued held-inventory state. Release reclassifies it to available inventory; scrap reclassifies it to verified inventory loss. Both actions and voids remain linked and append-only.
- Production installation and controlled activation preserved all business counts and left zero stock-column drift, zero posting-ledger continuity breaks, zero current-ledger drift, and zero unbalanced journals. Existing negative stock and legacy evidence were not changed; activation created no business documents.
- The clean canonical database suite passes 704 assertions across 38 files; all 185 Flutter tests and the ERP release web build pass. Receipt, supplier/customer return, quarantine resolution, credit-note, and cash-refund create/void traces record the full ordered checkpoint contract. Viñabike activation passed rollback-only route/mixed-ownership and eight-operation professional-correction smokes plus exact before/after production checks.

## Primary Tax References

- SII: https://www.sii.cl/factura_electronica/factura_sii/guias_ayuda/nota_credito_corrige_monto_fe.htm
- SII: https://www.sii.cl/factura_electronica/factura_sii/guias_ayuda/nota_credito_anular_fe.htm
