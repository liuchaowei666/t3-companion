# Upstream Sync Baseline

This native HarmonyOS ArkUI client is maintained independently (not a fork or WebView wrapper of upstream T3 Code).
When syncing upstream updates from `pingdotgg/t3code`, only **protocol, auth, message-shape, and local SQLite contracts** need review.

## Current Baseline

- **Repository:** `https://github.com/pingdotgg/t3code`
- **Aligned Commit:** `c7403f2170781dcc705e479ee77d05597cdfb6c9`
- **Audited on 2026-12-28** across [116 commits since the previous baseline](https://github.com/pingdotgg/t3code/compare/0a80af2b16242e776d7be9e2def17f7eb995e632...c7403f2170781dcc705e479ee77d05597cdfb6c9).

GitHub's comparison stopped at 300 files. Comparing both complete Git trees identified the only change under `packages/contracts` in `src/environment.ts`.

| Area | Status | Finding |
| --- | --- | --- |
| Contracts and push | already compatible | `repositoryGroupingKeyOf` accepts a narrower input shape with unchanged behavior. [RelayAgentAwarenessPlatform](https://github.com/pingdotgg/t3code/blob/c7403f2170781dcc705e479ee77d05597cdfb6c9/packages/contracts/src/relay.ts) still lists only `ios` and `android`. Official Relay has no HarmonyOS push support. |
| Relay DPoP and Connect | already compatible | Connect checks for replay before minting and spends the proof after the host responds. Each native attempt signs a fresh proof with a UUID `jti`, within the new 255-character limit. |
| Environment authentication | already compatible | Nonrenewable Connect sessions now last 50–60 minutes per proof key. The client uses returned `expires_in` and checks credential expiry. |
| Host requests and activity publishing | N/A server-only | Approver ownership, address caching and overload responses for activity publishers leave native Connect requests unchanged. |
| EventSink, ProjectionStore and ThreadMessageIntake | N/A server-only | Completion ordering, archived queries, malformed JSON handling and attachment cleanup leave the event columns and `run.updated` / `runtime-request.updated` payloads used by `relay.py` unchanged. |
| Mobile and Nitro outboxes | already compatible | Background connections, local persistence and post-delivery cleanup change no dispatch fields. Native retries reuse command and message IDs and reconcile by user message ID. |

## Module Mapping

| Upstream Area | Local File(s) | What to Check |
| --- | --- | --- |
| Orchestration v2 HTTP / WS routes & payloads | `entry/src/main/ets/T3.ets`, `entry/src/main/ets/EnvironmentSession.ets`, `entry/src/main/ets/LiveUpdates.ets` | `shell`, `thread.*`, `message.dispatch`, `runtime-request.respond`, `turnItems`, model option keys |
| T3 Connect Relay / DPoP / Clerk auth | `entry/src/main/ets/Relay.ets`, `entry/src/main/ets/ConnectAuth.ets`, `entry/src/main/ets/Dpop.ets`, `entry/src/main/ets/ClerkAuth.ets`, `entry/src/main/ets/ClerkFrontendAuth.ets` | `/v1/client/dpop-token`, `/v1/environments`, JWT template, `RelayAgentAwarenessPlatform` (check if HarmonyOS push is added) |
| Message formatting & deep links | `entry/src/main/ets/MessageText.ets`, `entry/src/main/ets/components/MarkdownView.ets` | `delegatedCompletion`, `t3-thread://` URL format, wrapper tags |
| Local SQLite event store | `relay.py` | `statev2.sqlite` tables, columns, and event types |

## Sync Workflow

1. Run the read-only upstream check:
   ```powershell
   .\scripts\check-upstream.ps1 -Base c7403f2170781dcc705e479ee77d05597cdfb6c9
   ```
2. Review any changed contract/relay/orchestration/auth files reported by the script.
3. Update the matching ArkTS module(s) and contract tests under `tests/`.
4. Run full verification:
   ```powershell
   node --test tests/*.test.mjs
   python -m unittest discover -s tests
   .\scripts\build-install.ps1 -Build -Sign -Install -Target 127.0.0.1:5555
   ```
5. Update the **Aligned Commit** SHA and the `-Base` argument in this file.
