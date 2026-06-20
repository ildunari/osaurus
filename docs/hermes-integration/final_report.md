# Final Report — Osaurus Hermes Integration

Generated: 2026-06-20T05:46:05Z
Branch: `hermes-integration`

## Result

Hermes is implemented as a first-class Osaurus external agent runtime surface for the completed integration scope:

- Provider/config/preset discovery for Hermes.
- Optional-token Hermes connection flow.
- Model/profile picker exposure for Hermes profiles.
- Basic non-streaming chat via Hermes OpenAI-compatible `/chat/completions`.
- Native Hermes `/v1/runs` client for run submission and SSE streaming.
- Runtime routing so Hermes streaming/tool-capable requests use `/v1/runs` while non-streaming chat remains on `/chat/completions`.
- Stop and approval request helpers for Hermes runs.
- Run lifecycle/progress mapping into existing Osaurus stream sentinel surfaces for reasoning/tool progress.
- Safe read-only capabilities/skills/toolsets inventory calls.
- Focused regression coverage for provider discovery, chat routing, run SSE parsing, lifecycle/progress mapping, approvals, stop, model picker metadata, and read-only inventory decoding.

No live Hermes gateway/config/cron/launchd state was mutated. No real tokens were stored or printed.

## Commits

```text
05deb593 Add Hermes provider discovery slice
9f69f250 Prove Hermes basic chat path
869a654a Add Hermes runs SSE client
f09d7ad6 Route Hermes streaming through runs runtime
27fc1bad Map Hermes run lifecycle progress
99c9f739 Expose Hermes profiles in model picker
417d04f9 Expose Hermes read-only runtime inventory
d95a4279 Use in-memory keychain under SwiftPM tests
3f2c5c2e Stabilize full SwiftPM test suite
1844f14d Finish full-suite test stabilization
e0ddeb97 Make model discovery timeout test deterministic
```

## Verification

### Full package tests

Command:

```bash
OSAURUS_DISABLE_KEYCHAIN_FOR_TESTS=1 \
OSAURUS_TEST_ROOT=/tmp/osaurus-test \
make test
```

Result:

```text
✔ Test run with 3909 tests in 462 suites passed after 54.905 seconds.
```

### App build

Command:

```bash
make app
```

Result: blocked by local signing configuration after the CLI sub-build completed.

Observed blocker:

```text
/Users/Kosta/LocalDev/osaurus/App/osaurus.xcodeproj: error: No signing certificate "Mac Development" found: No "Mac Development" signing certificate matching team ID "4W8QF9VR2F" with a private key was found. (in target 'osaurus' from project 'osaurus')
** BUILD FAILED **
make: *** [app] Error 65
```

This is a machine signing/certificate availability blocker, not an observed Hermes compile/test failure.

## Review lanes

- Codex review lanes were used repeatedly on the Hermes slices and final test-stabilization patches.
  - Found and prompted fixes for duplicate synthetic tool-call ids for repeated same tool names.
  - Found an async-lock reentrancy risk in the initial document-parser test lock; this was replaced with a real async mutex.
- Claude Code review was used successfully on major Hermes slices once an Anthropic key was supplied through 1Password without printing it.
  - Flagged string error truthiness in Hermes tool-completion mapping; fixed.
  - Later small/final Claude invocations were inconsistent due CLI/API-key behavior, so Codex plus focused tests covered those small patches.

## Notes and remaining risks

- Hermes integration is proven with mocked/local test transports, not a live Hermes gateway run. This was intentional to avoid mutating live Hermes gateway/config/cron/launchd state.
- App build still needs a valid local `Mac Development` signing certificate/private key for team `4W8QF9VR2F` to complete `make app` on this machine.
- Safe read-only visibility is implemented for capabilities, skills, and toolsets. Memory/session/cron-goals visibility beyond safe inventory was not broadened into mutating live state.
