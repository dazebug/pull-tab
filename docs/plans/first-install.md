# first-install

- Procedure: drive-agent-loop
- Target: Pull Tab macOS app, installer and Chrome extension
- Starting commit: `b10ac6077d51239e41dac3ea5ff138a703082d8b`
- Baseline and working tree: `/Users/choongjaelee/Codes/pull-tab-first-install-work` (`first-install-work`)
- Current: R0 draft · last promotion none · review none · gates pending
- Latest verifier verdict: not requested

## 배경 — 확인한 원천

- [Previous guide plan](setup-guide.md) fixes completion evidence, folder consent and the floating window boundary.
- [Setup window decisions](../context/setup-window-design.md), [repository entry](../context/repository-entry.md), [updates](../context/updates.md), [product name](../context/product-name.md) and [testing](../context/testing.md) govern reuse, compatibility and test oracles.
- The external `terminal-checkout-mockups/ui-refactor/plan.md` item 9 and its Chrome and press mockups specify drag, the repository link and inspection of synchronized commands.

## 목표

- After opening Extensions, enable Developer mode and install with one native folder drag. Provide keyboard access to the existing file-picker sequence.
- Link directly to the installer checkout's GitHub page when the standard repository action resolves to that checkout.
- Name the extension's standard repository action, or direct users to inspect their saved repository buttons.

## 완료의 정의

- Prevent clipboard writes on open, move operations on external drops, a named repository link to the wrong checkout and a prompt to execute a known customized command.
- Acceptance oracle: headless AppKit action effects and presentation, real shell fixtures, framed hello and worker/options tests, five live app catalogues and the driver measurements below.
- Corpus: five app locales, four README locales, the remote/route and compatibility rows below, existing setup/installer fixtures and a real Chrome profile with synchronized settings.
- Retry boundary: opening Chrome and showing fallback have independent effects. Failed fallback copy reports failure and can be retried by collapsing and reopening. Only existing contact/success evidence advances setup. Inspection opens an editor without saving or executing.

## 상정 행위자 — 누가 이 실패를 일으킬 수 있는가

- Fresh installer with or without zoxide, someone using a different store folder, a fork owner or someone who renamed the clone.
- Second-Mac user with synced commands, mixed app/Chrome languages, signed-out GitHub visitor and someone reinstalling the extension.
- Developer loading from source, user dropping with Developer mode off or onto Finder/Terminal, keyboard-only and VoiceOver users.

## 비목표 — 건드리지 않는다

- Automatic extension reload, macOS permission dialogs, Web Store distribution, signing/notarization, repository search or multiple candidates, and README images.

## 불변 원칙

- Preserve command and input bytes, repository entry precedence and behavior, relay, failure codes, extension permissions/storage and noninteractive installation. The existing installer parent-count suggestion remains separate. The app performs no new candidate filesystem or shell probe before a folder has been chosen or the existing zoxide route has already satisfied step 2. Never scan a prospective base folder in the app.
- Preserve contact/success predicates, `setupGuideFinished` as the only persisted guide flag and finished-user behavior except explicitly reopened installation. Float only in opened step 3.
- One native drag item with one directory file URL, external copy only. No GUI activation or live clipboard in tests. English repository documentation, no hard wrapping.
- Driver owns gates. Record exit status and executed counts; report environment errors verbatim. Use Node tests and locale gate, and the supplied workspace-local Swift build command for compile checking in sandbox. Driver runs Swift runtime and GUI acceptance outside it.

## 배치 점검 (0라운드)

모드: ultrafast

| Check | Result |
|:--|:--|
| Agent first report | `git rev-parse --show-toplevel` → `/Users/choongjaelee/Codes/pull-tab-first-install-work`; `git branch --show-current` → `first-install-work`; `git log --oneline -2` → `b10ac60 test: one test per guide contract` / `2158f9c docs: describe the setup guide, and call Chrome's buttons by their names` |
| Ignore, baseRef, overlay, dependency, environment and timings | Driver pending |
| Parallel implementers / cmux | Single author for draft; cmux pending driver signal |

## 작업 항목

| # | Item | Class | Confirmed defect | File set | Dependency | State | Evidence | Promotion |
|:--|:--|:--|:--|:--|:--|:--|:--|:--|
| 1 | Drag card and disclosure | Install interaction | Clipboard overwritten on every open; picker mandatory | `app/Sources/App/SetupGuidePane.swift`, `app/Sources/App/SetupWindowController.swift`, app catalogues, `app/Tests/AppTests/SetupWindowControllerActionTests.swift`, `app/Tests/AppTests/CatalogueOwnershipTests.swift` | — | todo | | |
| 2 | Installer identity and qualified repository link | Repository route | Step 4 only opens GitHub root | `tools/install-app.sh`, `tests/install-swap.test.js`, `app/Sources/{App/{AppDelegate,SetupGuidePresentation,SetupGuidePane,SetupWindowController},Core/{BaseDirectory,ToolChecker}}.swift`, app catalogues, `app/Tests/{AppTests/SetupGuidePresentationTests,CoreTests/CoreTests}.swift` | 1 shared guide UI | todo | | |
| 3 | Hello face and repository editor | Synchronized settings | Static localized name can point at a modified command | `extension/{background,options}.js`, `tests/worker-note.test.js` (reuse `tests/worker-harness.js`), `tests/options-shell.test.js`, `app/Sources/App/{HostServer,Settings,Installer,SetupGuidePresentation,SetupGuidePane,SetupWindowController}.swift`, app catalogues, `app/Tests/AppTests/{HostServerOwnershipTests,SetupGuidePresentationTests,SetupWindowControllerActionTests,CatalogueOwnershipTests}.swift` | 2 step 4 action | verified | driver: Swift gate, node 673, Chrome 159 face and kind checks | |
| 4 | Install docs and measured constraints | Documentation | Instructions require the old clipboard flow | Four root README files, `docs/context/{index,setup-window-design}.md`, `docs/new-terminal-checklist.md` | 1–3 | claimed | | |

Commit in order 1 → 2 → 3 → 4. The guide controller, pane and catalogues overlap, so keep sequential commits and make each independently usable. Estimated net additions, excluding this temporary plan:

| Item | App product including strings | Installer | Extension | Tests | Docs |
|:--|--:|--:|--:|--:|--:|
| 1 | 95 | 0 | 0 | 75 | 0 |
| 2 | 43 | 23 | 0 | 65 | 0 |
| 3 | 40 | 0 | 22 | 75 | 0 |
| 4 | 0 | 0 | 0 | 0 | 20 |
| Total | 178 | 23 | 22 | 215 | 20 |

- Item 1: Solid folder/can card, one accessible element and one directory URL; external copy only. Reopen is neutral and Return is inert. Keep disclosure across redraw and language change, reset on leaving the step.
- Item 2: Transport validated origin identity and physical checkout path with the existing launch arguments. Keep shell fixtures and the pure route table. Use the existing immutable command fragment in the tool check.
- Item 3: Use existing worker button normalization and the first exact default command without scheduled input. Send its displayed face or empty for no match. Pass the validated options URL kind to existing selection without storage changes.

## 결정 원장

| # | Type | Claim | Decision | Evidence | Residual |
|:--|:--|:--|:--|:--|:--|
| D1 | 사용자 | Installation and first command | Native drag first; direct repository only when it is the intended checkout; inspect known custom actions | Assignment A–C | Driver measurements pending |
| D2 | 사용자 | Scope and budget | Plan only; implementation caps of 250/25/30 net product lines | Assignment | Estimates above |

| D3 | 사용자 · 바뀜 | Resolve zoxide in the existing tool check | Use the same lookup command as `zoxideExactJump(repo:)`; a child `/bin/sh` changes to a matched folder and prints its physical path. Keep pending/no match/path in memory. | `app/Sources/Core/{BaseDirectory,ToolChecker}.swift` | Terminal measurement |
| D4 | 사용자 · 바뀜 | One pure route predicate | A path must equal the installer checkout. No match requires the stored physical parent. Pending is false. Installer validates checkout; no app candidate read or pre-open recheck. | Route matrix | Accepted risk of a different clone |
| D5 | 사용자 · 바뀜 | Send hello once | Use `repository_button`; accept string version and ignore unknown fields. An old app may reject; a first command still records contact. | `app/Sources/App/HostServer.swift:279` | Mixed versions |
| D6 | 사용자 · 바뀜 | Keep face in memory | Empty means review. Accept 1–64 characters on one line without controls; otherwise use legacy copy. Relaunch restores legacy copy. | Wire contract | — |
| D7 | 사용자 · 바뀜 | Read sync once at install | Chromium stores synced settings by extension ID even for extensions that are not installed. Missing sync data yields the default face. No re-send or change listener. | Chromium sync_storage_backend.cc (MergeDataAndStartSyncing and ProcessSyncChanges) | Second Mac measurement |
| D8 | 사용자 · 바뀜 | Open `options.html?kind=repo` | Follow existing edit launch behavior; no tab search. | Options bootstrap | Chrome measurement |
| D9 | 사용자 | Restore missing drag folder | Reuse existing preparation and failure display; abort if preparation fails. | Guide drag | — |
| D10 | 사용자 · 바뀜 | Failed copy leaves disclosure closed | Beep using existing effects. | Guide action | — |
| D11 | 사용자 | Remove `chrome.opened` | Start with two instructions; use the first for any announcement that used this key. | Five catalogues | — |
| D12 | 사용자 | Name the default button in the guide | Keep review available; do not send repository button labels. | Independent review | Chrome profile may differ |
| D13 | 사용자 · 바뀜 | Probe the current clone route | Share entry clauses, compare directory identity in a child shell, and use only the newest reply. | Independent review | Route can change after the probe |
| D14 | 사용자 | Copy only on explicit request | Prepare the folder, copy its path, then show picker instructions. | Independent review | — |
| D15 | 사용자 · 바뀜 | Reuse options tabs | Prefer a valid URL kind at startup and find options tabs with query strings. | Independent review | — |
| D16 | 사용자 | Recommend Pull Tab only from the chosen folder | Open `dazebug/pull-tab` only when the chosen folder contains `pull-tab/.git`; direct button inspection to the can on the page. | User decision, 2026-12-23 | — |

## 전수 소탕 표

| Target | Verdict | Evidence or reason |
|:--|:--|:--|
| Page open/reopen, automatic open after folder save, recovery and failed open | All avoid clipboard; use same prepare/open path | `app/Sources/App/SetupWindowController.swift:1378` |
| Default repo selection and exact-name ambiguity | Shared selector; no base override for another first match | `app/Sources/Core/BaseDirectory.swift:73`, `:109` |
| Old app with three-field hello | Older app rejects; next command records contact | `app/Sources/App/HostServer.swift:279`, `extension/background.js:375` |
| Editor handoff | URL at bootstrap; preserve existing session-driven edits | `extension/background.js:599`, `extension/options.js:276`, `:1662` |
| Localized default claim | Preserve catalogue ownership check on legacy copy; new copy interpolates face verbatim | `app/Tests/AppTests/CatalogueOwnershipTests.swift:205`, `extension/content.js:978` |

| Actor | Zoxide first exact match | Accepted base | GitHub button |
|:--|:--|:--|:--|
| Fresh install, route via history | Installer checkout | None or different | Named |
| Fresh install, no zoxide | Unavailable | Physical parent | Named |
| Fresh install, no exact match | None | Physical parent | Named |
| Fresh install, unrelated history | None | None | Generic |
| Different store | Another checkout, even with same basename | Physical parent | Generic |
| Different store | None or unavailable | Another folder | Generic |
| Fork | Installer checkout, or no match/unavailable and parent fallback | As required by route | Named with fork owner |
| Renamed clone, non-GitHub origin, developer direct load without installer provenance | Any | Any | Generic |
| Tool check unfinished | Unknown or no valid route | Any | Generic |
| Second Mac/custom buttons, signed out, extension reinstalled, mixed locale | Same route rules | Same route rules | Same target; custom makes GitHub neutral; sign-in hint stays |

| Extension | App | Result |
|:--|:--|:--|
| Old | Old | Two fields accepted; legacy instruction |
| Old | New | Two fields accepted; legacy instruction and new route decision |
| New | Old | Three fields rejected; next command records contact; legacy instruction |
| New | New | One enriched hello; valid face gives localized sentence, empty gives review action, absent/invalid gives legacy sentence; all record contact |

| Shell origin fixture | Candidate |
|:--|:--|
| `https://github.com/Owner/my.repo.git`, `https://github.com/Owner/my.repo`, `git@github.com:Owner/my.repo.git`, `ssh://git@github.com/Owner/my.repo.git` | `Owner/my.repo` when checkout basename is `my.repo` |
| Valid fork remote and matching name | Fork identity |
| Renamed clone, missing origin, failed Git, suffix host, other host, credentials, query/fragment, extra path, encoded slash, control byte, dot segments | Omit; launch still succeeds |
| Parent suggestion present/absent × remote candidate present/absent | Independent arguments; one `--args` if any, same argv on retry |

Catalogue table uses keys relative to `app.setup.guide.`. Existing developer-mode pair, picker pair, reopen, legacy press, permission and sign-in copy are retained. The picker pair moves into disclosure. Remove the copied-path sentence and its key in all five catalogues. Recheck catalogue ownership before deleting any shared key.

| Key / change | en | ko | ja | zh-Hans | zh-Hant |
|:--|:--|:--|:--|:--|:--|
| chrome.drag / add | Drag this folder into the Chrome window. | 이 폴더를 Chrome 창에 끌어 놓습니다. | このフォルダを Chrome のウインドウにドラッグします。 | 将此文件夹拖到 Chrome 窗口中。 | 將此資料夾拖到 Chrome 視窗中。 |
| chrome.dragName / add | Pull Tab extension | Pull Tab 확장 | Pull Tab 拡張機能 | Pull Tab 扩展程序 | Pull Tab 擴充功能 |
| chrome.dragHelp / add | Drag into Chrome | Chrome으로 끌어 놓기 | Chrome にドラッグ | 拖到 Chrome | 拖到 Chrome |
| chrome.fallback / add | Trouble dragging the folder? | 끌어 놓기가 안 되나요? | フォルダをドラッグできませんか？ | 无法拖动文件夹吗？ | 無法拖曳資料夾嗎？ |
| github.openRepository / add | Open %@ on GitHub | GitHub에서 %@ 열기 | GitHub で %@ を開く | 在 GitHub 上打开 %@ | 在 GitHub 開啟 %@ |
| github.pressNamed / add | Open a repository page, then press [%@] next to its name. | 저장소 페이지를 열고, 저장소 이름 옆의 [%@] 버튼을 누르세요. | リポジトリのページを開き、リポジトリ名の横にある「%@」を押してください。 | 打开一个仓库的页面，然后按下仓库名称旁的“%@”。 | 開啟一個儲存庫的頁面，然後按下儲存庫名稱旁的「%@」。 |
| github.custom / add | Your saved repository buttons differ from the default. Check what they run before pressing one. | 저장된 저장소 버튼이 기본값과 다릅니다. 무엇을 실행하는지 확인한 뒤 누르세요. | 保存済みのリポジトリボタンは既定と異なります。何を実行するか確認してから押してください。 | 已保存的仓库按钮与默认按钮不同。请先确认按钮会执行什么，再按下按钮。 | 已儲存的儲存庫按鈕與預設按鈕不同。請先確認按鈕會執行什麼，再按下按鈕。 |
| github.review / add | Review repository buttons | 저장소 버튼 확인 | リポジトリボタンを確認 | 检查仓库按钮 | 檢查儲存庫按鈕 |

## 라운드 로그

### R0

#### 설계 리뷰

- Automated regression checklist (red before implementation): assert drag item count, URL type/path and external mask; disappeared folder yields no drag and inline feedback; clipboard spy sees only disclosure expansion, including error, retry and reopen. Assert step 3 focus order and accessibility name/description, neutral reopen, and natural fit in collapsed/expanded states at the existing width in every locale. Assert floating transitions unchanged.
- Execute Bash installer fixtures (real Git remotes, stubbed app open, no GUI) and executable shell selector fixtures for route rows including case-insensitive matches, literal dots, first-match precedence, missing executable and physical-parent fallback. Compare rendered command bytes with existing expectations. Verify first draw and changed base, full tooltip and requested URL via controller effects.
- Test framed hello matrix and timing, invalid type/oversized/control/multiline labels, empty/absent distinction, reopen lifetime and unchanged contact/success. Worker fixtures cover default, renamed face, custom-before-default, empty list, scheduled input, storage failure, one send and update. Editor bootstrap covers all five valid kinds, invalid values, startup session precedence, later targeted session requests and no settings writes. Verify orange action and Return in each step-4 state, and long text height in all locales. Update existing catalogue audits; use typed source lint only for source contracts.
- Driver records Node/locale and Swift gate exit codes and executed counts. Use workspace-local Swift compile command from assignment in agent sandbox; no gates executed for this draft.

| Order | Driver measurement on real macOS/Chrome | Record |
|:--|:--|:--|
| 1 | Fresh install from a valid matching fork with zoxide absent, choose the physical parent, seed clipboard, open/reopen Extensions | Argv, unopened/opened heights, window level, unchanged clipboard |
| 2 | Real mouse drag onto Extensions with Developer mode off, then on; test a Finder drop and Terminal drop separately | Chrome version/profile, whether installed, original folder remains, contact and window level; DevTools synthetic drag cannot substitute for OS drag |
| 3 | Reinstall with keyboard and VoiceOver, expand/collapse/re-expand fallback and use Load unpacked | Focus chain, accessible name and description, copied path timing, Return destination, resulting contact |
| 4 | Open named link and run default button; verify CWD, repeat with zoxide exact match and another first match, other base, renamed clone, signed-out state | Address, CWD, generic/named default action, permission/sign-in copy and completion |
| 5 | Use a second Chrome profile/Mac with synchronized customized settings, mixed languages and existing editor; test old/new version pairs, remove/re-add and direct source load | Actual sync arrival time, label/Return action, selected editor section, no automatic execution/save, contact and recovery |
| 6 | Measure opened/disclosed step 3 and step 4 variants in five locales including long names and review branch | Fitting and visible height, truncation, full tooltip, focus and window placement on smallest supported screen |

## 열린 질문

- Driver measures real mouse drop, VoiceOver focus and five-locale fit.
- Driver measures probe parity with actual terminal routes, sync availability on the second Mac and the direct editor URL in Chrome.
