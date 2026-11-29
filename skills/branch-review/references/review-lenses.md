# Review lenses

Checklists handed to a `general-purpose` reviewer subagent (branch-review step 2). Pick the lenses the
diff actually touches — **applicability first**: a lens with no matching code is marked `n/a`, never forced
into a finding. A lens line is a place to look, not a finding; a finding still needs `file:line`, a trigger,
and the evidence step 3 asks for.

## Always (code pass)

**Silent failure** — an error turned into something that looks like success.
- Empty `catch`/`except: pass`/`rescue` with no body; `.catch(() => {})`; Go `_ = err` / empty `if err != nil {}`.
- Log-and-continue: the error is logged, then execution proceeds as if the operation succeeded.
- Returning `null` / `[]` / `0` / `false` from a catch, so the caller can't tell "empty" from "failed".
- `??` / `||` / `dict.get(k, default)` / `switch` default that masks an unknown variant or a real failure.
- Fallback to another provider / tier / cached value with no signal to the caller (silent downgrade).
- Retry that exhausts attempts and returns normally; timeout or rollback path that isn't observable.
- Resource left open on the error path (no `finally` / `with` / `defer`); cause dropped when re-wrapping.
- OK when the code says why (a comment in or above the catch) or the contract defines the neutral value.

**Tests in the diff** (changed or added test files — review them as executable code).
- An assertion that passes on a wrong result (asserts the mock, asserts truthiness of a non-empty error object, snapshot of a broken state).
- Async assertion without `await`/`return` (`expect(p).resolves…`, un-awaited `assertThrows`) — it can't fail.
- Changed behaviour with no negative / boundary case; a helper test standing in for the real entry point.
- Missing coverage is a **coverage gap**, not a defect — unless it masks a separately shown defect.

**Boundary sweep** — only when caller-controlled or variable-size input drives the change.
- Input with no upper bound reaching a whole-buffer copy, a parse/decode that expands (zip, base64, JSON depth), or an unbounded loop.
- Regex on user input with nested quantifiers (catastrophic backtracking / ReDoS).
- URL- or route-driven behaviour: compare direct load with client-side navigation; vary path, query, hash, locale and trailing slash **one at a time**; check that dependent state/metadata refreshes on a query-only change.
- Pagination / cursor that may never terminate or re-reads the same page; an early `return` that skips a required side effect.

**Partial refactor** — the diff applies one change across many similar places (a new parameter, a renamed
field, a new guard, a changed signature).
- List every call site / sibling handler (the `blast-radius.sh` caller list when step 1 produced one) and check
  each got the same change. 8 of 9 updated is a finding on the 9th, with its `file:line`.
- A default value added so untouched callers still compile hides the miss — check those callers too.

**External contract** — a field, unit, status or id format that is sent to or parsed from a third party
(payment provider, partner API, webhook producer) changed (`id` ↔ `uuid`, major ↔ minor units, a renamed or
newly required field). The counterparty's side is outside the diff, so reading can't prove or refute it:
list it under `Unverified hypotheses` with `missing: provider docs or a recorded request/response showing the
new format` — never as clean, and never scored away for being unverifiable from the code.

## By domain (only when the diff touches it)

Code-side lenses; the matching runtime checks are the test-iteration domain packs of the same name
(`data-migrations`, `payments`, `background-jobs`).

- **Migrations** — review the generated SQL, not only the model diff. Two heads / a `down_revision` (or
  dependency) pointing at a revision the base branch doesn't have, so `upgrade head` fails after merge;
  an edited or deleted migration that may already be applied somewhere; a NOT NULL column added to a populated
  table without a server-side default (an ORM-level `default=` isn't in the DDL); a column dropped or renamed
  while the previous release still reads it (rolling deploy — needs expand/contract); `downgrade` missing or
  not the inverse of `upgrade`.
- **Money** — `float` / `double` / JS `number` arithmetic on amounts instead of decimal or integer minor
  units; a hard-coded `× 100` / `÷ 100` (zero-decimal currencies such as JPY/KRW, three-decimal such as KWD);
  rounding with no stated mode or at the wrong step (round once, at the boundary); a balance read-modify-write
  with no row lock, optimistic version or atomic `UPDATE … SET balance = balance - x`; crediting the requested
  amount where the provider reports the amount actually paid.
- **Queues / async jobs** — a consumer whose side effect repeats on redelivery (at-least-once is the default
  for Kafka/RabbitMQ/SQS): no dedup key, or the key recorded outside the transaction that applies the effect;
  a poison message retried forever with no attempt cap / dead-letter path; ack before the work is committed;
  a fire-and-forget task (`asyncio.create_task` with no kept reference, a promise not awaited) whose
  exception is never observed; `gather` without `return_exceptions`/TaskGroup where one failure should not
  hide the others; a blocking call inside async code.

## By stack (only for the stacks in the diff)

- **TypeScript** — `as T` / `!` are compile-time only: untrusted query/body/header cast to a closed union or enum with no runtime validator on that route is a contract bypass. Narrowing of `null`/`undefined` and discriminated unions; exhaustive `switch`; async rejection and cancellation propagate.
- **React** — hook dependency lists and stale closures; effect cleanup and async races (response for an old id lands after the id changed); state reset when the resource identity changes; controlled vs uncontrolled props; accessibility of changed interactive elements.
- **Ruby** — nil/false truthiness; bang methods that return `nil` when nothing changed (`gsub!`, `uniq!`); `rescue`/`ensure` scope; identify the real ORM from the repo (ActiveRecord: query composition, eager loading, callback/transaction order; Sequel: dataset materialization). Sidekiq: argument serialization, retry idempotency.
- **Python** — `None` vs falsy (`0`, `""`, `[]`); mutable default arguments; `asyncio` cancellation/timeout and cleanup; broad `except Exception` hiding a different error; model validation/serialization at the boundary.
- **Mobile (React Native / native)** — app lifecycle (background/resume), deep links and navigation state, permission denial paths, native-module/bridge contracts, iOS/Android divergence. JS/unit evidence doesn't prove device behaviour — say so.

## Security pass

Authentication, authorization (object-level: can user A reach B's record by id?), input validation,
secrets and sensitive data in logs/responses, webhooks (signature, replay), payments, dependency changes.
A security finding on a fallback that swallows an auth/permission error belongs to both lenses — report it once.
