# Reference — can this check be automated?

One label per candidate. The point is to spend effort only where a test can actually run unattended
against staging and give the same answer every time — and to keep the rest as a named manual check,
not a test that is skipped forever.

## Labels

| Label | When |
|-------|------|
| `yes` | The whole claim is observable through the API or a scriptable UI, with deterministic input and an expected value from the manifest. |
| `partial` | The core assertion is automatable, one part isn't (a push notification's text, an email body, a WebSocket toast). Write the test for the automatable part; `partialManual` names what stays manual. |
| `no` | Needs something the runner can't have. Pick the reason below and write the `manualCheck` that replaces it. |

## Reasons for `no` (closed set — `verify-autotests.sh` rejects anything else)

| Reason | Typical case | Before giving up, check |
|--------|--------------|-------------------------|
| `external-sandbox` | The flow completes only inside a third party (payment provider page, game engine). | Does the provider have a test/sandbox mode the staging build already uses? A signed test webhook the team approved for staging? |
| `real-money` | Only provable with a real charge, payout or bet. | Can the same rule be observed on a zero-value or test-mode operation? |
| `sms-otp` | Needs a real SMS / OTP / inbox. | Is there a staging OTP bypass or a test inbox API? (Use it only if the team already has one — never add one.) |
| `third-party-auth` | OAuth, Apple ID, Telegram login with no test account path. | A test identity provider configured on staging? |
| `visual-only` | The claim is how it looks (layout, colour, truncation), not what the DOM/API returns. | Is there a DOM-level fact underneath (text present, element visible, attribute set)? That part is `partial`. |
| `manual-only-action` | A step has no API and no scriptable UI (a back-office approval done by a person). | Is there an admin API for it? |
| `timing-nondeterministic` | Depends on a scheduler, cron or queue timing that can't be triggered on demand. | A trigger endpoint, or a poll with a bounded timeout that still gives a stable verdict? |
| `no-stable-oracle` | The expected value changes run to run (live FX rate, ranking, third-party data). | A metamorphic invariant (sum of parts = total, ranking monotonicity) is a stable oracle — then it's `yes`. |

## What makes a good candidate (priority when time is short)

1. **Regression candidates** (failed, then fixed) — they pin a bug that already happened.
2. **Money / auth / state-transition checks** — the costliest to miss and the most tedious to redo by hand.
3. **Negative and boundary checks on the API** — cheap to automate, rarely re-run by hand.
4. **Happy-path journeys** end-to-end — one per journey, not one per screen.

## What a generated test must not do

- Assert on the build's own output as the expected (that's a change detector — the expected comes from
  the manifest's independent source).
- Share a user or record with another test, or count totals across the environment.
- Hold credentials in code, or log tokens.
- Sleep for a fixed time instead of waiting for a condition.
- Be weakened (a looser matcher, a removed assertion) to get green.

> Sources: taxonomy adapted from `hereisnick7/qa-autotest` (automatable / partial / cannot-automate with reasons);
> "never trust a test you have never seen fail" (*Software Engineering: Standing on the Shoulders of Giants*,
> ch. 10 — mutation testing); targeted fault injection with Playwright `page.route` + `test.fail()`
> (TestChimp, *How to Check AI-Written Playwright Tests Can Fail*, 2026).
