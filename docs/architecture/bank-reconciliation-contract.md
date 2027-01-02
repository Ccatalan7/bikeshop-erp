# Intelligent Bank Reconciliation Contract

**Owner:** Accounting  
**Canonical route:** `/accounting/bank-reconciliation`  
**Effective:** 2026-08-14

**Production foundation:** migrations `20260814130000`, `20260814131000`,
`20260814132000` and `20260814133000` were applied and read back on 2026-08-14
from exact SHA-256 values
`d27267272a94a0b17b91b316e492d430adf92a9e3e367d88fe037da62bf7b659`,
`184ebbe57f8d661a8bc67dfa0377c485904607cd2b6cf2a320f3acbff857c46f`,
`3303d0e46e59a30d34001cf1cbfc9e84d7795f3055414ce862db16fc7e5434cb`
and `c1be6f1313bf6f572a413f75f203839b69e32be579d2900db6a3ec132b7e8022`.
The final read-back found the authenticated action RPC with anon denied, the
sealed target projection, all five decision-lineage columns and zero applied
action operations. It also projected production expense `GTO-00136` as the
17/07 NIC Chile debit for CLP 19,980, proving the legacy-paid-expense seam
without creating or changing a business row.

**Matching v2 (2026-09-18):** migration `20260918150000` adds
`get_bank_reconciliation_candidates_v2`; the client moved to it, a global
assignment, acquirer calibration and suggestions for unregistered rows. On the
owner's real June–September 2026 statements (229 movements) v1 preselected 2;
v2 preselects 125, offers a one-tap suggestion for 15 more and ties 5 transfers
to salaries Nómina still owes. v1 stays deployed, unchanged, for older builds.
What starts selected is no longer the ranking's: see «The bank reconciles
itself».

## Product boundary

The operator imports a bank statement to resolve what each bank debit or credit
means. The workspace is bank-row-first: every movement remains visible,
proposed links are editable, and unresolved rows may remain pending. A row can
link an existing ERP operation, create and pay a real expense, post a balanced
classification entry, or be explicitly excluded with a reason. The whole
statement never has to be resolved in one session.

The decision is not a cosmetic label. `create_expense` creates a posted expense
with its cost line and canonical bank payment; `post_journal` creates one
balanced posted entry; and `associate_existing` only preserves evidence against
the authoritative operation, without posting it again. `dismiss` creates no
accounting and never makes the import look fully reconciled. All writes for one
review are tenant-scoped, idempotent, revision-checked and atomic.

**The expense knows its supplier (2026-12-18, `20261218192000`).** The expense a
row or a split part creates is tied to the tenant's one supplier whose name,
trade name or legal name is the counterparty's name (case, accents and spaces
aside). Two suppliers with that name, a worker (a salary account of a worker or
a worker's name: some workers also have a supplier record, and their salaries,
bonuses and reimbursements arrive with their name) or a name nobody has leave
it unlinked, as before. A part whose supplier was chosen keeps it. Each link
records why in `expense_supplier_links`. The statement carries no RUT, and an
alias nobody confirmed as identity is not enough.

Linking a posted expense to its supplier does not touch the books: when the
only change is the supplier (from none to one), the accrual entry stays as it
was — same id, number, lines and amounts — and the trace accepts it; the lines
of the expense's entry and of its payments' entries gain the supplier
counterparty together, so the supplier's payable never shows a debt already
paid. Before that, any update rebuilt the entry with a new number.

The source file and full OCR text stay in memory. Persistence is limited to a
file hash, an optional hashed account identity, parser metadata, structured
movements, source coordinates, decisions and allocations.

## Date semantics

`booking_date` is the date printed by Banco de Chile. It is accounting
evidence, not proof of the moment a purchase, transfer or sale happened.
`operation_date` is a separate optional field and is never fabricated when the
statement does not provide it. The matcher uses a bounded date distance to
rank candidates rather than demanding equality.

The owner's reality the windows are built for (2026-09-18): salaries go out
the Monday or Tuesday after the payroll week and sometimes days later, and the
bank's date can trail the real transfer (a Saturday transfer books on Monday).
Every window is therefore two-sided and generous where the party is known:

- a salary Nómina still owes: from its week's operational close (Saturday for
  a Sunday close, `payable_from` in the catalog) to 35 days after the week;
  a transfer up to three days before the end is still recognised, and said
  to be an advance, because Nómina refuses earlier money as that week's
  salary;
- a payment Nómina or another module already registered: 5 days either side,
  12 with a strong name, 40 for a person or recurring payee, and any distance
  when Nómina tied the transfer to it;
- acquirer deposits: banking days after the sale, one day either side of the
  delay the statement proves.

A salary paid from here is dated on the statement's date, never the guessed
real one: the bank account in the ERP then matches the statement line by line,
and a booking date is never earlier than the transfer, so it cannot turn a
salary into an advance.

Banco de Chile's public Banconexión account-statement guide presents a single
visible `Fecha` for each movement. CMF reporting definitions separately name
operation and accounting dates. The ERP therefore preserves the narrower
claim made by the actual document instead of silently promoting it to an event
timestamp.

Sources:

- [Banco de Chile · Consulta de cuentas Banconexión](https://portales.bancochile.cl/uploads/000/011/348/0b858c20-8963-487a-a1de-895412983e4a/original/bch_banconexion-consultacuentas_v2.pdf)
- [CMF · definitions for operation and accounting dates](https://www.cmfchile.cl/portal/estadisticas/617/w3-propertyvalue-29581.html)

## Candidate catalog (v2)

v1 sent every payment twice — the payment and the journal entry it posted —
because its exclusion list named the modules `sales`, `purchases` and
`expenses`, while the ledger writes `sales_payments`, `purchase_payments` and
`expense_payments`. Two identical candidates meant no row was ever unique. v2
calls v1 for eligibility (access, range, account, allocated targets) and then:

- drops a journal whose `source_module` is a payment module or whose
  `source_reference` is a candidate payment;
- adds every name a bank line may print for the counterparty: customer;
  supplier name, legal name, trade name, owner and aliases; for a salary, the
  employee (via `payroll_voucher_lines.expense_id` or a payment-workspace leg)
  plus `payroll_beneficiary_aliases`. Salary expenses carry no supplier, so v1
  called every one of them «Proveedor»;
- adds `bank_evidence`: the bank rows Nómina already tied to that salary
  payment (`payroll_payment_statement_allocations`,
  `payroll_statement_allocations`). Nómina registered weeks of July salaries on
  12 August; the evidence keeps the real transfer date;
- returns the payroll lines Nómina still owes, open sales and purchase
  invoices, a directory of counterparties with the expense account each was
  booked to, and earlier reconciliation decisions, so an unregistered row can
  be proposed. A payroll line is owed while its balance (total minus payments
  and applied advances, as `pay_payroll_voucher_v2` computes it) is positive,
  and carries the week's status and `reconciliation_version`. Until
  2026-09-18 it was «a line without an expense»; confirming a week books every
  line's expense, so a confirmed, unpaid week disappeared from the review.

- names the supplier of a transfer noted before its purchase existed
  (`supplier_advances`): its journal entry is the candidate, and the purchase
  that uses it later never moves the bank again
  ([hoy-cada-fila.md](hoy-cada-fila.md)).

The client asks from 45 days before the statement: a salary can be registered
weeks after its transfer.

## Direct matching

Bank lines print the holder's legal name, reordered, with the channel word
«Internet», accents dropped and the whole line cut at a fixed width. Identity
is therefore token based and order free; only the last bank word may be a cut
word («Univer» → «Universal»); a four-letter ERP name may be a nickname
(«Cata»); one-letter misspellings match («Natero» / «Nattero»). Placeholders
(«Cliente Mostrador», «Sin registro», «Proveedor») identify nobody; two real
names that share nothing are a conflict — someone else paid — and are proposed
but never preselected. A conflicting option does not enter the assignment
either: it only appears as a low-confidence alternative. Until 2026-09-18 it
competed for the operation and could hold it, so a $2.450 bonus Nómina paid to
Vicente sat on a Google charge of $2.740 and his $122.500 transfer lost its
salary + bonus pair.

Every row ranks its options by amount, name, date distance and evidence; the
date window widens only for a strong name (12 days, 40 for salaries and
recurring payees). Rows are then assigned **together**: a row Nómina tied to
operations is fixed first, then one operation per row by maximum total score
(Hungarian method per group of competing rows), then one transfer paying
several operations of the same party (a salary plus a reimbursement). Greedy
row-by-row assignment gave a July group the June salary that a June transfer
needed. A pair starts selected only when the next-best arrangement — this row
taking another operation, or another row taking this one — scores clearly
lower.

## Acquirer deposits

The statement proves the acquirer's real terms: a deposit that equals one sale
net of `round(gross × rate)` and 19% VAT on that commission, to the peso, is a
measurement. With at least three such fits the dominant rate replaces a
configured rate it contradicts, and the review warns. On the owner's statements
debit cost 1,21% + VAT at 2 banking days while Terminales POS said 1,75% at 1;
credit showed 1,60% and 1,61% at 3 days (two deposits only: credit varies by
card). Terminales POS was corrected to 121 bps / 2 days and 160 bps / 3 days on
2026-09-18, keeping `effective_from` 2026-05-20 because the statements show
those terms since June.

A sale's window is the configured delay plus booking grace, widened to one
banking day either side of the delay the statement proved, whether or not the
proved rate equals the configured one. Transbank debit usually pays in 2 days
and sometimes in 1 (a Friday-night sale paid Monday). Before 2026-09-18 the
widening applied only to a contradicted configuration, so correcting
Terminales POS to the real 2 days lost five next-day deposits, among them one
that had been preselected. The penalty
measures the distance to the proved delay, not to the window's first day.

**The acquirer's day closes at 14:00 (measured 2027-01-01).** A card sale after
14:00 belongs to the next banking day; debit and prepaid are deposited one
banking day after that one, and credit two. That is why debit looked like "2
days, sometimes 1": most sales here are made in the afternoon. Over the deposits
of June to December 2026 this rule explains about twice as many as a delay that
ignores the hour. The window above still uses whole days; it is not wrong, only
wider than it has to be. Computing a future deposit from the ERP's own sales is
not reliable even with this rule, because sales are missing or carry another
amount, hour or card (R-400).

A deposit is explained by card sales inside their banking-day windows (Chilean
holidays included); terminal-cleared and legacy bank-booked sales are never
mixed in one deposit. It starts selected only when one combination fits to the
peso and a coincidental fit is unlikely: with many eligible sales some subset
hits any amount by chance, so the density of reachable sums near the deposit is
measured. Otherwise the closest combination under the proven rate is proposed
with its residue, and only then the broad legacy estimate below.

### Legacy Transbank estimate (fallback)

Transbank deposits are settlement groups, not one sale. The first policy uses
the combined ERP card method and keeps its instrument as `unknown`; it examines
bounded subsets ending on the bank booking date. Zero through four preceding
business days are the preferred window and up to seven preceding business days
form an explicitly lower-confidence fallback. This matters because Banco de
Chile's booking date can trail the commercial event and because one settlement
must not swallow unrelated card sales from the same window. A candidate is
shown only when the deposit does not
exceed the subset's gross sales and the implied net deduction is within the
configured plausible envelope. It shows the equation:

`gross card sales − estimated commission/IVA/retentions/adjustments = bank deposit`

No estimated (non-exact) Transbank group is preselected. The user must approve it. The
allocation records both each source payment's authoritative gross amount and a
proportional share of the net bank deposit, so many sales can explain one bank
row without pretending that fees disappeared.

The schema and Dart model publish `unknown`, `debit`, `credit` and `prepaid`
from the first release. A future Transbank settlement file or explicit payment
method can refine those rails without changing the import, review or
many-to-many allocation contract.

Official basis:

- [Transbank · Webpay Plus payout timing](https://publico.transbank.cl/productos-y-servicios/soluciones-para-ventas-internet/webpay-plus): debit/prepaid normally 24 business hours; credit normally 48.
- [Transbank · Anticipo de abono and cutoff behavior](https://publico.transbank.cl/anticipo-de-abono)
- [Transbank · Mis Abonos](https://publico.transbank.cl/portal-de-clientes/modulos-y-reportes/mis-abonos): deposits expose included sales, reversals, charges and totals.
- [Transbank · technical settlement-output specification](https://www.transbankdevelopers.cl/files/manual-especificaciones-tecnicas-de-salidas-especiales-20201112.pdf): settlement dates, purchase/process dates, commissions, IVA and retentions are separate fields.

## Matching and persistence invariants

- Direction must agree: bank credit with incoming ERP money; bank debit with
  outgoing ERP money.
- A direct proposal stays within the CLP tolerance and its date window. Only a
  decisive result starts selected: Nómina evidence, a strong name with the
  amount within 1% (transfers round salaries up), or an exact amount within
  three days that nothing else competes for — each with a clear margin over the
  best alternative arrangement.
- Existing-operation candidates include canonical payment rows and legacy paid
  expenses that embedded their bank account/method before `expense_payments`
  became the write model. The latter is how a NIC Chile payment can be linked
  without creating a duplicate expense or payment.
- A reviewed bank row cannot allocate more than its bank amount. The same ERP
  operation cannot be selected from two bank rows or receive more bank
  allocation than its authoritative amount. The client prevents the duplicate
  decision and the database revalidates it.
- A reconciled row is fully allocated. Pending and dismissed rows have no
  allocations; dismissal requires a durable reason and keeps the import
  partial rather than manufacturing reconciliation.
- Target existence, tenant, account, direction and amount are revalidated in
  the database at save time. A stale target fails the whole command.
- Import and apply are separate idempotent commands under optimistic revision
  control. A decided row is final: a later apply of the same statement covers
  exactly the rows still open and the kernel refuses a decided one
  (`bank_reconciliation_row_already_decided`). Before 2026-09-19 an apply
  replaced the whole statement and refused one that had created anything, so
  a movement left pending could never be resolved while the page said it
  could. A reopened statement shows what an earlier sitting applied as «Ya
  conciliado» and sends nothing for it.
- A manual association may take several operations: one transfer can pay
  several (the owner's mother paid two salaries of week 29 and was repaid
  $133.000 in one transfer, 7 July). It counts only once the operations add up
  to the movement within the direct tolerance; each takes its own amount and
  the last takes the remainder.
- Authenticated clients can read their accounting scope but cannot directly
  insert or mutate reconciliation tables.

## Unregistered movements

A row nothing explains gets one suggestion, firmest evidence first: a transfer
and its return cancel each other (dismiss both); a salary Nómina still owes
(paid from here, see below); a company rule for the line's words (next
section); an earlier decision for the same counterparty or merchant; an open
invoice with that balance
(register the payment in Ventas or Compras); the account a supplier or payee
was booked to before (e.g. the monthly rent); a goods supplier with no
purchase (register it in Compras); the merchant of a card charge (Google Cloud,
Meta, NIC Chile…) or a bank fee (a journal to financial expenses, never a
look-alike supplier). A suggestion this workspace can apply carries a
prefilled decision; «Usar sugerencias seguras» applies only high-confidence
ones and leaves them editable until the review is applied.

## Company rules

The merchant table is the same for every company: Google Play or YouTube may
be a business tool for one and the owner's personal subscription for another.
What a company decided lives in `bank_reconciliation_rules` — «the charges
whose words are X go to account Y, as a journal (`post_journal`) or as a paid
expense (`create_expense`)» — and the advisor proposes it as a **safe**
suggestion, ahead of earlier decisions and of the merchant table, with the
reason «Regla de la empresa: los cargos «X» van a …».

- **Words, not the whole line.** A rule is written in the line's words
  without the bank's channel words (`BankStatementRuleText`: «Pago: Google
  Play Youtu Renca» → `google play youtu`). It matches a line when each of its
  words starts a word of the line, in order: `youtu` speaks for «Dl*google
  Youtube» and «Google Play Youtu». A rule taught from a row leaves out words
  with a digit — the bank's code for that one charge («Google Cloud Jl5r»,
  «Hwm3») — so it also speaks for next month's charge. The longest matching
  rule wins; a rule only speaks in its direction.
- **Never for a person.** A transfer to or from a person and a card deposit
  are decided by who it is and what the ERP owes, never by their words: no
  rule is taught from them or applied to them.
- **Teaching.** On a row resolved as a classification or an expense, «Usar
  siempre para «X»» saves the rule (`save_bank_reconciliation_rule_v1`,
  accounting role; the same words and direction replace the rule) and decides
  the same way the open rows of the review it matches. A row a rule already
  decided does not offer it again. `delete_bank_reconciliation_rule_v1`
  removes one; a rule's account must be the tenant's and active, and an
  expense rule needs an expense account and a debit.

Viñabike's first rules (2026-09-19): the YouTube / Google Play and Meli+
subscriptions (`youtu`, `melimas`, debits) are the owner's personal
consumption, booked as a journal to 3103 «Retiros de socio» (equity), not as a business expense: an expense the business did not
need would be a rejected expense (gasto rechazado) in the tax return. Changing
the decision is teaching another rule for the same words.

## One movement, several accounts

A transfer can pay several things at once: someone else pays a professional's
fee, the monthly F29 and the municipal licence for the owner, and he repays
the three in one transfer, whose amount is the sum. «Dividir» books such a row as 2 to 10 parts
that add up to it. The operator types the parts he knows and the last one takes
what is left, so the F29 need not be known. A part on an expense account is a
paid expense with its supplier and the bank method, exactly as «Crear gasto»
books one; any other account (IVA Débito Fiscal for the F29) is a line of one
balanced journal against the bank. Money coming in is never an expense.

The split is learned: the next transfer to the same person is proposed with
the same parts — medium confidence, never among the safe suggestions — because
the structure repeats and the amounts do not.

Money coming in is never split into an expense account: the kernel books
every part on an expense account as a paid expense, which only a charge can
be. The editor does not offer those accounts for a deposit, and neither the
AI nor a learned split proposes them.

## What somebody else paid, and what never reached the bank

Two deterministic readings cover what the name on the statement cannot:

- **Paid by somebody else.** The owner's mother paid Vicente $94.500 and Lucas
  $38.500 of week 29, Nómina registered both on 12 August, and he repaid her
  $133.000 on 7 July. `BankThirdPartyFinder` proposes a movement as the sum of
  1–3 ERP operations nothing else explains, within 45 days, only when exactly
  one combination adds up to the peso and the parts form a batch (one kind,
  registered within 7 days; money coming in from one customer only). It is
  never selected: a sum can coincide. On the owner's four 2026 statements it
  proposes that one case and nothing else; before the batch rule it paired
  three customers' sales weeks apart with a $20.000 deposit.
- **One transfer, another name.** One customer's sale by transfer arrived
  from someone else's account the same day; another's, paid on a Saturday,
  from a third person's on the Tuesday (the Monday was a holiday). The matcher keeps a payment whose party
  contradicts the bank's name as a mere alternative — between a card charge
  and a person that contradiction is real — so the owner had to find these
  by hand (2026-09-19). Between two people it is a relative or a borrowed
  account: when the bank row is a person-to-person transfer, the ERP
  recorded the operation as a transfer, the amount is exact, the bank booked
  it from one banking day before to three after (`BankBusinessCalendar`),
  and neither side has another candidate, the finder proposes it in place of
  that alternative. Booked the same or the next banking day it is high
  confidence and a safe suggestion (`BankSuggestionKind.otherPayer`, whose
  `proposalId` the acceptance selects); later, a medium proposal. Its
  reasons say when each side dated it, why the bank took that long
  (evening transfer, weekend, holiday) and who paid instead of whom. On the
  owner's statements it finds exactly those four and nothing else.
- The finder only reads person-to-person transfers, and a single operation
  that fits two movements of the same amount is proposed for neither. A sale
  with its own bank notice is only proposed for the movement that notice
  announced («A notice rules out a sale»).
- **Same person, another amount.** A transfer with no sale says so when the
  same person has an operation by transfer, within five days and for
  another amount, that no movement explains: a customer sent $18.000 the day
  their $7.000 sale was recorded as a transfer that never arrived. When that operation is smaller, the suggestion (medium, never
  safe) links it and books the rest as «Venta no registrada · nombre» on the
  sales income account — the association remainder below; the advisor adds
  that choice to the row's proposals («Misma persona: …»).
- **Money from someone, no sale at all.** Most likely a sale nobody
  registered. The suggestion (low, never safe) books it as the sales kernel
  books a transfer sale — 4100 Ingresos Operacionales, no VAT, «Venta no
  registrada · nombre» — and says to register it in Ventas instead when what
  was sold is known. The owner keeps the five of 2026 pending until Vicente
  says what they were (2026-09-19).
- **ERP without bank.** «N operaciones del ERP no aparecen en la cartola» lists
  what the ERP records as paid or collected through this account, dated inside
  the statements (minus a 3-day booking lag), that no selected movement
  explains: a test purchase «paid» by transfer, a sale registered as a
  transfer that never arrived, salaries a relative paid. Card sales are left
  out; the acquirer pays them later and in groups.

## An association and what it leaves

«Vincular operación» accepts operations chosen by hand that add up to the
movement within $1.000 (a fee, a rounding), the last taking the difference.
When they add up to less, the row is not resolved until the rest has an
account: the link editor shows «Registrar los $X que faltan» (account and
what it was), and `associate_existing` carries `remainder` {account_id,
description, reference?} (`20260919090000`). The operations are linked for
their own amounts and the rest is one posted journal against the bank to
that account (money in: Debe banco / Haber cuenta; money out: Debe cuenta /
Haber banco). The resolution keeps the account and gloss in `accountId` and
`description`, so a saved draft restores them.

- Any row the screen does not count as resolved — a manual association
  that does not add up, a split whose parts do not reach the movement, an
  unfinished expense — is sent as `pending`: it never blocks the decided
  rows of its statement, nor reaches the kernel half-filled.
- The kernel bounds what a link may claim: a manual allocation may differ
  from its operation by at most $1.000. The exception is a card settlement,
  and it is one because the terminal adapter says so: the adapter turns each
  `processor_estimate` into a manual allocation marked `settlement` — and
  strips that mark from anything else — because it is the adapter that books
  the acquirer's commission and moves the money out of the clearing account.
  A marked settlement may be below its sale, never above. The first bound
  (`110000`) refused real settlements for an hour; telling them apart by
  their provider (`140000`) let a caller reconcile a card sale with no
  settlement posted at all (`20260919160000`).
- The journal a payment posted (sales, purchase and expense payments,
  terminal settlements, and a legacy paid expense's own journal) is never a
  target apart from its payment
  (`bank_reconciliation_target_is_payment_journal`): the same money would
  explain two movements.
- A remainder of zero or less, or one to the bank account itself, is refused.
- An operation key already applied answers from the receipt it kept, and the
  adapter answers it before the kernel sees the actions
  (`20260919170000`). The kernel hashes what it receives, which the adapter
  has normalized: once it started marking settlements, repeating a
  settlement applied before that deploy — the case operation keys exist for —
  came back as `bank_reconciliation_idempotency_conflict` with nothing the
  operator could do. The adapter takes the kernel's own
  `:bank-reconciliation` lock, compares the hash of what the **caller** sent
  with `source_payload_hash`, and replays from the stored receipt; a
  different payload under the same key is still refused.

## The first real apply (2026-09-19)

The owner's four statements: 222 of 229 movements applied in one operation
per file — 185 links, 16 expenses, 18 journals, 5 salaries paid through
Nómina (NOM-00037 and NOM-00039 confirmed). The 50 card deposits no sale
combination explains were excluded with the owner's reason («se asume que
las ventas con tarjeta están bien registradas»), five transfers from
customers and two supplier payments wait for Vicente. It exposed that
`post_journal` booked money going out backwards (13 journals, $31.443; the
bank ledger $62.886 above the statement); `20260919100000` fixed the kernel
and swapped those journals' lines in place, so their allocations keep
pointing at right journals. The conciliations list counted applied
decisions still in the draft as «sin aplicar» (`20260919130000`).

## AI analysis

«Analizar N pendientes con IA» reads the open movements the review could not
explain the way the owner's accountant would: what each one probably is, what
may be missing in the ERP, and the one question that would settle it. The
operator may answer in the row («Responder»); the answer travels with that
movement and the model proposes again with it as the truth. It never applies
anything: «Usar propuesta» only fills the row's decision, still editable.

**The model reads, the code judges.** `BankReconciliationAiAnalyst` sends
movements, operations, accounts and suppliers with short ids (M1, O4, A3, S2)
and keeps a proposal only if every id exists and the proposal fits: a link
goes the same direction as the movement and adds up to it within $1.000
(low confidence, never among the safe suggestions); an expense only for a
debit on an expense account; a split whose whole parts add up exactly. What
fails is dropped and the explanation and question remain. An id that slips
into a text is replaced by what it names — the owner never sees «M3».

It asks `gemini-2.5-flash` through `gemini-proxy` in JSON mode, 8 movements per
question, 3 questions at a time, with a bounded thinking budget. Each batch
shows up as soon as it is judged and an operation one batch linked is taken
for the batches judged after it. The proxy is an edge function cut at 150 s:
60 movements with 160 operations in one question returned 504 three times
(7½ minutes) on 2026-09-19; in batches the owner's 49 open movements take
about 30 s. A batch that fails leaves its movements unread and the rest
stands.

Card deposits are left out of the bulk analysis: without Transbank's deposit
report the model has no evidence beyond the settlement estimate, and they
were half of the owner's pending rows. The card-deposit finding says so, and
«Analizar con IA» in a row's resolver asks about one movement alone, card
deposit included. Rows already analysed are not sent again; the button counts
only the ones still unread.

## Salaries Nómina owes

A transfer to a worker that matches an owed payroll line (strong name, amount
within 1%, dated from the week's operational close to 35 days after the week)
is proposed as «Pagar sueldo». One dated before the close is described as an
advance and left to Nómina. Applying it goes through `apply_bank_reconciliation_actions_v3`,
which in one transaction pays the salary with Nómina's own commands and then
associates the row with the payment they created — the reconciliation never
books a salary itself, so the result is the same as paying it in Nómina:

- a draft week is confirmed first with `confirm_payroll_voucher_v2`, only when
  the row says so (`confirm_draft`, shown to the operator as «la semana se
  confirma»); a week another statement confirmed meanwhile is paid without
  confirming it again;
- the salary is paid with `pay_payroll_voucher_v2`, dated on the bank booking
  date, from this bank account with its active «Transferencia» method; the
  amount is the transfer, at most the balance, and a rounding up to $1.000
  stays on the row as any direct association tolerates;
- the row's allocation names the new expense payment, and its decision keeps
  `payroll_payment` (week, line, worker, payment) in `action_snapshot`.

Advances count. The catalog returns the advances Nómina has not discounted
yet (`open_advances`); the review places each on its worker's oldest owed week
ending on or after it, as Nómina applies them, and expects the transfer to be
the balance minus those advances. «Pagar sueldo» then applies them in the same
payment (`advances` on the row, re-checked by the server: the worker's own,
still open, enough left, paid by the week's end). A transfer that pays less
than that is proposed as part of the salary with medium confidence and a
question — «¿fueron los $X un anticipo que no registraste?» — because a
forgotten cash advance is the usual reason (Braulio, week 34: $30.000 in cash
on 20 August, $10.600 by transfer). The remainder stays owed in Nómina until
the advance is registered there or paid.

The server refuses rather than guesses: a line whose balance is not the one
the review saw (`bank_reconciliation_payroll_line_changed`), a draft without
consent, another tenant's week, a method that does not pay into this account,
or a date Nómina only accepts as an advance. It reads the week under
Nómina's own settlement lock (`:payroll-settlement`, `20260919150000`), so a
payment Nómina records meanwhile waits instead of slipping between the
balance checked and the version paid. Nothing is saved when any row
fails. A retry with the same operation key returns the first receipt without
calling Nómina again. Nómina keeps its own path; either one leaves the line
paid, and the next review associates what Nómina paid.

## Several statements at once

The operator may pick several statements of the same account. They are read
and reviewed together — a sale of 30 June settled on 2 July is explained across
files — and a movement repeated by overlapping statements (same date, amount,
balance and text) is reviewed once. Each file is still persisted as its own
import under its own row ids, so importing a file again never duplicates rows,
and applying replays per file after a partial failure.

Statements loaded on different days overlap too: a month downloaded on the
17th and the full month later. A movement another statement of the account
already decided — same booking date, direction, amount and running balance,
which the bank prints once per movement (every row of the owner's four 2026
statements carries one, all distinct) — is shown as «Ya conciliado en otra
cartola» and applied as a dismissal marked `settled_elsewhere`, which the
kernel proves against that statement. The kernel refuses to associate, book
or classify such a row (`bank_reconciliation_row_settled_elsewhere`), the
catalog stops offering operations a row already explains and returns
`reconciled_rows` for the statement's dates, and settled-elsewhere dismissals
never teach the advisor to dismiss.

## The bank reconciles itself (2026-12-20, `20261220130000`)

Until here somebody had to open Conciliación and apply. Now a mailed statement
is read, decided and written by the server, and what is not certain is asked in
«Hoy». The person's path stays and takes the same decisions.

**One engine.** `BankReconciliationEngine` assembles the review from the
account's facts and `BankAutopilot` decides. The app runs those Dart sources;
the Edge Function `bank-autopilot` runs the same ones compiled to JavaScript
(`scripts/dev/build_bank_engine.sh` after changing any of them, or
`test/unit/bank_engine_test.dart` fails on the manifest). Two traps: a shift of
32 bits or more is zero in JavaScript and stalled the assignment loop, so costs
stay inside the exact integer range; and the function may use two seconds of
processor, so it looks at the open rows of the last 120 days. The open ones of
the 57 days before still come along, held: they are not closed or asked, they
only compete. Without them, the younger of two equal amounts became the only one
possible on its last day and took the other's sale (`20261220163000`).

**What closes by itself.** Never a mistake is worth more than closing more.

1. A registered operation, exact to the peso, when it is the only one possible.
   The name of the bank line says whose it is, or else no other operation and no
   other open movement of that amount exists twelve days around, whoever it
   belongs to: people do pay for somebody else. A sale with its bank notice only
   competes for the movement that notice announced (see «A notice rules out a
   sale»). With the name it may be dated up
   to three days after the bank; without it, from the same day to three before.
   A worker, or anybody paid the same amount again, has to be within three days,
   or last week's salary would take this week's transfer.
2. A card deposit, against the account its sales wait in, while that account
   holds enough of them. Which sales it pays is not printed and several groups
   add up by chance, so no group is claimed. Reversed entries and their
   reversals do not count there.
3. A saved company rule, up to one and a half times the largest charge it has
   taken. A registered operation goes first: a charge somebody already wrote
   down must not become a second expense.

Near a missing statement nothing closes. Nothing is guessed without a rule: no
expense, withdrawal or contribution. A salary is never paid by the engine; it is
asked. Each closing keeps its evidence, kind, rule and look, and has no author:
`automatic = true` is the only way a decision, import, session or allocation may
have a null one. The engine writes books and has no way to move money.

**What it asks.** `bank_questions` holds one question per row with up to four
options, each the same action the screen would send. The app receives labels and
indices, never actions. A one-tap answer never leaves a difference. The version
covers title, detail and options, so an unrelated sale does not invalidate it.
If that amount was registered after the last look, answering creates nothing and
looks again. «Siempre» saves the rule and closes in one transaction. «Esperar»
hides the question seven days while new evidence can still close the row. The
commission of the terminal is asked once a month, from the month of the first
look in `on` and once every day of it has been read. A weekend in which nothing
moved is in no statement: it counts as read when the balance one statement ends
with opens the next (`20261220140000`).

**Undoing** (`undo_bank_reconciliation_v1`). An association is released, an entry
is reversed with the original's date, an expense is voided with its reversals.
Nothing is deleted. The row returns as a question and only a person may close it
again, also if the same movement arrives in another file. A split goes back
whole: each expense voided and the entry of its other parts reversed
(`20261231192000`; until then it was refused). Paid salaries and dismissals are
refused by name. What a person changed is never touched. Each row says who undid
it and when (`20261220150700`).

**On screen.** Conciliación and «Hoy» read the server's rows and questions
(`get_bank_autopilot_v1`, `agent_today_v1`) and share one panel to answer them, so
neither can decide differently. An open row with a question, undone or held by a
person arrives with nothing chosen; only a row the server has not looked at takes
the local engine's proposal. If that read fails, nothing is chosen either. The
list of saved conciliations brings its own count of what closed alone: the first
version of the screen downloaded every row of every statement to count them.

**When it looks.** On the mail's arrival, an import, a rule or an answer, at
08:30 and 20:30 of the shop, and when an operation of an open amount is
registered (`bank_clock_internal`, every five minutes). Facts are digested and
compared again under the reconciliation lock; if they changed, the batch is
dropped and it looks again. A draft protects its rows, and an edit of the last
twenty minutes pauses the account.

**The switch** is the tenant setting `bank_autopilot_mode`: `off` (also when it is
missing), `shadow` or `on`. In `shadow` the whole path runs, import and entries
included, inside a subtransaction that is rolled back, and `bank_autopilot_looks`
keeps what the writer would have accepted. `bank_autopilot_runtime.enabled`
stops everything at once, work already started included. Turning it on asks for no look:
the next one is the scheduled one or the next event, and
`bank_request_look_internal(tenant, account, 'switch')` asks for one now. It is on
since 2026-12-20.

**Reading check.** `check_bank_statement_v1(import)` has the server read that mail
again and compare the ordered fingerprints without writing;
`get_bank_statement_check_v1(job)` answers. On the first day the 34 mailed
statements came out equal.

**How it was proven**, and how to prove a change of the criterion. The exam
(`tool/bank_engine/exam.dart`, with its facts in `exam_facts.sql`) replays every
decided movement knowing only what was registered at each moment, and compares
with what a person decided: no wrong closing over fourteen months. Two harder
ones find what that one cannot: hide the true operation of each movement and see
that no other takes its place, and drop 20 to 60 % of the operations at random.
The first version passed the replay and failed both. A fourth one, `notices`,
asks whether a bank notice ever rules out the sale a person chose. All of them
run in a couple of minutes; the facts are the real books and stay in a private
folder. Read every `different` one until its cause is known: two that had been
taken for granted were the edge of the 120 days. The
last step is production inside `begin … rollback`: reopen the rows of some weeks,
let the engine close them, and the balance of every account may differ only by
what stayed open.

**A transfer noted from its receipt** (`20261231026000`, off by default) reaches the
statement already written, dated the day it was made and carrying the name the bank
prints, which joins the names of that operation (`transfer_receipt_names_internal`).
`transfer-receipt-contract.md` owns it.

## A bank notice notes the payment (2026-12-30, `20261231390000`)

Whoever transfers fills in the shop's address, and their bank mails a notice within minutes. A person used to copy it into
the sale between a minute and two hours later, sometimes days. The ERP can note it, when there is only one answer. **The owner
decided the same day that a person confirms it** («que tenga un botón rápido para confirmarla o revisarla; si se confirma, ahí
el asistente registra el pago»): what runs is `ask`, in the next section. This one is what a notice proves, and `on`.

**When it notes.** All of these; anything else stays for a person, as before:

- the mail comes from the bank **according to the server that received it**. The address a mail shows can be written by
  anyone. Gmail and Zoho check every mail and write the result above it (`Authentication-Results`, RFC 8601); `mail-sync`
  copies the first one into `mail_messages.sender_proof`, and `mail_sender_proven_internal` asks that the domain seen be the
  one that signed (DKIM) or whose policy passed (DMARC). SPF alone does not say who is seen. Without it, nothing is noted;
- it does not name another account. Most banks print the shop's; BCI prints only the destination bank, and that is accepted;
- the payer has **one** open sale, one of the two names is whole inside the other (two words at least: «Ana Luz Quiroz» is not
  «Ana Luz Medel»), and the amount is its whole balance;
- no payment of that amount and name three days before or ten after, no other equal notice within five days, no pending web
  order for it;
- no transfer for that amount written down on somebody else's sale since an hour before, unless it has a notice of its own. One
  notice in three comes from whoever paid for another person, and it must not wait for the next sale of the payer;
- the sale is not a draft (paying one confirms it and moves stock), except a deposit where `job_deposits_mode` is on, and
  the invoice and its job add up to the same.

A sale made less than three minutes ago is left alone: somebody is charging it at the counter. What does not fit yet
(`waiting`) is looked at again for five days, because the sale is often born when the job is finished. What a person marked
done in Correo is theirs.

**How.** At the end of each mail run, one payment per run, through `sales_payment_note_internal`: the body of
`register_sales_payment_with_invoice_tax`, which is now the person's door to it. «Transferencia», no IVA, the date of the
notice, the notice's id as its key, signed `system`/`bank` with no invented user. «Deshacer pago» undoes it like any other and
it is never noted again. `bank_notice_payments` keeps what was decided with each notice and why. A notice enters that queue at
the end of the run that brought it, together with any other of the last five days that is missing (`bank_notice_gather_internal`,
which replaced a trigger on the mail in `20261231420000`: what came while the switch was off never entered).

**If somebody charges at the same time**, one wins. The sale is taken with its lock: the mail waits less than a second and
looks again two minutes later; the person is told «Ya está anotado: el banco avisó esta transferencia el … a las …», and the
form closes as if they had charged it.

**A notice is not the money.** That is why a web order still waits for the statement: there the payment releases the product.
Here it only records a debt as paid and can be undone. If the statement already covers that day and does not bring it,
«Hoy» shows it to whoever keeps the books («Pago sin abono en la cartola», `bank_notice_missing_internal`). A credit of that
amount still unexplained is asked as usual instead.

**The switch** is `company_settings.bank_notice_payment_mode`: `off`, `shadow`, `ask` or `on`; `shadow` when missing. In `shadow` the
payment is made whole, entry included, and rolled back on the spot: what is kept is that it would have been accepted. Turning
it on does not note what stayed in `shadow`.

**The exam** (`scripts/db/bank_notice_exam.sql`, read only) runs the rule over every real notice knowing only what was known at
each moment, and compares it with what people noted later. `otra_venta` has to be zero. Run it before turning the switch on
and after changing the rule. By hand, before writing it: of 52 notices since July, 48 carried amount and name; 14 fitted on
arrival, and in the 13 somebody noted later it was that same sale. The rest were for a sale not made yet, for less than the
balance, or came in somebody else's name.

`supabase/tests/a_bank_notice_notes_the_payment.sql` covers the rule and
`supabase/manual_checks/probes/two_note_the_same_transfer.sql`, two people and two mail runs at once.

## A charge with a mailed receipt (2027-01-01, `20270101210000`)

Meta charges the WhatsApp messages to the bank's card and mails a receipt: how many dollars, and for which days. The
statement only says «FACEBK», so the merchant table took it for advertising, which the shop has never bought, and the
receipts stayed pending in the mail.

- **Read.** A receipt leaves `facts.charge` (`service`, `usd`, `from`, `to`) in its mail. One format, from
  `business.whatsapp.com`; if it changes, nothing is read and everything goes on as before.
- **Joined.** Before each look (`bank_prepare_internal`, only with the mode `on`) a charge of the statement becomes a paid
  expense with the bank's exact amount, in «Servicios Digitales», saying which days it pays. It needs one possible pair:
  at most five days apart and a dollar within 15 % of the last one noted. The mail must be signed by its own domain
  (`mail_sender_proven_internal`). With two possible pairs, or an expense of that amount already registered, it writes
  nothing and the usual path decides.
- **Closed.** It is a registered operation by then, so the engine closes the row with it and asks nobody.
- `service_charge_note_internal(mail, account, amount, day)` is the same step for whoever knows the amount before the
  statement does. The receipt comes in dollars only: what the bank took is in the statement or in its app.
- A charge with «FACEBK» and no receipt is still advertising for the merchant table.

Test: `supabase/tests/a_card_charge_is_what_its_receipt_says.sql`.

## A transfer asks the phone (2026-12-30, `20261231420000`, `20261231440000` and `20261231470000`)

With the switch in `ask`, each transfer rings once with who paid and how much. «Confirmar» notes the payment without opening the
app; «Revisar» opens `/sales/transferencias/:id`. Nothing is written until a person answers.

**Two buttons or one.** `bank_notice_look_internal` answers two things of the same notice: what the server would do alone
(the section above) and `ask`, what a person is asked. «Confirmar» needs the payer's only open sale for that exact amount. A
draft counts here: confirming it is charging it at the counter, which confirms the sale too. Everything else that came in (no sale,
several, another amount, a name that only partly agrees, no name, the second equal transfer, a web order) carries only
«Revisar», with the reason. What was already written down does not ring, nor what could not be proven to come from the bank.

**One notice per transfer.** `told` is what the phones show now. When the sale appears later the same notice turns into
«Confirmar», in silence; when somebody answers, or it is charged at the counter, it says so to the others and goes away; after five
days without an answer it is withdrawn. A person who sees it in «Hoy» sees the same words (`bank_notice_card_internal` is the
only one that writes them). Two in three banks send the name all in capitals: the card, and the text of the payment, write it as a
name (`proper_name_internal`); one that came with lower case stays as its owner wrote it, and whose sale it is compares as always.

**Who gets it.** The owner and whoever can charge and has clocked in. First answer wins: the notice's row is taken with its
lock, and the second one is told it was already there. Order of locks: notice, then sale. Nothing takes them the other way
around, so charging at the counter never waits for a phone.

**The key of the button** (`bank_notice_keys`) works like the home-screen widget's: `push-notification` makes 64 hex per person,
the database keeps the hash, and `bank_notice_confirm_v1` is called with no session. It is tied to the sale that was shown: if the
notice now proposes another, the old button notes nothing. It has no more permission than its owner has at that moment, lasts
five days, and stops working when the notice is closed. Everything is looked at again on the tap. Signed `person`/`bank`. The
answer is always words to paint, never an error; a caller without session has three seconds, so a lock waits one and answers
«No se pudo anotar · falta confirmar» (without connection the phone itself says «Sin conexión · falta confirmar»).

**A payment somebody undid** is not asked again and an old button does not repeat it. A person can note it from the page: that
attempt has its own key.

**Two ways in.** A notice is {source, payer, amount, when, account}, not a mail. The shop's own bank also notifies a phone, and
`bank_notice_heard_v1` takes what that phone heard, with a key that serves only for that. The database reads the text, because
nobody had seen a real one when this was written and correcting it here needs no new app. The filter is on the phone, and here
again: only money that came in, never a code, a purchase or a withdrawal. Mail and phone of one transfer become one row
(`bank_notice_take_internal`: amount and name within six hours; without a name, half an hour). If the text does not name the
shop's account it may be that person's own money, so only they are told, until it fits a sale or the mail arrives.

**Measured** with the 51 notices of July to December 2026, before turning it on: 12 with «Confirmar», 11 for the sale people
noted later and none for another; 37 with «Revisar», 30 of them because the sale did not exist yet; 2 silent. Confirming 29 old
ones as if nobody had: 28 left sale, entry and job identical, one asked to be reviewed. 84 ms each, 317 the slowest.

`supabase/tests/a_transfer_asks_the_phone.sql`, `today_shows_a_transfer_to_confirm.sql` and, with two phones, the counter and
the mail at once, `supabase/manual_checks/probes/two_confirm_the_same_transfer.sql`. `scripts/db/bank_notice_exam.sql` answers for
both: `otra_venta` and `pregunta_otra` have to be zero.

## A notice rules out a sale (2026-12-30, `20261231400000` and `20261231450000`)

The bank offered the owner «Es esa» with a sale somebody else had paid: the movement was of the 11th, the sale had been written
down on the 23rd, an hour after another person's notice for the same amount. The engine only had the amount, the customer and
the date of the payment, and all it could say was «Fecha distante». The statement says who paid and on which day; a sale says who
bought and when somebody wrote it down, up to two weeks later. The notice says both things of the first and comes within minutes.

**What the engine receives.** `bank_facts_internal` adds `notices`: amount, payer, when it came and `bank_day`, the day the
statement shows it with (`transfer_bank_day_internal`). Each sale payment says when it was written down (`noted_at`, its
`created_at`), which is not the date it carries. The rule is in the engine, in one place (`bank_transfer_notices.dart`), because
that is where it can be examined with the real movements.

**Whose is a notice.** Of the sale by transfer with that amount and a customer whose name agrees, written down up to 45 days
later. When it names no customer, of the only one written down in the two hours that follow, or in the quarter of an hour before:
the customer shows the transfer at the counter and the mail comes after. A notice two sales could own, or
whose movement is already reconciled, proves nothing. The closest one is not enough: a customer paid the same amount twice in two
weeks and both payments were written down together, two minutes after the second notice.

**What it rules out.** A sale with its notice is only of a movement for that amount, within one banking day of `bank_day` and with
no other name. It is not offered or closed with another one, it is nobody's twin, it is not part of a larger transfer, and it is
not «paid by somebody else». One exception: under the customer's own name it may be another transfer, whose bank mailed
nothing, so that stays for a person unless the sale was written down with a notice in that name. And it adds the payer to
the names of the sale: when a relative paid, the movement closes with «aviso del banco con ese nombre y monto». In Conciliación a
person can still choose any sale by hand.

**What somebody confirmed is not guessed** (`20261231450000`). Whoever answers a transfer from the phone says of which payment that
notice is. By night neither the hour nor, when a relative paid, the name would have said it, and the statement would have asked
the same thing again. So a notice carries `payment_id` when a payment came out of it and is still there. The engine ties it to that
payment and to no other, and then the exception above does not apply: it is not another transfer of that customer. Of two equal
notices, a reconciled movement takes the one whose payment is already in the statement. What only a phone heard goes too, if the
text names the shop's account or a payment came out of it, and a notice somebody said is not of a sale does not. A payment the
server only believes already written down is not one: that guess is the engine's.

**The exam (2026-12-30).** Of 349 sales already in the statement, 38 had their notice and none would have been ruled out; 15 others
with the same amount are. Over the fourteen months it closes three more movements (464 instead of 461), all three as a person had
decided; none changes its sale and none is lost. With the true operation hidden, 1,503 cases and no other took its place. The
bank prints who sends every transfer (118 of 118 since July), so the movement needs no notice of its own. As if somebody had
confirmed 41 of them from the phone five hours later (`exam.dart confirmed`), the 41 close alone and none is asked again; without
saying which payment it was (`confirmed untold`), two are.

**Banking days** (`BankBusinessCalendar`) include the holidays the law moves and leave out 31 December, when only banks close. A
term of the law counts that day: it uses `BankBusinessCalendar.workingDays()`, as the claim of a service does.

Old engine with new facts, or the other way round, decides as before: the migration, `bank-autopilot` and the app go in any order.

`test/unit/bank_transfer_notices_test.dart` covers the rule and `supabase/tests/a_notice_rules_out_a_sale.sql`, what it receives.

## Web orders paid by transfer (2026-12-21, live since 2026-12-23)

Two mails can announce the payment, and both are only announcements:

- **the notice of the payer's bank** («Recibiste una transferencia de …»). It
  is what usually arrives, within minutes, because whoever transfers fills in
  the shop's address. It carries no WEB number: the order is the only pending
  transfer order with the same total and a name that matches the payer Correo
  already read. No model reads it;
- **the receipt the customer sends**, with the WEB number and from the address
  of the order. Live, Claude may transcribe one JPEG, PNG or PDF; the logo of a
  signature is not a second one. It gets no bank rows, expected amount or
  payment tools. In shadow only the message text is read, locally.

A reply in the thread of the order is usually a question. Every mail that names
the order, or comes from the address of the only pending one, is read, and
what says nothing of a payment is closed as «No habla de un pago» and keeps
its «Responder» in Correo (`20261222023000`). Reading asks for less than
paying: the sender, the account and the stock are demanded at the end.

Either one puts the order in «Hoy» as «Revisar comprobante» at once. The bank
mails its statements two or three times a month, so in practice a person
confirms by hand long before the statement, and that is the fast path. The
order says so: how far the statement reaches and whether a free credit of that
amount is in it (`online_transfer_bank_internal`). A mail is never the money.
Importing a statement wakes the receipts still missing their credit and closes
what is certain.

`finish_online_transfer_receipt_v1` checks the stock authorization and the
account the customer actually received. The mail must have reached the address
in Pagos (the mailbox or an alias delivered to it) or be a bank notice. Then
the credit must be:

- the only one of that amount on that account in the day of the transfer and
  the four after it: two of every three real transfers were booked on a later
  day, never on a weekend;
- named after the customer in two words or more, or carrying the WEB number.
  The statements the bank mails print no operation number on transfers (none
  from October to December 2026), so asking for it never closed anything. When
  both sides have one, they must agree;
- free of any other registered payment of that amount in those days that has
  no credit of its own.

**The exam (2026-12-21):** the rule was run over every real transfer payment
since October 2025 already reconciled by hand. With amount and name it chose a
credit for two of every five, and all of them were the right one. With the
amount alone, one of every hundred belonged to another sale: that is why the
name is not optional. The same rehearsal inside `begin … rollback` in
production closed an invented order from the notice of its bank: one payment,
one automatic allocation, stock down by one and the ledger balanced.

Held, undone, repeated or already reconciled rows never qualify. A discrepancy
stays in review. The manual action remains available and settles the mail in
Correo too.

With transfer mode `live` and bank autopilot `on`, the bank lock and the order
lock cover one transaction. The same payment command as manual confirmation
creates the payment. The automatic bank writer must associate it directly or
everything, including the notification queue, rolls back. The audit trail
keeps the message, order, row and payment IDs. The service has no human actor.
See `20261222021000_online_transfer_receipts.sql` and
`supabase/tests/online_transfer_receipts.sql`.

## Statements that come by mail (2026-12-17)

The bank mails the statements of the account to the company's mailbox. From
September to December nobody imported one and the owner was asked for the file,
while every statement since the year before sat in the mailbox the ERP already
reads. What was missing, all of it here:

- **The PDF has a key.** Banco de Chile says which in the same message: the last
  four digits of the holder's RUT. The reader opened the file without one and
  said «dañado o protegido». Now a file that asks for a key is tried with the
  ones the company's RUT gives (`bankStatementKeysFor`); only if none opens it
  does the page ask, keeping the other files. The key is never saved. A file
  that opens by itself never reads the company's record.
- **Nothing offered them.** With statements waiting, Conciliación opens with
  «Llegaron N cartolas por correo» and one button reads them all together
  (`MailedBankStatements`), however old. «Mensual» and «Diaria» are pages of the
  same account, one every thirty movements or so and one when the month ends:
  each starts with the balance the previous one ended with, so all of them are
  needed. The file stays in memory; the import keeps
  `source_metadata.mail_message_id` and the printed opening and closing
  balances.
- **It is another drawing.** `BancoChileMailedStatement` reads it: the balance
  is printed only on the last movement of each day, so the others are worked out
  from the opening one and the printed ones prove the reading to the peso.

**Pages that do not meet.** When a statement does not start with the balance the
previous one ended with, the page says which dates nobody read.

**The same movement, mailed and downloaded.** Both files print a day in a
different order, so the balance beside a movement differs. What tells them apart
is how many there are of each amount that day and whose they are
(`bank_statement_repeats.dart`, `20261218000000`). Two mailed pages never repeat
a movement; only a page sent twice does.

**A statement in which nothing moved is read too** (`20261218002000`). The bank
sends the month's page even if it closes as it opened. It is accepted only when
the printed opening and closing balances are equal, and registered as
reconciled, with no rows. One session takes up to 200 statements. A file that
cannot be read is named and left out; it no longer stops the others.

**A mailed statement is done when its days are** (`20261218000000`): it was read
from that mail, or another import has movements in its last seven days. Before,
any import saved after the mail arrived marked it «Ya importada», so bringing
December hid October and November.

## Card deposits and the account their sales wait in (2026-12-17)

A sale paid on the terminal waits in the terminal's clearing account until the
deposit arrives. A deposit no group of sales adds up to used to be excluded:
that account grew for ever and the bank of the ledger stayed short by every one.
Now it is proposed against the clearing account
(`BankReconciliationAdvisor._terminalDeposit`).

Only from the day the account exists (`BankTerminalMatchPolicy.clearedOn`): the
deposit has to be later than the first sale that waited there. Sales from before
were booked straight to the bank, and their deposits are already in it.

The commission is the difference between what the terminal charged and what it
deposited. It is booked per month with `post_manual_journal_v1` while the
configured rate of the terminal does not match the one the deposits show.

## What was decided once and what repeats (2026-12-17)

Rent, a subscription or a bank fee repeat, and the advisor proposes them again.
Reading eight months together showed four that do not
(`BankReconciliationAdvisor._repeats`): a transfer left out because it came
back, money from a customer booked as a sale nobody registered, a transfer to a
goods supplier without its invoice, and a card deposit against an account that
did not exist yet. The latest decision is the one about the latest movement, not
the one taken last (`20261218004000`): bringing old statements must not teach
the advisor what was true a year ago.

A place is nobody: `Vina Del Mar` in a card charge is the branch, not the city
hall (`BankCounterpartyIdentity._placeWords`).

## An expense the bank paid is corrected (2026-12-29, `20261231192000`)

Conciliation writes an expense with its payment apart, and
`save_expense_aggregate` refused every expense with a payment of its own: the
form was filled in and saving answered in English. That day there were 85 of
them (74 from one movement, 11 parts of a divided one), 49 without their
supplier's record and none with its document. Another 15, written by hand and
matched later, could be changed whole: with another amount the books stopped
saying what the bank says, and nobody would notice. Removing any of the hundred
left its movement reconciled with nothing.

- **Corrected**: what it was, supplier, category and document. The amount, the
  method and the day are the movement's, both in an expense the bank created and
  in one it matched; a changed one is refused with that reason
  (`expense_money_from_bank`). Turning it into an invoice divides the same total
  into net and IVA.
- **The books**: the accrual entry is replaced as in any expense and the previous
  one archived. The payment's entry stays, except that its counterparty follows
  the supplier: left behind, the supplier would be owed on one side and paid on
  the other.
- **Removed** through `remove_expense_v1`, one write for any expense. One the bank
  created is voided with its reversals and the movement returns as a question; a
  part takes the whole movement with it. One that was only matched is deleted and
  lets its movement go. A salary is corrected in payroll.
- **A match does not outlive what it matched.** A trigger on `expenses` and
  `expense_payments` (`bank_row_outlives_its_expense`) refuses a direct delete of
  what the bank created and releases the movement of anything else, whoever
  deletes it. Reverting the payment of an old payroll also left it loose.
  The payment of a purchase (`purchase_payment_undone`, `20261231204000`) and of
  a sale (`sales_payment_undone`, `20261231205000`) do the same, through
  `bank_release_payment_internal`: undoing a matched one left its movement
  reconciled with nothing and impossible to match again. A card deposit pays for
  several sales: it comes back whole, with its commission reversed, and the other
  payments wait to be matched again with it. **Correcting** a matched payment
  does not release it: the movement stays and the workspace says «Cambió el
  monto» (`target_changed`).
- **What somebody corrected is what is proposed next month**: the account, the
  supplier and the text of the expense as it is today, not as it was born.
- `expense_bank_v1(expense)` tells the sheet which movement paid it, what else
  that movement paid and what can be done. Without the accounting permission it
  answers only for the expenses that person wrote.
- Who and when: `change_history_v1('expense', id)`.

`expense_from_bank_mode` = `off` in `company_settings` leaves all of this as it
was; without a row it is on.

## Adjustments between the bank and the books (2026-12-17)

What no movement explains —the balance the first statement opens with, the
commission, a discount nobody wrote down, rounding— is a manual journal:
`post_manual_journal_v1` (`20261218006000`). It is one write, balanced, numbered
by the database, with its reason and who made it, and repeating it with the same
key returns the same entry. It is undone with `reverse_manual_journal_v1`; a
posted entry is never deleted. The form in Asientos uses the same command: until
then it wrote columns the database does not have and had never saved anything,
and the list deleted any entry with one touch.

What a document says wrong is corrected in the document, with its reason:
`correct_sales_payment` and `correct_purchase_payment` change how a payment was
made. Two guards stopped them without need: a payment whose job changed later
(`20261218003000`) and every counter sale (`20261218007000`).

Cash taken to the bank waits in 1102 «Efectivo entregado por depositar»
(`cash-count-contract.md`). When its deposit shows up in a statement, the row is
resolved against that account, not as income.

## Did a transfer arrive (2026-12-30, `20261231380000`)

The statement comes every ten to twenty days, so «did this customer's transfer arrive» had no answer in between.
`transfers_received_v1(from, to, amount)` reads what is known, and says where each piece comes from:

- `received`: the statement (`proof: statement`) or the notice the payer's bank mailed (`bank_notice`), once each, with
  its sale. A card deposit is not a transfer and never comes here.
- `notedWithoutProof`: sales noted as a transfer with neither. It means nobody knows, not that it did not arrive: from
  August to mid December 31 of 94 transfers had a notice, and 28 of 56 since October.
- `statementUntil`: the last day the statement brings.

**The bank's date is not the day somebody paid.** Of 44 transfers with both a notice and a statement row, the 15 made
before 14:00 on a banking day carry that same day; the 29 made later, on a weekend or on a holiday carry the next banking
day. December 31 is a bank holiday, so a transfer of the 30th at 15:00 shows as January 4. `transfer_bank_day_internal`
owns that rule. The bank's own app, opened from another time zone, can show the day before.

Whoever keeps the books reads the statement part; whoever may read the mail, the notices. The assistant uses it through
`query_data`. A customer's receipt is not proof of how they paid: a debit purchase came titled «Detalle de transferencia»
on 2026-12-30, and the only thing that told them apart was Transbank's list, at the same minute.

## Saved conciliations and their draft

A conciliation is registered when its statements are read, not when it is
applied. Reading them saves each file as its import
(`save_bank_statement_import_v1`, idempotent per file) and
`open_bank_reconciliation_session_v1` puts the imports in one
`bank_reconciliation_sessions` row — a new one, or the one any of them already
joined, so importing a file again resumes its conciliation. The owner's four
2026 statements are one conciliation of 229 movements.

The session keeps a **draft**: what the operator decided and has not applied,
and what the AI read, for each movement he touched. It is saved 1.2 s after
each change with `save_bank_reconciliation_session_draft_v1` over the
revision the screen last saw; a screen that did not see the last save is
refused (`bank_reconciliation_draft_conflict`) and says so instead of
overwriting. The draft is the client's (`BankReconciliationDraftCodec`,
version 1): keyed by `<file sha256>:<file row id>`, never by the review's
unique ids. A sitting that loaded only some of the conciliation's
statements (July imported again alone) saves what the draft holds for the
others as it was; before 2026-09-19 its next save dropped them. Untouched movements are not saved, so reopening reviews them
against today's ERP and a sale registered since can still be proposed.

«Conciliaciones guardadas» lists the account's conciliations
(`list_bank_reconciliation_sessions_v1`: statements, movements, applied,
pending, decisions not applied, rows the AI read). «Retomar» rebuilds the
review from `bank_statement_rows` — the files are never stored — reviews it
again, and restores a saved decision only while it holds: its operations
exist and no untouched movement took them, a salary is taken as Nómina owes
it today, and a decision today's kernel would refuse (a deposit split into
an expense account) is dropped with the rest. That judgement needs the
account catalog, so «Retomar» and reimporting load the workspace options
**before** restoring the draft (until 2026-09-19 they loaded them after, and
the filter accepted everything it could not check); without them a deposit
split is decided again rather than taken as good. What no longer holds is dropped and counted in a notice. Applying
stays per file and covers only the open rows, so the operator applies what is
sure and «Seguir con los N pendientes» reopens the same conciliation with the
applied rows shown as «Ya conciliado».

A movement a page break split keeps both pages: `source_page_end` (null when
it fits one page). Until 2026-09-19 a row kept one page and required its last
line not to precede the first, so the owner's $700.000 deposit of 11 August
(page 2 line 39 → page 3 line 1) made the whole August statement fail with
`bank_statement_row_invalid` — «Aplicar» included; no import had ever been
saved in production.

## Responsive composition

At 900 logical pixels and above, the workspace uses a bank-row list plus a
contextual split-pane resolver. The resolver keeps the observed date,
description, direction and amount in view while the operator chooses a real
action and fills only its required fields. Below 900, selecting a row opens the
same resolver as a focused in-route step with Back; it never adds a centered
desktop modal or horizontal scroll. S-06 owns searchable ERP operations,
accounts and payment methods, E-01 names status, E-04 owns persistent notices
and F-03 owns every CLP value.
