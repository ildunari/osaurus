# Task Spec — Osaurus Hermes Integration

Read `docs/HERMES_INTEGRATION_PLAN.md` first. Implement Hermes as a first-class Osaurus external agent runtime using the Super Auto Research loop.

## Objective

Build and verify a full Hermes integration in Kosta's Osaurus fork on branch `hermes-integration`.

## Non-goals

- Do not mutate live Hermes gateway/launchd/cron/config state.
- Do not use dashboard/TUI internals as the primary bridge.
- Do not merge Osaurus and Hermes memory/identity silently.
- Do not submit upstream PR without Kosta's explicit approval.

## Success criteria

- Hermes provider/runtime can be configured.
- Hermes profiles/models can be discovered.
- Hermes-backed agent option appears in Osaurus UX.
- Basic chat works.
- Native `/v1/runs` streaming works.
- Stop, errors, tool progress, and approvals are surfaced when implemented.
- Tests/build pass or blockers are crisply documented.
- Branch is committed and pushed to `origin/hermes-integration`.

## Required verification

Start with baseline tests. For each slice, run the smallest meaningful Swift tests, then a broader suite before final. Prefer:

```bash
OSAURUS_DISABLE_KEYCHAIN_FOR_TESTS=1 OSAURUS_TEST_ROOT=/tmp/osaurus-test make test
```

Record failures in `state/iteration_log.jsonl` with exact command and shortest useful excerpt.
