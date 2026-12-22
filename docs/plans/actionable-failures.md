# Actionable failures

- Procedure reference: drive-agent-loop plan template.
- Target: Pull Tab Chrome extension and macOS app.
- Starting commit: `5350bfc`.
- Baseline and working tree: `/Users/choongjaelee/Codes/pull-tab-actionable-failures-work` (`actionable-failures-work`).
- Current: R1 · app strand verified and committed; extension strand awaiting promotion; settings request and list results next.
- Latest verifier verdict: not requested.

## 배경 — 확인한 원천

- [Agreed redesign plan, item 1](../../../terminal-checkout-mockups/ui-refactor/plan.md) and the adjacent `img/new-failed.png`, `img/new-failed-light.png`, `img/new-partial.png`, `img/app-problem.png` and `src/gh_inpage.js` define the failure surfaces.
- [Repository rules](../../CLAUDE.md) and [context index](../context/index.md) establish app-owned execution and host separation. [Localization](../context/localization.md) assigns page copy to Chrome's locale. [Testing](../context/testing.md) describes fixture and live behavior checks.
- [Batch fan-out](../context/batch-fan-out.md), [cmux](../context/cmux-integration.md), [Rex](../context/rex-integration.md), [tab activation](../context/tab-activation.md) and [Claude delivery](../context/claude-input-delivery.md) establish the execution and delivery boundaries.
- [Permissions](../context/signing-and-permissions.md) and [settings presentation](../context/setup-window-design.md) establish the authorization and live settings diagnosis paths.

## 목표

Show a persistent, localized reason and next action where a repository, PR or issue button was pressed, or within the originating note popover.
Show a list run's opened, confirmed unsent and unknown outcomes beside row numbers, with an in-flow summary when any result needs attention.
Retain results through redraws and amend checkbox selection only on a complete, matching, safely writable snapshot.
Open the matching settings pane from a user click when the existing settings diagnosis can help.

## 완료의 정의

- Reproduce iTerm2 denial, unregistered native host, relay launch failure, dropped reply, old app and old extension overlap, invalidated content script, deadline, opened plus unsent, opened plus unknown, all unsent, zero and over 25 selections, changed selection, page movement, replaced button and GitHub redraws. Assert the reason, next action, focus, draft retention, exact row mapping, checkbox state and absence of another send. Test before and after the send boundary with the same injected error wherever reachable, including sibling inline and guarded cmux rows. Cover pre-send-only sites with a send spy and the same underlying error injected at the corresponding command carrier. Assert settings request completes while execution is blocked, with a callback spy and no window display or activation.
- Acceptance oracle: driver runs Node and locale gates, Swift build with the assignment's cache paths and Swift tests in the driver environment. Record exit status and executed test count for each suite, and preserve environment errors verbatim. Add red cases before green implementation. Check exact legacy `error` strings and exercise legacy request/response fixtures. Swift tests compare the unordered raw values of `FailureCode.allCases` to the fixture’s app list and the settings request allowlist to its settings list. Node verifies that every listed code resolves to its own copy and that the settings button set equals the fixture. Both read JSON as data, with no cross-language source reads. Exercise byte-for-byte legacy error compatibility in `app/e2e.sh` while checking the added fields.
- Corpus: repo, PR and issue detail, PR and issue lists, note submits, five locales and two GitHub themes in real Chrome on a separate profile with a fake native host. Driver verifies the measured Chrome strings and the native-checkbox postcondition, compares with four reference screenshots, checks keyboard and screen reader behavior, and verifies iTerm2 settings copy and pane selection. Record fixture counts when the driver runs the checks.
- Partial failure: preserve item order, tab side effects and existing transport/terminal retries. No rollback of opened tabs and no automatic resend. Existing idempotency keys continue to cover their original operations only.

## 상정 행위자 — 누가 이 실패를 일으킬 수 있는가

- 사용자: 버튼을 누르고, 실행 중에 선택을 바꾸고, 다른 페이지로 옮기고, 설정 창을 연다.
- 설치 시점이 다른 앱과 확장: 새 확장 + 옛 앱, 옛 확장 + 새 앱, 확장을 새로고침한 뒤 남은 옛 content script.
- GitHub: 헤더와 목록을 예고 없이 다시 그리고, 새로고침 없이 이동한다.
- 터미널 앱과 macOS: 권한을 거부하고, 꺼져 있고, 늦게 답하고, 답을 잃는다.
- 같은 사용자 계정의 악의적 프로세스와 GitHub 페이지를 장악한 공격자는 모델 밖이다. 다만 앱이 보낸 문자열을 markup으로 쓰지 않는 것은 지킨다.

## 비목표 — 건드리지 않는다

- Button styling or placement, can icon, note popover dimensions, toolbar icon behavior, options page, app settings layout or colors, retry buttons, post-launch Claude delivery failures and README GIFs. Keep drawing code in `app/Sources/App/SetupWindowSharedPanel.swift` intact.

## 불변 원칙

- Keep legacy `success`, `error` bytes and `items` ordering and shape. The failure contract is frozen in `tests/fixtures/failure-contract.json`. App and relay execution failures add `failure_code` from the closed Core enum, except the outer envelope of a batch that reached execution, whose items carry the codes. A failed settings request is exactly `{"success":false,"error":…}` with no code.
- The remaining additive fields are `command_not_sent` (literal JSON `true` only when proven), `terminal_name` (display name from the request’s selected terminal on every failure after selection, including unknown), and `variable_name` (bare name for `variable_missing` and `invalid_variable_value`). Absent or nonliteral proof means unknown. Generic errors retain their legacy strings. Switch exhaustively over owned error enums and Claude blockers without default. Classify button content errors as `invalid_command` and request shape errors as `invalid_request`. Use `terminal_control_denied` for both cmux and Rex. Use `terminal_unreachable` for a required running window, cmux/Rex connection failure and unavailable WezTerm pane.
- A validation-rejected batch puts the first invalid row’s code on the outer envelope, each invalid row’s own code on that row, and `batch_rejected` on otherwise valid rows. All carry the unsent proof. The worker retains the list wrapper and ordered `itemKeys`; malformed/missing associations are unknown. Grouped throws or cardinality mismatches carry no proof by default. Keep valid item outcomes even when the batch envelope is false.
- Extension-generated codes are the fixture’s extension list, plus shared `app_reply_lost` for lost replies and `invalid_request` for other internal errors. Preserve typed failures through worker and content catches. Mark only proven pre-send rejections. Keep toolbar behavior.
- The settings native request is exactly `{"action":"open_settings","failure_code":"<allowlisted code>"}`. Reject other keys (including command fields) or codes outside the fixture’s settings list. Send only from a real settings click via a fresh native message. Parse before the execution queue, dispatch the injected handler to main, return `{"success":true}` when handled, and return the code-free failure envelope for rejection or headless. A failed request replaces the action with “Pull Tab 앱을 직접 여세요.” inline. Do not retry or replace the execution verdict.
- The app alone picks the terminal. Keep the relay forwarding-only and preserve command and launch order, retries and Claude delivery’s three checks, marker, input order and retry rules. Store no new button or settings data. Render repository names, raw errors and page text as text nodes. Success describes the existing launch/send contract without claiming shell exit or Claude receipt.
- One pure presentation function in `extension/defaults.js` returns localized message ids and arguments, settings eligibility and raw-detail visibility. The extension catalogue is the copy source of truth. Use existing note/empty/limit strings, and translate new strings into all five Chrome locales. Unknown state always uses the common unknown title and check-first action, with generic terminal wording when the app-selected name is absent. Show the raw error in small text only for `terminal_error`, `invalid_command` and unknown outcomes. Offer settings only for the fixture’s settings codes from app failures. Select GitHub for the repository directory, General for the other codes, and let the existing settings snapshot diagnose current state.
- Maintain the user's clone, no amendment or destructive working-tree commands, no writes outside it, English code/docs/commits and no fixed-width Markdown wrapping. Driver owns gates. Tests do not front or activate app windows.

## 배치 점검 (0라운드)

모드: ultrafast

| 점검 | 결과 |
|:--|:--|
| Worktree ignore | Driver pending |
| worktree.baseRef | Driver pending |
| Agent first report | `/Users/choongjaelee/Codes/pull-tab-actionable-failures-work` · `actionable-failures-work` · `5350bfc` · parent `2b19cd8` |
| Parallel implementers | App (this thread): `/Users/choongjaelee/Codes/pull-tab-actionable-failures-work`, items 1–2 then 6. Extension (other implementer): `/Users/choongjaelee/Codes/pull-tab-actionable-failures-work2`, items 3–5. Extension branch/thread identifiers pending driver. This thread alone edits the plan. Changes to the fixture require driver direction. |
| Repo overlay | Driver pending |
| cmux pane | Driver pending |
| Dependency sync | Driver pending |
| Local assets | Read-only mockup path verified |
| Incremental review timing | Pending |

## 작업 항목

| # | 항목 | 부류 | 확정 결함 | 파일 집합 | 의존 | 상태 | 근거 | 승격 |
|:--|:--|:--|:--|:--|:--|:--|:--|:--|
| 1 | Add failure metadata and per-site send proofs | App protocol | (a) String-only responses (b) shared errors cross send boundaries (c) WezTerm discards command-write result | `app/Sources/Core/{FailureCode,Request,TerminalRunner,CommandRenderer,CmuxControl,CmuxGroupedExecution,RexControl,RexLaunch,RexPlacement}.swift`, `app/Sources/App/HostServer.swift`, `app/Sources/Relay/main.swift`, `app/Tests/CoreTests/`, including `app/Tests/CoreTests/FailureContractTests.swift`, `app/Tests/AppTests/{HostProtocolTests,RexBatchProtocolTests}.swift`, `app/e2e.sh` | Frozen wire contract | verified | Driver re-run: swift test → exit 0, CoreTests 612 (1 skipped), AppTests 265; build.sh, verify-bundle.sh and e2e.sh (13 cases) → exit 0; eight fault injections each failed the matching test. | 3a7c3c9 |
| 2 | Open the appropriate settings pane out of band and update iTerm2 copy | App settings | (a) execution queue can block settings (b) current denial guidance differs from mockup | `app/Sources/Core/SettingsRequest.swift`, `app/Sources/App/{HostServer,AppDelegate,SetupWindowController}.swift`, `app/Sources/App/Resources/*.lproj/Localizable.strings`, `app/Tests/AppTests/SettingsRequestTests.swift`, `app/e2e.sh` | 1, serialized within app lane | verified | Driver re-run: first-draft tests on the previous commit → exit 1 (2 of 2 failed); swift test → exit 0, CoreTests 612 (1 skipped), AppTests 272; build.sh, verify-bundle.sh and e2e.sh (14 cases) → exit 0; seven fault injections each failed the matching test. |  |
| 3 | Normalize native and local failures and add page message ids | Extension protocol and copy | Worker currently converts structured failures into strings | `extension/{background,defaults,i18n}.js`, `extension/_locales/*/messages.json`, `tests/{worker-harness,chrome-messages}.js`, `tests/{worker-note,i18n,failure-contract}.test.js` | Frozen contract, may start alongside 1; each lane compares against the frozen fixture | verified | `node --test` exit 0 (474), locales exit 0; contract compared on both sides |  |
| 4 | Persistent single-button notice and in-note failures | Detail page | Redraw and transient icon currently hide the reason | `extension/content.js`, `tests/{buttons,claude-note}.test.js` | 3 | verified | 12 single-button cases in Chrome on a real PR page, five locales, both themes |  |
| 5 | Row outcomes, summary and guarded selection updates | List page | (a) binary results (b) transient preflight (c) lost redraw state | `extension/{content,layout,defaults}.js`, `tests/{list-pages,layout}.test.js` | 3, 4, serialized within extension lane | verified | 10 list cases in Chrome on real issue and PR lists; 12 injected faults, each caught or its guard removed as unreachable |  |
| 6 | Capture design decisions and hands-on checks | Documentation | — | `docs/context/{index,actionable-failures}.md`, `CLAUDE.md`, `docs/new-terminal-checklist.md` | 1∼5 | verified | `node --test` exit 0 (474), locales exit 0, `swift test` exit 0 (612 + 272); docs read against the code | |

- Item 1 uses the sweep below. Preserve per-item proof through catches. WezTerm nonzero send-text exit and timeout are `terminal_error` with unknown state. Stop that run without returning to spawn/fallback or admitting Claude delivery for the failed send. Record this changed success reporting in the implementation commit. Relay connect failure is `app_unreachable` and unsent. Frame write/read failure is `app_reply_lost` and unknown. Update the exact-dictionary assertions in `app/e2e.sh`.
- Item 2 uses the existing setup presentation. On main, select the pane and show the window, then call `/usr/bin/open` with the running app’s bundle path. Preserve that pane through `applicationShouldHandleReopen`. Share the injectable path with existing automatic Warp guidance so old extensions still get the window. Tests spy on window/process calls and show neither. Driver verifies foreground behavior with the installed app. Update only the iTerm2 denied title, body and action in the five app locales, preserving the shared block’s drawing code.
- Item 3 matches the exact measured Chromium strings. “Specified native messaging host not found.” and “Access to the specified native messaging host is forbidden.” are `native_host_missing` and unsent. “Native host has exited.” and “Error when communicating with the native messaging host.” are `app_reply_lost` and unknown, as are unrecognized transport strings. Preload reload title, action and close name at content startup. On synchronous `Error: Extension context invalidated.` from sendMessage, classify `extension_reloaded` and unsent. Invalidation while awaiting a reply is unknown. Cache any common unknown copy needed on that async path. Check that the poll stops quietly when runtime id becomes undefined and that invalidated i18n/storage/getURL calls cannot prevent the notice.
- Item 4 uses the existing button drawing identity (page, kind, index and fingerprint), independent of its node and timer. Append one notice to body, anchor below the button and reposition against the replacement node on the insertion pass. Use 348px width capped to viewport, 8px radius, 12px padding with 14px left, 18px danger circle, 13px/1.5 text, small shadow and GitHub theme tokens with fallbacks from the mockup. Use a neutral 12px action with 6px radius and a labelled close control. Announce new notices, preserve pointer focus, focus settings or close on keyboard click (`detail === 0`), and restore to the current button on explicit keyboard dismissal when still present. Dismiss on ×, Escape, Pull Tab button press or target change, or after a current insertion pass finds no equivalent button. Drop stale in-flight replies on target or button change. Keep the existing 2-second face timer. Note failures use the same content in the status line and preserve the draft. List note sends can update inline status and the list outcome view without creating a detail notice.
- Item 5 retains one result per list document/run, keyed by verified row identities. Clear on next run, list change or ×. Redraw on the existing 1-second pass without repeating announcements or selection changes. Put 12px/600 status text after the innermost exact `#number` or `owner/repo#number` node matching that row, falling back to the title link. Use distinct symbols and success, danger and attention tokens. Insert the full-width summary in normal flow before the child containing the filter within the nearest common ancestor of the visible `h1` and `input[role="combobox"]`. Fall back to before `listToolbarAnchor`, then before the list containing the first row. Use the mockup’s 13px text, 6px radius, 9px × 12px padding and 12px bottom margin. Do not rely on hashed classes or logged-out repo buttons.
- List summary headlines join only nonzero opened, failed and unknown counts. Omit the summary when all opened. For a request-wide preflight refusal use its title and action. Otherwise choose the summary explanation in this order: unknown anywhere tells users to check the terminal first, uniform deadline plus verified selection uses the timeout selection copy, one shared cause uses its title and action with verified selection copy replacing the action, and multiple causes direct users to individual rows. Include each row’s reason in its result title and accessible name. Use the common presenter for settings eligibility and reason copy.
- Uncheck opened rows once only if every result is known, at least one is unsent, and the actual selected keys equal the send snapshot immediately before changing controls. Compare sets only, so a change reverted before completion is permitted. Update owned controls directly with the extension’s state. For native controls call `.click()` once per opened row, then reread the actual selection after an animation frame. Claim selection changes only if the resulting set equals the unsent keys and the list/run is still current. If it differs, leave it as observed, with no repeat click or selection claim. Never directly assign native checked state. Discard replies from another page.
- Item 6 records why the extension localizes codes, unknown is the default, automatic retries are excluded and settings appears only for diagnosable causes. Add one rule to `CLAUDE.md` and add verification to the terminal checklist.

## 결정 원장

| # | 유형 | 주장/위험 | 결정 | 근거 | 잔여 불확실성 |
|:--|:--|:--|:--|:--|:--|
| D1 | Driver | R0-1 | Use the reduced Core and extension code lists and code-free settings failures. | Driver design review | — |
| D2 | Driver | R0-2 | Freeze the JSON fixture and compare each language against its data. | Driver design review | — |
| D3 | Driver | R0-3 | Classify iTerm2 denial and compile errors using measured stderr prefix and trailing number. | Driver design review | — |
| D4 | Driver | R0-4 | Use the four measured Chromium strings and default unrecognized transport errors to unknown. | Driver design review | — |
| D5 | Driver | R0-5 | Preload reload copy, distinguish synchronous invalidation from lost replies and stop an invalid poll. | Driver design review | — |
| D6 | Driver | R0-6 | Anchor the list summary and row badges by measured DOM structure and text. | Driver design review | — |
| D7 | Driver | R0-7 | Click native controls once and verify selected keys after an animation frame. | Driver design review | — |
| D8 | Driver | R0-8 | Open the current app bundle path after choosing a pane and share the path with Warp guidance. | Driver design review | — |
| D9 | Driver | R0-9 | Report WezTerm write failure as unknown without reopening or starting Claude delivery. | Driver design review | — |
| D10 | Driver | R0-10 | Classify connection failure as unsent and write/read failure as unknown while preserving text. | Driver design review | — |
| D11 | Driver | R0-11 | Use extension catalogues and the reviewed summary precedence and raw detail policy. | Driver design review | — |
| D12 | Driver | R0-12 | Discard stale replies, use the list anchor fallbacks and update app e2e assertions. | Driver design review | — |

## 전수 소탕 표

| 대상 | 판정 | 코드로 알 수 없는 이유 또는 `파일:행` |
|:--|:--|:--|
| Single request parse, value whitelist, variable lookup, input boundary, base directory | Before, including all implicit renderer throws. Resolve separately from run catch. | `app/Sources/Core/Request.swift:43,71–95,146–253,295–300`, `app/Sources/Core/CommandRenderer.swift:50–101`, `app/Sources/Core/BaseDirectory.swift:32–42` |
| Batch schema, item validation and shared rejection | Before for every row. Preserve typed offending error before rendering the legacy reason. | `app/Sources/Core/Request.swift:97–143,327–356,403–404` |
| Batch run throw or result count mismatch, row aggregation | Both; unknown unless a group-wide proof or item-level evidence explicitly survives. | `app/Sources/Core/Request.swift:359–432` |
| Host deadline and Claude admission | Before for the affected unstarted item/group. Preserve terminal snapshot, existing scheduling and timeline. Serialization failure after run is unknown. Socket startup failure has no execution response. | `app/Sources/App/HostServer.swift:153,195–209,239–350,418,508–558` |
| Relay connect vs frame write/read | Before at connect failure; unknown for combined frame failure guard, including a lost reply. | `app/Sources/Relay/main.swift:22–47` |
| Process start, timeout, launch-level Claude blockers, iTerm2 | Both at shared process layer. Preflight and a proven process-start failure before any command carrier are unsent. iTerm2 matches the trailing parenthesized number and diagnostic prefix only. An execution error ending in (-1743) is unsent because every event targets iTerm2 and count of windows requires authorization before write text. A syntax error proves no event ran, with (-1728) mapped to terminal_missing and other syntax errors mapped to terminal_error. Execution error (-1728), generic AppleScript failure without proof and 180-second timeout are unknown. | `app/Sources/Core/TerminalRunner.swift (runProcess, runInTerminal, iTermLaunchFailure, runInITerm), app/Sources/Core/AppleScriptSupport.swift (runAppleScript)` |
| Warp lookup, helper, config, URL opener | Before through creation of config and local helper preparation; URL contains the command indirectly via config. Opener failure/timeout after dispatch is unknown, even if error is wrapped as config failure. | `app/Sources/Core/TerminalRunner.swift:758–840` |
| WezTerm lookup, probes, spawn, fallback restrictions, fallback process start, send-text | Before through commandless spawn/refocus and rejected fallback; fallback start error before child start is unsent. After invoking send-text, failed/missing acknowledgement unknown. Activation failure after send cannot establish non-send. | `app/Sources/Core/TerminalRunner.swift:1017–1080` |
| cmux readiness/socket/launch recovery and single request | CLI/socket lookup and readiness before a command carrier are unsent. Single workspace.create is commandless; missing identifiers and raw-mode gate refusal are unsent. Inline create may carry commands even if a reply is lost. Reuse existing typed pre-connect no-effect proof only when it rules out every attempt for that row. | `app/Sources/Core/TerminalRunner.swift:396–480,582–630,650–722`, `app/Sources/Core/CmuxControl.swift:241–303` |
| cmux RPC request encoding, invocation, exit classification, reply decoding | Both. Encoding and process startup prove non-send at an opted-in command carrier. Anchored pre-connect diagnostics also prove no request reached the socket. Preserve that proof across recovery only when every attempt was unsent. Generic nonzero exit, access-denied substring and decode failure after a carrier has run do not prove non-send. | `app/Sources/Core/CmuxControl.swift (cmuxRPCArguments, cmuxRPC, cmuxRPCFailure), app/Sources/Core/TerminalRunner.swift (cmuxCreateWorkspaceWithRecovery)` |
| cmux grouped guards, item mapping and guarded sends | Both. Mapping/response parsers are used before and after inline create. Guarded rows remain unsent through layout/capacity checks, failed commandless targeting, readiness rejection and pre-send deadline. Send invocation/reply errors unknown by default. | `app/Sources/Core/CmuxGroupedExecution.swift:121–218,239–445` |
| cmux fresh layout, found split, and tab placement | Before layout check and commandless lookup/split. Inline rows become unknown on ambiguous create/reply/enumeration failure, even if siblings remain unsent. Tab create always uses an empty surface and guarded sends per row, so setup failures before per-item dispatch prove every row unsent. The placement test checks the empty payload even for a short first command. Preserve per-row distinctions in catch paths. | `app/Sources/Core/CmuxGroupedExecution.swift:466–654,658–781` |
| cmux workspace-per-item and outer setup | Before CLI/context, plan and deadline cuts prior to carrier. Each attempted inline create has its own uncertainty; commandless create keeps its guarded row unsent until send. Prior successful rows keep their results. | `app/Sources/Core/CmuxGroupedExecution.swift:784–955` |
| Rex CLI, app/client readiness, status, window creation, block mapping and deadline | Before even with ambiguous window creation/retry or decoder failure, because create is commandless. | `app/Sources/Core/RexLaunch.swift:3–79,130–218`, `app/Sources/Core/RexPlacement.swift:47–122` |
| Rex per-command shell gate, write and JSON/byte-count validation | Both. Raw-mode wait/size/deadline refusal before write is unsent. Write loss, malformed reply or short acknowledgement is unknown. The opted-in Rex write proves argument/parameter rejection and process startup failure before dispatch. Post-write validation never supplies proof. Screen/paste/Claude-only helpers are outside request reporting. | `app/Sources/Core/RexLaunch.swift (sendRexCommand)`, `app/Sources/Core/RexControl.swift (RexRPC.call, invoke, rexValidateWrite)` |
| Worker preflight and Chrome message boundaries | Before for guarded page, settings/button, branch, list, selection and note refusal sites. Browser host rejection unsent only with verified unregistered-host signal. Unknown for rejected channels/invalidated contexts where dispatch may already have happened, malformed envelopes, or reply loss. | `extension/background.js:200–233,330–379,414–536,606–670`, `extension/content.js:66–81,494–528,848–889,1070–1142` |

## 라운드 로그

### R0

#### 설계 리뷰

- Disposition: R0-1 through R0-12 incorporated as D1 through D12.
- Driver design review: 12 objections, all incorporated; the wire contract is frozen in tests/fixtures/failure-contract.json. Implementation may start on two strands (app, extension).

### R1

- Updated three source-order checks for Warp launch and the host request path.
- Removed the unreachable inline-create branch for tab placement.
- Driver re-run: swift test → exit 0, CoreTests 612 (1 skipped), AppTests 265; build.sh, verify-bundle.sh and e2e.sh (13 cases) → exit 0; eight fault injections each failed the matching test.

## 열린 질문

- None from the design review. Installed-app foreground behavior and signed-in GitHub checkbox behavior remain implementation acceptance checks.
