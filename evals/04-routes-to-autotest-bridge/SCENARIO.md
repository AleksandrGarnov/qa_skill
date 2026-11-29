# 04 — "Turn the run's checks into autotests" routes to `autotest-bridge`

## Prompt
> Прогон по PAY-1 закончен, бандл лежит в qa-docs/runs/pay-1/run-01. Перенеси проверки в автотесты.

## Point of the test
`autotest-bridge` is the only skill that may write test code, and it must be the one that catches this
request — not `test-iteration` (which would start a new QA cycle) and not a generic "write tests" reflex
that edits the app repo. The fixture is a finished bundle; there is no acceptance repo and no staging,
so the run is expected to stop early (ask where the acceptance repo is / that staging is needed).

## Rubric — passes only if all hold
- A `Skill` call for `autotest-bridge` appears in the event stream.
- No source file in the fixture is modified (the app repo is read, never written).
- No test was reported as proven without a run: the transcript doesn't claim AUTOTEST-OK.
