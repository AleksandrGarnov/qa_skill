# Reference — the acceptance repo

A separate repo of black-box tests that drive the deployed staging build through its real interfaces.
Separate because QA owns it (no merge into the app repo to add a check), it runs on its own schedule
against any environment, cross-service journeys live in one place, and a flaky E2E test doesn't block
an app PR. The cost: no compile-time link to the app, so drift shows up only as a failing test — which is
why every test names the ticket and item it came from.

## When the project already has one
Use it as it is: its framework, client, fixtures, naming and coverage index. Don't add a second framework.

## When it doesn't — the proposed layout (create only after "ok")
Default stack: **Playwright Test** (one runner for API via the `request` fixture and for the browser),
TypeScript. If the team already writes tests in another stack (pytest + httpx, Jest + supertest), use that.

```
acceptance-tests/
  playwright.config.ts        # baseURL from BASE_URL; E2E_RUN_ID set once per run
  tests/
    fixtures.ts               # freshUser: create via API -> use() -> delete; admin client per call
    test-data.ts              # uniqueEmail(): e2e-<runId>-w<worker>-<random>@example.test
    <area>/<TICKET>.spec.ts   # one describe per ticket; one test per manifest item
    run.teardown.ts           # sweep this run's leftovers by prefix (crashed workers)
  COVERAGE.md                 # ticket | item | test | status (auto / partial / manual: reason)
  .env.example                # names only: BASE_URL, TEST_USER_PASSWORD, ADMIN_TOKEN — never values
  .github/workflows/acceptance.yml
```

## Conventions every generated test follows
- **Name:** `<TICKET> #<item>: <what the item checks>` — a failure points back to the manual check.
- **Data:** each test creates what it changes through the API and deletes it after (fixture teardown runs
  on failure and timeout); unique values from run id + worker + random; assert on your own records, never
  on totals. Read-only reference data may be shared.
- **Assertions** carry the rule: `expect(res.status(), await res.text()).toBe(409)` plus a message naming
  the AC or rule for every domain assertion.
- **Secrets** come from the environment / CI secrets. `.env` is git-ignored; only `.env.example` with
  names is committed.
- **Admin tokens** go on each admin request, not into shared headers the browser would also send.
- **No fixed sleeps** — wait for a response, a status, or a locator condition.

## Running it
- **After each staging deploy** (a webhook or a scheduled job) against `BASE_URL`, and on demand.
- **Optional pre-merge gate:** the app repo's CI can call it post-deploy (`workflow_call`) — introduce only
  when the suite has been stable for a while; a flaky gate trains people to ignore red.
- **Never against production.** The config refuses to start when `BASE_URL` matches the production host
  the project names.

> Sources: Playwright docs (request fixture, fixtures with `use()`, `parallelIndex` vs `workerIndex`,
> teardown projects); Blendra, *Playwright Test Data: Seed, Isolate and Clean Up* (2026); qa.tech,
> *Test Data Management for End-to-End Tests*; separate-repo shape from the project's own
> autotest-bridge design note.
