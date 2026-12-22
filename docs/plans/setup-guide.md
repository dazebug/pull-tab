# setup-guide

- Procedure authority · drive-agent-loop
- Target · Pull Tab macOS app and installer
- Start · `daf9d918fe3d81019dccacf7ca34ac88005f5c6e`
- Baseline · `../pull-tab-settings-panes` (`settings-panes`, `0afd0f1`) plus the merged live-update contract. Worktree · `/Users/choongjaelee/Codes/pull-tab-setup-guide-work` (`setup-guide-work`)
- Current · R0 accepted with Assignment 1 decisions. Implementation waits for predecessor merges. Gates pending driver run.
- Latest verifier decision · Unrequested

## 배경 — 확인한 원천

- [Settings panes source](../../../pull-tab-settings-panes/app/Sources/App/) · General owns terminal controls, GitHub owns folder editing, and the shared panel owns the checklist and primary-action arbitration.
- [Live-update plan](../../../pull-tab-live-update/docs/plans/live-update.md) · D11 separates versioned hello/contact from `lastRequestAt` and preserves legacy execution clients.
- [UI plan and mockups](../../../terminal-checkout-mockups/ui-refactor/plan.md) · Item 8 defines the guide. Item 9 owns drag and drop, repository-specific navigation, permission handling and synced-button verification. The three images establish card hierarchy, summaries and footer.
- [Project conventions](../../CLAUDE.md) · [Context index](../context/index.md) · [Test evidence](../context/testing.md) · [Product identifiers](../context/product-name.md).
- [English install](../../README.md#installation) · [Korean install](../../README.ko.md#설치) · [Japanese install](../../README.ja.md#インストール) · [Traditional Chinese install](../../README.zh-Hant.md#安裝) · [Installer](../../install.sh).

## 목표

- General displays First-time setup with one expanded card and leaves General, GitHub and Slack selectable.
- Terminal and repository folder choices are available in their cards. Extension contact and successful GitHub execution advance separate steps.
- The shared problem slot identifies remaining blockers, and at most one action is orange. Keyboard and VoiceOver can follow each transition.
- Setup fits its content at each transition and scrolls on a short screen.

## 완료의 정의

- Required failures to prevent · A hello, malformed frame, rejected request or failed command closes setup. A new failed request turns a fresh install into a legacy install after restart. Merely displaying a candidate raises a macOS folder consent prompt. Opening Chrome hides the instructions.
- Acceptance oracle · Use a pure snapshot table for completion, expansion, diagnostics and the single persisted flag. Exercise real controller actions with injected effects and real shell discovery in temporary directories. Run the Swift suite, `node --test` and `node tools/check-locales.js`; record exit status and executed test counts. Capture targeted red, green and reverse-patch evidence for changed contracts. Use the existing run-loop layout settle helper and the short-screen override. Keep window ordering and activation out of tests.
- Corpus · Five app catalogues, four install READMEs, six terminal selections including both cmux channels, the scenario rows below, and installer fixtures with spaces, Unicode, leading dashes, symlinked checkout, sibling worktree with a .git file, ordinary directory, nested checkout, unreadable child, home and root. Count direct child Git working trees only, including the installer checkout. Record fixture counts when run.
- Partial failure · Saving a chosen folder and opening Chrome are separate outcomes. Keep the saved folder if extension preparation or Chrome opening fails, leave step 3 retryable, and keep its window level normal until open succeeds. Picker cancellation changes neither. Reopening Chrome may copy the path again. No retries of command execution. A successful server execution counts even if writing its reply fails.

| Actor or observation | Terminal | Folder | Chrome | GitHub | Expanded | Visible problem |
|---|---|---|---|---|---|---|
| Only iTerm2, fresh install | ✓ iTerm2 | Pending | Pending | Pending | 2, waits for initial tool check, then candidate if supplied | None for unasked permission |
| Multiple installed, no saved choice, no iTerm2 | ✓ first installed | Pending | Pending | Pending | 2 | None |
| No supported terminal, or saved selection now missing | Pending | Pending | Pending | Pending | 1, existing chooser and availability | Missing selection covered in card |
| Valid stored folder | ✓ | ✓ path | Pending | Pending | 3, open page | None |
| zoxide executable with at least one entry | ✓ | ✓ zoxide | Pending | Pending | 3, open page | None |
| Empty, missing or failed zoxide, no valid folder | ✓ | Pending | Pending | Pending | 2 | Repository access covered in card |
| Candidate unsuitable | ✓ | Pending | Pending | Pending | 2, other folder or picker only | None |
| Candidate accepted or picker confirmed | ✓ | ✓ path | Pending | Pending | 3, numbered instructions after successful open | Preparation or open failure if it occurs |
| Hello in either Chrome profile, or parsed execution request before result | ✓ | ✓ | ✓ contact | Pending | 4 | Other errors only |
| Malformed frame, no valid contact yet | ✓ | ✓ | Pending | Pending | 3 | Other errors only |
| First execution rejected or iTerm2 consent denied | ✓ | ✓ | ✓ contact | Pending | 4 | Window-diagnosed problems only, including iTerm2 denial |
| First successful execution | ✓ | ✓ | ✓ | ✓ | Closed | Ordinary diagnostics |
| Upgrade with preexisting lastRequestAt and absent flag | Current | Current | Historical | Setup treated as done | Closed | Ordinary diagnostics |
| Closed mid-setup, reopened days later | Current | Current | Pending fresh contact | Pending fresh success | First unfinished: 1 if terminal unavailable, 2 if folder route unavailable, otherwise 3 | Visible-guide filter |
| Existing user reopens for reinstall | Current | Current | Pending fresh contact | Pending fresh success | First unfinished: 1 if terminal unavailable, 2 if folder route unavailable, otherwise 3 | Visible-guide filter |
| Change terminal or folder | Edit 1 or 2 | Current facts | Current | Current | Edited card pinned during edits and folder picker, then earliest unfinished | Visible-guide filter |
| Language change, keyboard or VoiceOver | Same | Same | Same | Same | Same, stable focus or new card announcement | Same issues, localized |
| Native Host unavailable, socket unavailable, active Slack failure or Claude rejection | Current | Current | Current | Current | Unchanged | Relevant error or active opening reason |

| Driver order | Real measurement outside sandbox | Record |
|---|---|---|
| 1 | Install in a disposable account from a Documents or Desktop checkout and then from a path with spaces. Exercise fresh, update and app already running. | Exit code, prompts before acceptance, candidate and count, previous selection preserved, launch argument delivery and click count through page open |
| 2 | Load unpacked in a fresh Chrome profile with the numbered keyboard instructions. Repeat with two profiles and reopen the guide with old contact already present. | Front app, settings window level before/after open, contact time relative to reopen, step 4 reached without execution, level restored on completion, pane switch, guide close and window close |
| 3 | Visit GitHub signed out then signed in. With iTerm2 first decline consent and inspect the reason, then enable it and press once. Repeat with a non-iTerm2 terminal. | Visible copy, GitHub failure and any independently diagnosed app problem, card before/after each request, successful command count and dismissal, conditional permission sentence |
| 4 | Use only keyboard and VoiceOver in five locales. Switch language in step 3 and edit completed terminal and folder rows. Repeat on a short screen and with a competing error. | Tab order, Return target, orange count, spoken number/name/state/value, transition announcement count, heights, scrolling and focus |
| 5 | Run driver gates per commit and on the queue tip. | Exit codes, test counts, named red and green cases, exact environmental failure output |

## 상정 행위자 — 누가 이 실패를 일으킬 수 있는가

- First-time user with zero, one or several terminals, with usable or empty zoxide, and with repositories elsewhere.
- Existing user upgrading or reinstalling the extension, user returning after dismissal, and user working in two Chrome profiles.
- User changing language during setup, denying iTerm2 consent, or navigating with keyboard or VoiceOver only.
- Chrome and the Native Host can deliver hello, old-format execution, malformed data and failed responses. The installer and operating system can fail folder discovery, opening or registration.

## 비목표 — 건드리지 않는다

- Drag and drop, repository-specific GitHub URL, handling the first permission prompt, synced-button inspection, signing, notarization and Notification Center.
- Chrome extension, relay, request schema, failure codes, command text, input text, repository-entry routing and supported-terminal identities.

## 불변 원칙

- Guide visibility is scoped to General. Apply the guide filter to the shared slot only while the guide is visible. GitHub and Slack retain ordinary problems and their local field diagnostics. Preserve opening-reason order and active checks, including Claude rejection currently styled as a warning.
- In General, remove duplicate terminal-missing variants including cmux, repository-route failures, extension-folder missing and unasked iTerm2 consent from the shared slot. Defer warnings except those that make the first button fail under the current settings. See the warning inventory. Show Native Host registration failures, including incorrect manifest path or extension ID, as errors while guiding. Retain socket errors, explicit permission denial and other non-card errors. GitHub reports request failures. Show only independently diagnosed window problems and existing opening reasons. The first error action, eligible card action, first warning action and visible pane action keep their order. Return follows the winning eligible guide button; the neutral reopen button has no default key.
- Reuse the existing terminal priority iTerm2, WezTerm, Warp, cmux, cmux NIGHTLY, Rex. A saved terminal always wins, even if unavailable. Use the existing unstored fallback as the initial effective choice. Only explicit selection writes the terminal setting. With no installed terminals, put the existing missing-terminal title and reason in card 1.
- Folder completion uses normalized existing directory or a successful, nonempty zoxide listing through the login-shell executable check. Pending/failed probes never count as an entry. Keep repository entry itself unchanged. Suppress candidate when a folder is already set. Use the same validated save path for the picker and suggestion. Card 2 waits for initial tool discovery. With no usable zoxide, show the new folder explanation. When a usable zoxide route exists and the user opens Change, use `app.setup.github.baseDirectory.help`.
- Installer computes the physical checkout parent from its own script location and counts direct child Git working trees in the terminal. Reject physical home and root. Use `open "$INSTALL_DIR/$APP_NAME" --args -setupFolderCandidate "$candidate" -setupFolderRepositoryCount "$count"`. Read and validate the pair from `UserDefaults.argumentDomain`, which is volatile. If discovery fails, the arguments are invalid, or a running app receives no launch arguments, offer the picker. Use this single transport. Display the path as text without listing, resolving symlinks or probing existence in the app until confirmation. Driver verifies launch timing against the merged update path.
- One guide boolean. Initialize it once before the server can record a new request: missing becomes true for preexisting `lastRequestAt`, otherwise false. Completion or explicit dismissal sets true. Window closure alone ends elevation and clears the edit override, and does not mark completion. Keep expansion, Chrome opening, and reopen boundary in memory across language rebuilds.
- Use valid hello or a parsed execution envelope for contact, including legacy clients and rejected commands with valid envelopes. Every reopen waits for new step 3 contact and step 4 success, with steps 1 and 2 recomputed and the first unfinished step expanded. Contact compares actual admission time to reopen, across profiles. Step 4 compares successful execution time to reopen. Use the live-update observation where it covers this and feed valid legacy contact through the same app-local path. Record stage 4 at the execution response boundary, independent of hello, settings requests, terminal test and Slack. Any successful batch row counts. A later Claude delivery failure leaves a successful command successful.
- Chrome opening uses existing copy/open flow and reports preparation, clipboard or open failure before claiming the page opened. After a successful open, float only while step 3 is expanded in General and unfinished. Restore ordinary level on leaving that state, changing pane, hiding the guide or closing the window. Never raise or activate the app to apply the level.
- Later rows show only their number and muted title. Change on completed terminal/folder is a temporary edit override. Pin the card while Change or a folder picker is active, even if tools or requests complete. Restore the first unfinished step when the edit or picker ends. Auto-open Chrome on step 2 confirmation when step 3 is next and needs opening. Preserve current card and stable action roles across locale rebuilds. Use localized accessibility status and announce a settled step change once.
- Documentation and commit messages in English except translated catalogues and READMEs. Keep paragraphs on logical lines. No amend, worktree rollback commands or GUI launch in the agent session. Driver runs full gates. Agent Swift compile, if needed during implementation, uses the supplied `swift build --package-path app --build-tests --disable-sandbox` command with all configured paths below the worktree's `.git/`. Keep scratch files there. Keep loop identifiers out of durable changes.

## 배치 점검 (0라운드)

모드: ultrafast

| 점검 | 결과 |
|---|---|
| Ignore rule and worktree.baseRef | Driver pending |
| Agent first report | `/Users/choongjaelee/Codes/pull-tab-setup-guide-work` · `setup-guide-work` · `daf9d91`; previous `be8078c` |
| Parallel implementer | N/A. Sequential dependencies and overlapping app files |
| Repository overlay and ignore status | Driver pending |
| cmux panel | Driver pending if enabled |
| Dependency sync in baseline and worktree | Driver pending |
| External asset environment | Driver pending |
| First three incremental review durations | Driver pending |

## 작업 항목

| # | 항목 | 부류 | 확정 결함 | 파일 집합 | 의존 | 상태 | 근거 | 승격 |
|---|---|---|---|---|---|---|---|---|
| 1 | Add pure guide state, source facts and protocol tests. Leave the current UI usable. | State and evidence | Contact and first success share a signal | `app/Sources/App/{SetupGuidePresentation,Settings,AppDelegate,HostServer}.swift` · `app/Sources/Core/ToolChecker.swift` · `app/Tests/AppTests/{SetupGuidePresentationTests,HostProtocolTests,HostServerOwnershipTests}.swift` · corresponding Core tool tests | Merged live-update | todo | | |
| 2 | Replace the checklist with General cards. Retain settings when closed and recovery from other panes. | App UI | All steps compete for attention and choices live elsewhere | `app/Sources/App/{SetupGuidePane,SetupWindowController,SetupWindowPresentation,SetupWindowSharedPanel,SetupWindowGeneralPane,SetupWindowGitHubPane,Installer}.swift` · `app/Sources/App/Resources/*.lproj/Localizable.strings` · `app/Tests/AppTests/SetupWindow*Tests.swift` · `app/Tests/AppTests/{SetupWindowTestSupport,CatalogueOwnershipTests,LocalizationCatalogTests}.swift` | 1 snapshot and evidence | todo | | |
| 3 | Provide optional installer candidate. Keep picker-only launches usable. | Installer handoff | Choosing safely requires a supplied path and count | `install.sh` · `app/Sources/App/{AppDelegate,SetupWindowController}.swift` · `app/Tests/AppTests/SetupWindowControllerActionTests.swift` · installer shell fixture | 2 folder card and effects | todo | | |
| 4 | Describe the shipped guide, update completion message and record rationale. | Documentation | Old instructions describe a checklist and first contact | `README.md` · `README.ko.md` · `README.ja.md` · `README.zh-Hant.md` · `install.sh` final message · `CLAUDE.md` · `docs/context/index.md` and setup evidence entry | 2–3 | todo | | |

Commit in table order. Keep new pure state unused by the old checklist until the UI commit. Keep picker-only coverage before introducing installer transport. Keep the old settings panes available after the guide closes. For catalogue ownership, check literal and parameterized production keys, remove orphaned keys, and cover placeholders in each language. Reuse `app.setup.github.baseDirectory.help`, `app.setup.install.chrome.step.{developerMode,keepMode,loadUnpacked,filePicker}` (the first two share numbered step 1), and existing terminal, language, list accessibility, and installer error labels. Keep existing close/choose/reopen keys with the copy below where their scope matches. Verify all consumers before deleting any shared string. In `CatalogueOwnershipTests`, declare the exact app and extension key pair for the repository button name, reusing the existing key-pair convention and checking equality in all five locales. Allow only that pair in the cross-catalogue duplicate check. Match `ext_preset_repo_open` (the accessible name, with 📂 as the current face). Omit terminal permission copy unless iTerm2 is selected and permission has not been granted. Completed row values have no final period.

| Guide copy or key suffix | en | ko | ja | zh-Hans | zh-Hant |
|---|---|---|---|---|---|
| title | First-time setup | 처음 설정 | 初回セットアップ | 首次设置 | 首次設定 |
| terminal (reuse existing label) | Terminal | 터미널 | ターミナル | 终端 | 終端機 |
| folder | Repository folder | 저장소 폴더 | リポジトリのフォルダ | 仓库文件夹 | 儲存庫資料夾 |
| folderHelpWithoutZoxide | Pull Tab looks for repositories in this folder and clones missing ones here. | 이 폴더에서 저장소를 찾고, 없으면 여기에 clone합니다. | このフォルダでリポジトリを探し、なければここに clone します。 | 在此文件夹中查找仓库，找不到时会克隆到这里。 | 在此資料夾中尋找儲存庫，找不到時會複製到這裡。 |
| change | Change | 바꾸기 | 変更 | 更改 | 變更 |
| count, plural-aware | %d repository / %d repositories | 저장소 %d개 | リポジトリ %d 件 | %d 个仓库 | %d 個儲存庫 |
| zoxide summary | Using zoxide | zoxide 사용 | zoxide を使用 | 使用 zoxide | 使用 zoxide |
| useFolder | Use this folder | 이 폴더 사용 | このフォルダを使う | 使用此文件夹 | 使用此資料夾 |
| otherFolder | Choose another folder… | 다른 폴더… | 別のフォルダ… | 选择其他文件夹… | 選擇其他資料夾… |
| chooseFolder | Choose folder… | 폴더 고르기… | フォルダを選択… | 选择文件夹… | 選擇資料夾… |
| chromeTitle | Add the extension to Chrome | Chrome에 확장 추가 | Chrome に拡張機能を追加 | 在 Chrome 中添加扩展程序 | 在 Chrome 中新增擴充功能 |
| chromeIntro | Open the extensions page to add Pull Tab. | 확장 프로그램 페이지를 열어 Pull Tab을 추가하세요. | 拡張機能ページを開いて Pull Tab を追加します。 | 打开扩展程序页面以添加 Pull Tab。 | 開啟擴充功能頁面以新增 Pull Tab。 |
| chromeOpen | Open the extensions page | 확장 프로그램 페이지 열기 | 拡張機能ページを開く | 打开扩展程序页面 | 開啟擴充功能頁面 |
| chromeOpened | The folder path is copied and the extensions page is open in Chrome. | 폴더 경로를 복사하고 Chrome에서 확장 프로그램 페이지를 열었습니다. | フォルダのパスをコピーし、Chrome で拡張機能ページを開きました。 | 已复制文件夹路径并在 Chrome 中打开扩展程序页面。 | 已複製資料夾路徑並在 Chrome 中開啟擴充功能頁面。 |
| chromeReopen | Reopen the extensions page | 확장 프로그램 페이지 다시 열기 | 拡張機能ページを開き直す | 重新打开扩展程序页面 | 重新開啟擴充功能頁面 |
| chromeReceived | Received a request from the extension | 확장에서 요청을 받았습니다 | 拡張機能からリクエストを受け取りました | 已收到扩展程序的请求 | 已收到擴充功能的要求 |
| githubTitle | Press the button on GitHub | GitHub에서 버튼 누르기 | GitHub でボタンを押す | 在 GitHub 上点击按钮 | 在 GitHub 上按下按鈕 |
| githubRepositoryButtonName | Open in Terminal | 터미널에서 열기 | ターミナルで開く | 在终端中打开 | 在終端機中開啟 |
| githubPress | Click [%@] next to the repository name. | 저장소 이름 옆의 [%@]을 누르세요. | リポジトリ名の横にある「%@」を押します。 | 点击仓库名称旁的「%@」。 | 按下儲存庫名稱旁的「%@」。 |
| githubITerm | The first time, macOS asks whether Pull Tab can control iTerm2. Click Allow to open it. | 처음 한 번은 macOS가 iTerm2를 제어해도 되는지 묻습니다. [허용]을 누르면 그대로 열립니다. | 初回は macOS が iTerm2 の操作を許可するか尋ねます。「許可」を押すと開きます。 | 首次使用时，macOS 会询问是否允许控制 iTerm2。点击「允许」即可打开。 | 第一次使用時，macOS 會詢問是否允許控制 iTerm2。按下「允許」即可開啟。 |
| githubOpen | Open GitHub | GitHub 열기 | GitHub を開く | 打开 GitHub | 開啟 GitHub |
| githubSignIn | If you don't see the button, sign in to GitHub. | 버튼이 보이지 않으면 GitHub에 로그인하세요. | ボタンが表示されない場合は GitHub にログインしてください。 | 如果看不到按钮，请登录 GitHub。 | 如果看不到按鈕，請登入 GitHub。 |
| dismissSetupGuide | Close guide | 안내 닫기 | セットアップ案内を閉じる | 关闭设置指南 | 關閉設定指南 |
| showSetupGuide | Setup guide | 설치 안내 | セットアップ案内 | 设置指南 | 設定指南 |
| accessibility state, localized row format with optional value | Step %1$d: %2$@, %3$@. Complete / Current / Pending | %1$d단계 %2$@, %3$@. 완료 / 진행 중 / 대기 | ステップ %1$d、%2$@、%3$@。完了 / 現在 / 未完了 | 第 %1$d 步，%2$@，%3$@。已完成 / 当前 / 待完成 | 第 %1$d 步，%2$@，%3$@。已完成 / 目前 / 待完成 |

| Keys to retire (prefix `app.setup.install.`) |
|---|
| `accessibilityLabel` |
| `chrome.complete` |
| `chrome.feedback` |
| `chrome.title` |
| `chrome.folderMissing` |
| `chrome.folderReady` |
| `closeGuide.accessibilityLabel` |
| `github.complete` |
| `github.completeTitle` |
| `github.pending` |
| `github.pendingTitle` |
| `nativeHost.complete` |
| `nativeHost.problem.notRegistered` |
| `nativeHost.problem.wrongExtensionID` |
| `nativeHost.problem.wrongPath` |
| `nativeHost.title` |

## 결정 원장

| # | 유형 | 주장/위험 | 결정 | 근거 | 잔여 불확실성 |
|---|---|---|---|---|---|
| D1 | 사용자 | Reopen after dismissal or completion | Use the same first-unfinished rule. Require new contact and success | Assignment 1 | |
| D2 | 사용자 | Mixed batch or later Claude delivery failure | One successful item qualifies. Later input failure leaves command success intact | Assignment 1 | |
| D3 | 사용자 | First execution failure | GitHub owns request failure copy. Window shows existing diagnostics only | Assignment 1 | |
| D4 | 사용자 | Launch arguments unavailable | Use volatile defaults arguments when delivered. Use picker otherwise | Local Foundation probe, two invocations | LaunchServices delivery stays a driver check |
| D5 | 사용자 | Warnings during guide | Show warnings that block the first button. Retain existing opening reasons | Warning inventory below | |
| D6 | 사용자 | Card copy, names and permissions | Use route-specific folder help, clipboard confirmation, no final periods on completed values, matched repository name and conditional iTerm2 text. Reuse missing-terminal copy | Assignment 1 | |
| D7 | 사용자 | Asynchronous refresh during edits | Pin edited card and open picker. Wait in card 2 for first tool check | Assignment 1 | |

## 전수 소탕 표

| 대상 | 판정 | 코드로 알 수 없는 이유 또는 파일:행 |
|---|---|---|
| Default terminal selection | Reuse existing order and stored-choice precedence | `../pull-tab-settings-panes/app/Sources/App/Settings.swift:9` and `:21` |
| Historical request marker | Preserve for migration and diagnostics. Reject as a live execution oracle | `../pull-tab-settings-panes/app/Sources/App/HostServer.swift:240` precedes parsing. Live-update D11 excludes hello |
| Existing checklist dismissal and reopen | Replace transient checklist flags with guide completion and reopen boundary | `../pull-tab-settings-panes/app/Sources/App/SetupWindowController.swift:1246` |
| Shared and pane problems | Filter only when the General guide is actually visible. Preserve other panes and opening reasons | `../pull-tab-settings-panes/app/Sources/App/SetupWindowPresentation.swift:353` · `../pull-tab-settings-panes/app/Sources/App/SetupWindowGitHubPane.swift:323` |
| Chrome opening and default action | Reuse the installer action and primary arbitration. Existing void open cannot support the success sentence | `../pull-tab-settings-panes/app/Sources/App/SetupWindowController.swift:325` · `../pull-tab-settings-panes/app/Sources/App/SetupWindowSharedPanel.swift:181` |
| Installer candidate | User consent must precede app filesystem probes | `install.sh:9` · `install.sh:237` |
| Command handling, relay and extension | Preserve wire results and all execution paths. Add observation at the app boundary | `../pull-tab-settings-panes/app/Sources/App/HostServer.swift:295` · `../pull-tab-settings-panes/app/Sources/Core/Request.swift:425` |

| Warning in the predecessor presentation | While guide is visible | Evidence |
|---|---|---|
| Stored repository directory missing | Covered by card 2 if there is no usable zoxide route. Defer the warning | `SetupWindowPresentation.swift:228` |
| Active Claude rejection | Keep as an opening reason | `SetupWindowPresentation.swift:368` |
| Manifest wrong relay path or extension ID | Show as registration errors | `SetupWindowPresentation.swift:390`–`:392` |
| iTerm2 not determined, target not running, unknown status | Defer. The first button can request permission or launch the target, and unknown status alone does not prove failure | `SetupWindowPresentation.swift:428`–`:436` |
| Rex not running | Show for background placement when the probe yields no client. Foreground can start Rex, so defer there | `SetupWindowPresentation.swift:443` · `Core/RexLaunch.swift:144`–`:155` |
| Rex Remote Control off | Show for foreground placement. Launch preflights the permission before creation | `SetupWindowPresentation.swift:444` · `Core/RexLaunch.swift:47`–`:56` |
| Warp Accessibility required | Defer. The repository button schedules no Claude input | `SetupWindowPresentation.swift:456` · `extension/defaults.js` repo.open |
| cmux not running or status check failed | Defer. Execution can launch and retry, and a probe failure alone is inconclusive | `SetupWindowPresentation.swift:466`–`:474` |
| Missing gh | Defer. A local repository can open without gh | `SetupWindowPresentation.swift:486`–`:496` |
| Missing zoxide with configured folder | Defer. Folder fallback works. The critical no-route case belongs in card 2 | `SetupWindowPresentation.swift:486`–`:496` |
| Claude unavailable or not executable | Defer. The repository button does not run Claude | `SetupWindowPresentation.swift:484` and `:499` |
| Stale loaded extension | Defer. The older extension can execute | `../pull-tab-live-update/docs/plans/live-update.md:127` |

## 라운드 로그

### R0

#### 설계 리뷰

- Draft accepted with Assignment 1 changes. Foundation probe completed. Implementation and driver gates pending predecessor merges.

## 열린 질문

- None awaiting a decision. Driver verifies real LaunchServices delivery and the other live cases listed above.
