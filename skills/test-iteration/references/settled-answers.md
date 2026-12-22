# Reference — settled answers (`qa-settled.md`)

A PO/dev answer that defines **how the product works** — not how one ticket works — is asked once.
`<test-docs-path>/qa-settled.md` keeps those answers across tasks so the next run's interview
(`qa-interview` recon) treats them as Settled instead of asking again, and cites them as the
`Expected source` of the items they shape.

## What goes in

- **Oracle / rule** — "refund cap is per order, not per user"; "fees are rounded half-up, once, on the total".
- **Boundary** — "0 is a valid amount, null is not"; "a 3-decimal currency is never offered".
- **Out-of-scope** — "partial refunds are never automated; support does them by hand".
- **Environment fact** — "staging provider X never sends the `expired` callback; that path is checked in logs".

Not in: anything specific to one ticket's change (it stays in that manifest's `### Clarifications`),
guesses, or answers nobody confirmed.

## Format

```markdown
# QA settled answers — <project>

| Component | Question | Answer | Who | When | Source run |
|-----------|----------|--------|-----|------|------------|
| refunds | Is the refund cap per order or per user? | Per order. | PO (Anna) | 2026-11-12 | SHOP-412 / run-02 |
| wallet | Is amount 0 valid on deposit? | Rejected with 422; null too. | dev (Ivan) | 2026-10-03 | SHOP-388 / run-01 |
```

## Rules

- **Who and when are required.** An answer with no owner is a guess.
- **Contradiction wins a question, not a silent pick.** If the current ticket or diff contradicts a row,
  the interview asks, quoting both; the answer replaces the row (keep the old one struck through with the date).
- **Written by `qa-learn` after approval** (from manifests' `### Clarifications`), or by the run itself
  when a PO/dev states a product rule — always with the user's "ok", like the other learning stores.
