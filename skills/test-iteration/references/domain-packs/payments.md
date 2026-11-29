# Pack — Payments

Pull when the change touches charge/capture/refund/payout, the transaction state machine, or gateway webhooks. Payment flows are **state machines**, and most suites test only `success` — the bugs live in retries, async webhooks, and refunds. Almost every item here is `runtime` → close it on an **observed ledger/state line**, never on a green mocked test.

## State machine
- [ ] Every transition is reachable and correct: `initiated → processing → authorized → captured → settled`, plus `failed / reversed / refunded / partially-refunded / disputed / expired` → state persists, no zombie `processing`
- [ ] Timeout while `processing` → resolves to a defined state (not stuck), can be safely re-initiated
- [ ] Partial settlement / split → unsettled portion is queued/returned, never silently dropped

## Idempotency & retries
> How to make these land (parallel burst, the four idempotency-key replays, retry after an ambiguous timeout, webhook redelivery): [concurrency-techniques.md](../concurrency-techniques.md).
- [ ] Same `Idempotency-Key` resubmitted after a client timeout → returns the original result, **no second charge** (observe: one ledger entry, not two)
- [ ] Idempotency-key collision (two *different* requests, same key) → surfaced as an error, not a silent wrong-charge
- [ ] **Processor-side** retry of a request you already processed → handled as a duplicate, not a new charge

## Webhooks (async — assume delayed, duplicated, out-of-order)
- [ ] Same event delivered twice (handler returns 5xx then gateway retries) → **idempotent on event-id**: one fulfilment, one inventory move, one email
- [ ] Refund webhook arrives **before** its payment webhook → queued/handled gracefully, not crashed
- [ ] Invalid webhook signature → rejected
- [ ] Webhook delivery within SLA after a state change (observe latency)
- [ ] Every status the provider documents (incl. intermediate/unknown ones) maps to a handled state → an unmapped status isn't rejected with 4xx (the provider keeps retrying, the payment hangs) and isn't coerced to success; it lands in a defined pending/review state
- [ ] Rejected webhook (bad signature, unknown status) → judge it by the payment's state and balance afterwards, not by a log line — a rejection may leave no trace in the logs
- [ ] Invalid / unknown operation id in a webhook or status request → a 4xx with a clear error, not a 500
- [ ] A webhook that finalizes a payout (e.g. `PENDING → PAID`) when the funds were never debited, or a failure webhook that returns funds that were never taken → balance stays correct (no money from nothing)

## Provider response handling
- [ ] Every success code the provider documents (e.g. `201 Created`, `202 Accepted`, not only `200`) is treated as success → a documented success read as a failure triggers a refund/retry and **pays twice**
- [ ] Ambiguous outcome (timeout, unknown/pending code) → treated as pending and re-queried with the same idempotency key, never shown as a failure or re-sent as a new payment
- [ ] Signature computed the same way on the outgoing and incoming paths (same field order, encoding, number formatting) → a real provider request verifies, not only your own synthetic one

## Refunds
- [ ] Multiple partial refunds against one transaction → cumulative amount tracked, can't exceed the original
- [ ] Refund against an already fully-refunded transaction → fails with a clear error
- [ ] Refund preserves original transaction id, merchant reference, reason code

## Money & auth
- [ ] Currency-conversion rounding: fractional cents/paise accumulate correctly across transactions
- [ ] Major ↔ minor units per currency exponent (ISO 4217 plus the provider's exceptions): a zero-decimal currency (JPY, KRW) isn't sent ×100, a three-decimal one (KWD) isn't truncated, a fractional amount in a whole-unit currency is rejected → observe the amount in the provider request and in the ledger, not only the UI
- [ ] Under/over-payment: the credited amount is the amount the provider reports as **actually paid**, not the amount requested → pay a different amount where the method allows it and compare the ledger line
- [ ] Withdrawal: the moment funds are debited (at request vs. at approval) is known and the balance at each step matches it; a rejected/cancelled withdrawal returns exactly what was debited, once
- [ ] 3DS2 / SCA: both frictionless and challenge flows complete; declined challenge → no charge
- [ ] Declines covered: insufficient funds, expired card, AVS mismatch, CVV mismatch → correct state + message
- [ ] Reconciliation: gateway ledger == your internal ledger (0 discrepancy)

> Sources: DeviQA payment-gateway/transaction-accuracy testing; Vellix fintech payment edge cases; OlloPay integration checklist; provider docs on minor units and under/over-payment (Finscale, monogatepay) and on unknown-status handling (Waffo); zero-decimal ×100 incidents (hibug.me, terminalstate.dev upstream fixes); bug classes observed in a live provider-integration QA run (`hereisnick7/qa-payment`).
