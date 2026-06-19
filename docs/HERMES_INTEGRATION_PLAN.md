# Hermes Integration Plan for Osaurus

Status: planning artifact for branch `hermes-integration` in Kosta's fork `ildunari/osaurus`.

Fork/checkout:

- Local repo: `/Users/Kosta/LocalDev/osaurus`
- Branch: `hermes-integration`
- Origin fork: `https://github.com/ildunari/osaurus.git`
- Upstream: `https://github.com/osaurus-ai/osaurus.git`
- Starting upstream commit: `1fcd70e4 fixed issue with relay not showing errors (#1604)`

## Goal

Make Hermes a first-class Osaurus agent runtime option. A user should be able to open Osaurus, add/connect Hermes, choose a Hermes profile such as GPT/Coding/Browser Agent, chat with it, stream output, see tool/approval/session state, and progressively use Hermes-specific features without leaving the Osaurus UX.

This is not just “add an OpenAI-compatible endpoint.” Hermes should appear as an external agent runtime with profiles, tool surfaces, memory/skills, files/artifacts, cron/goals, and safe gateway controls surfaced in layers.

## Product shape

Recommended top-level UX: **External Agent Runtime → Hermes**.

Primary flow:

1. `Agents → Add Agent → Connect Hermes`.
2. Enter Hermes API Server URL and token, or pick a local/default preset if available.
3. Osaurus probes `/v1/capabilities`, `/v1/models`, `/v1/skills`, and `/v1/toolsets`.
4. User picks a Hermes profile/runtime: GPT, Coding, Browser Agent, Bookie, etc.
5. User chooses capability policy: chat only, tools visible, tools executable, approvals, memory/skills, cron/goals.
6. Osaurus creates/saves a Hermes-backed agent whose default model/runtime points to that Hermes profile.
7. Chat view streams Hermes runs and shows tool progress/approvals in native Osaurus UI.

Do **not** silently merge Osaurus memory/identity with Hermes memory/identity. Present Hermes memory/skills as owned by Hermes unless a later import/sync design is explicit and reversible.

## Architecture decisions

### Use Hermes API Server as the bridge

The safest integration surface is Hermes' API Server adapter, not the private dashboard/TUI WebSocket.

Primary endpoints:

- `GET /health`, `GET /v1/health`
- `GET /v1/capabilities`
- `GET /v1/models`
- `POST /v1/chat/completions` for basic OpenAI-compatible chat
- `POST /v1/responses`, `GET /v1/responses/{id}`, `DELETE /v1/responses/{id}` for responses-style compatibility
- `POST /v1/runs` for long-running Hermes agent turns
- `GET /v1/runs`, `GET /v1/runs/{id}`
- `GET /v1/runs/{id}/events` for SSE progress stream
- `POST /v1/runs/{id}/stop`
- `POST /v1/runs/{id}/approval` with `choice: once|session|always|deny`
- `GET /v1/skills`, `GET /v1/toolsets`
- `GET /api/sessions`, `GET /api/sessions/{id}/messages`, `/fork`, `/chat`, `/chat/stream` if session UI needs deeper integration
- `/api/jobs/*` only in later cron/goals phase

Use `X-Hermes-Session-Id` for transcript continuity and `X-Hermes-Session-Key` for stable longer-term scope when the UX needs persistence across Osaurus launches.

### Avoid dashboard internals as the core bridge

Dashboard/TUI routes such as `/api/ws`, `/api/pty`, `/api/pub`, `/api/events`, and dashboard auth/session-token surfaces are admin/UI internals. They are useful for diagnostics or “open in Hermes,” but not as the main Osaurus transport.

### Treat Hermes tools as server-side execution

When Hermes runs tools, they execute on the Hermes host/profile, not inside Osaurus' sandbox. Osaurus must display this clearly and gate high-risk actions with approvals. Do not pretend Osaurus sandbox controls apply to Hermes terminal/browser/file tools.

## Osaurus integration seams

Based on repo inspection, likely files/modules:

- `Packages/OsaurusCore/Models/Configuration/RemoteProviderConfiguration.swift`
  - Add `RemoteProviderType.hermes` or equivalent.
  - Add Hermes-specific provider configuration fields: base URL, token reference, profile/session key, capability policy.

- `Packages/OsaurusCore/Models/Configuration/ProviderPresets.swift`
  - Add a Hermes preset/card with sane defaults and setup copy.

- `Packages/OsaurusCore/Managers/RemoteProviderManager.swift`
  - Add Hermes probe/test connection.
  - Cache Hermes model/profile discovery.
  - Surface Hermes models/profiles into model picker items.

- `Packages/OsaurusCore/Services/Provider/RemoteProviderService.swift`
  - Add Hermes request construction.
  - Implement `/v1/runs` streaming as the preferred path.
  - Fall back to `/v1/chat/completions` only for basic chat compatibility.
  - Parse SSE events for token deltas, tool events, approval requests, final status, errors.

- `Packages/OsaurusCore/Managers/Model/ModelPickerItemCache.swift`
  - Ensure Hermes provider/profile entries appear as their own section/tab.

- `Packages/OsaurusCore/Models/Agent/Agent.swift` and `Packages/OsaurusCore/Managers/AgentManager.swift`
  - Route selected Hermes-backed agents by default model/provider id.
  - Preserve Osaurus agent customization while showing Hermes profile ownership.

- `Packages/OsaurusCore/Managers/RemoteAgentManager.swift`, `RemoteAgent.swift`, `RemoteAgentViews.swift`
  - Consider later phase if Hermes should be a true remote agent pairing target rather than provider/runtime only.

- UI settings/views around provider edit sheets, model picker, agent creation, chat tool/progress panels, approvals, diagnostics.

## Implementation phases

### Phase 0 — Auto-research scaffold and baseline proof

Deliverables:

- Create durable task state under `docs/hermes-integration/` or `~/.hermes/shared/auto-research/osaurus-hermes-integration/`.
- Record architecture findings, decisions, and proof logs.
- Run baseline tests before edits.

Commands:

```bash
cd /Users/Kosta/LocalDev/osaurus
OSAURUS_DISABLE_KEYCHAIN_FOR_TESTS=1 OSAURUS_TEST_ROOT=/tmp/osaurus-test make test
```

If full `make test` is too slow or blocked, run targeted Swift package tests and record the blocker.

### Phase 1 — Hermes provider/runtime MVP

Goal: Hermes appears as a connectable provider/runtime and can do basic chat.

Tasks:

- Add `RemoteProviderType.hermes`.
- Add Hermes preset and setup UI copy.
- Store base URL/token/profile safely using existing provider credential patterns.
- Implement connection test against `/health` + `/v1/capabilities`.
- Implement model/profile discovery from `/v1/models` and/or capabilities.
- Route basic chat through `POST /v1/chat/completions` first if that gets faster green tests.
- Add unit tests for config encode/decode, provider preset, URL building, auth header, discovery, failure messages.

Acceptance:

- Hermes connection can be saved.
- A Hermes-backed model/profile appears in model picker.
- A chat request reaches Hermes in tests using mocked transport.
- No real secrets committed.

### Phase 2 — Native Hermes run streaming

Goal: use Hermes as an agent runtime, not just a model endpoint.

Tasks:

- Implement `POST /v1/runs` request path.
- Implement `GET /v1/runs/{id}/events` SSE parser.
- Map events to Osaurus chat streaming model: text deltas, tool progress, final message, error, cancelled, approval required.
- Implement stop via `POST /v1/runs/{id}/stop`.
- Preserve session continuity with `X-Hermes-Session-Id` / `X-Hermes-Session-Key`.

Acceptance:

- Mocked SSE tests cover text, tool event, approval event, error, stop.
- Chat UI can show Hermes progress without blocking.
- Reconnect/status polling has a sane path after app relaunch or stream interruption.

### Phase 3 — Agent switch UX

Goal: Hermes profiles feel like first-class agent choices.

Tasks:

- Add Hermes setup card to provider/settings UI.
- Add Hermes profile picker in agent creation/edit flow.
- Show badges: `Hermes GPT`, `Hermes Coding`, `Hermes Browser Agent`, etc.
- Add capability toggles: chat, server-side tools, approvals, memory/skills visibility, cron/goals visibility.
- Add “Open in Hermes” / “Open dashboard” escape hatch where available.

Acceptance:

- User can create an Osaurus agent backed by a Hermes profile.
- Switching between Osaurus/local models and Hermes-backed agents is obvious.
- UI clearly says Hermes tools run on the Hermes host/profile.

### Phase 4 — Tools, approvals, skills, memory visibility

Goal: expose Hermes power without collapsing safety boundaries.

Tasks:

- Display Hermes `/v1/toolsets` and `/v1/skills` as read-only capability inventory first.
- Map approval events to native Osaurus approval UI.
- Send approval choices back to `POST /v1/runs/{id}/approval`.
- Show tool progress/results in chat timeline.
- Surface Hermes memory/session state as “Hermes-owned context,” not merged Osaurus memory.

Acceptance:

- Approval test proves `once`, `session`, `always`, and `deny` mapping.
- Tool progress is visible and does not leak secrets in logs.
- User-facing copy distinguishes Osaurus memory from Hermes memory.

### Phase 5 — Files/artifacts/session interop

Goal: support useful Hermes outputs and continuity.

Tasks:

- Link or preview Hermes-generated artifacts where Hermes API exposes safe handles.
- Support session listing/deep links if `/api/sessions` is enabled.
- Add “continue in Hermes” and “continue in Osaurus” handoff patterns.
- Keep file access explicit. Do not grant Osaurus file picker scope to Hermes implicitly.

Acceptance:

- Artifact links open safely.
- Session metadata loads without requiring dashboard internals.
- No arbitrary file upload path unless Hermes API explicitly supports it safely.

### Phase 6 — Goals/cron and advanced Hermes controls

Goal: optional power-user integration.

Tasks:

- Show active `/goal`/run state if Hermes API exposes it.
- Add bounded cron/job read UI from `/api/jobs/*`.
- Add run/stop controls only after approval/safety review.
- Do **not** expose gateway restart from Osaurus by default.

Acceptance:

- Read-only job/goal status works.
- Mutation controls are permission-gated.
- Gateway/service restarts are omitted or require explicit admin mode.

### Phase 7 — Live proof and packaging

Goal: produce a working app build and proof artifacts.

Tasks:

- Run unit tests.
- Run `make app` or equivalent build.
- Launch app with keychain disabled where possible.
- Connect to local Hermes API Server test profile or a mocked local server.
- Record proof: screenshots/logs, request/response transcript with secrets redacted, test output.

Acceptance:

- App builds.
- Hermes connection test passes.
- Chat/run stream works against either a live local Hermes API Server or a faithful mock.
- Branch is committed and pushed to `origin/hermes-integration`.

## Super Auto Research operating model

Use the full `super-auto-research` skill for the whole project, not only mapping.

State location:

```text
/Users/Kosta/LocalDev/osaurus/docs/hermes-integration/
  state/task_spec.md
  state/progress.json
  state/findings.jsonl
  state/directions_tried.json
  state/iteration_log.jsonl
  logs/work.jsonl
  logs/orchestrator.jsonl
  artifacts/
  subagents/
  final_report.md
```

Each burst must:

1. Reload the plan and state files.
2. Pick a new direction or milestone.
3. Use focused Codex/Claude/subagent lanes where useful.
4. Record findings/evidence in state files.
5. Implement only the next coherent slice.
6. Run targeted tests.
7. Commit passing slices.
8. Stop/pivot after repeated failures.

## Required lanes

Use these lanes deliberately:

- **Super Auto Research orchestrator**: owns state files, progress, pivot rules, evidence ledger, final report.
- **Codex implementation lane**: Swift changes, API client, tests, build fixes, commits.
- **Claude Code reviewer lane**: architecture/UX/security review after each major phase if authenticated and available.
- **Hermes mechanic lane**: verifies Hermes API behavior against local docs/source; no gateway restarts from chat-controlled sessions.
- **UI polish lane**: reviews agent switch UX and copy before calling UI done.
- **Codex final verifier**: runs tests/build and reviews diffs before completion.

If Claude CLI is unavailable or unauthenticated, record the blocker and use Codex/native Hermes reviewer lanes instead; do not stall the whole project forever.

## Safety rules

Allowed without more input:

- Create/edit files in `/Users/Kosta/LocalDev/osaurus`.
- Create branches, commits, and push to Kosta's fork branch `origin/hermes-integration`.
- Run local builds/tests.
- Use mocked servers and read local Hermes source/docs.
- Start short-lived local mock servers for tests.

Not allowed without explicit input:

- Merge to upstream or open/submit PR as final public proposal.
- Change live Hermes gateway/config/cron/launchd state.
- Restart Telegram/Discord/webhook/Mini App gateways.
- Store or reveal real tokens.
- Send real external messages or run destructive file operations outside the repo.
- Expose Hermes dashboard/admin routes as the main integration surface.

## Verification checklist

Before final “done”:

- `git status --short --branch` clean except accepted generated artifacts.
- Tests pass or blockers recorded with shortest failing excerpt.
- Provider config tests pass.
- Hermes API client tests pass.
- SSE parser tests pass.
- Model picker/agent selection tests pass.
- Approval mapping tests pass if approvals are implemented.
- `make test` or repo-approved equivalent passes.
- App build succeeds or build blocker is documented.
- Final report exists at `docs/hermes-integration/final_report.md`.

## First concrete implementation slice

The first slice should be intentionally small:

1. Add Hermes provider type/config/preset.
2. Add a `HermesAPIClient` or equivalent isolated client with mocked transport tests for health/capabilities/models.
3. Make Hermes show in provider settings/model discovery without touching chat streaming yet.
4. Commit that slice.

Only then move to `/v1/runs` streaming.
