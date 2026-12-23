# setup-guide

- Procedure authority · drive-agent-loop
- Target · Pull Tab macOS app and installer
- Start · `66a31a567aa1b444a848a9879a37ed6fcda83b80`
- Baseline · `66a31a567aa1b444a848a9879a37ed6fcda83b80`, with live-update ending at `a9af8e42490a803e6560795541372de15c8f4c1e`. Worktree · `setup-guide-work`
- Current · Plan accepted. Predecessors merged. State and evidence changes await driver verification.
- Latest verifier decision · Unrequested

## 배경 — 확인한 원천

- [Settings panes source](../../app/Sources/App/) · General hosts the guide and terminal controls. GitHub owns the repository folder field, and the shared panel owns problem blocks and primary-action arbitration.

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
- Corpus · Five app catalogues, four install READMEs, six terminal selections including both cmux channels, the scenario rows below, and installer fixtures with spaces, Unicode, leading dashes, symlinked checkout, sibling worktree with a .git file, ordinary directory, nested checkout, unreadable child, home and root. Count direct child directories with a .git directory, including the installer checkout. Record fixture counts when run.
- Partial failure · Saving a chosen folder and opening Chrome are separate outcomes. Keep the saved folder if extension preparation or Chrome opening fails, leave step 3 retryable, and keep its window level normal until open succeeds. Picker cancellation changes neither. Reopening Chrome may copy the path again. No retries of command execution. A successful server execution counts even if writing its reply fails.

| Actor or observation | Terminal | Folder | Chrome | GitHub | Expanded | Visible problem |
|---|---|---|---|---|---|---|
| Only iTerm2, fresh install | ✓ iTerm2 | Pending | Pending | Pending | 2, candidate if supplied or picker | None for unasked permission |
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
| Change terminal or folder | Current facts | Current facts | Current | Current | Menu or picker opens outside the guide; the earliest unfinished card remains visible | Visible-guide filter |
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
- Folder completion uses normalized existing directory or a successful, nonempty zoxide listing through the login-shell executable check. Pending/failed probes never count as an entry. Keep repository entry itself unchanged. Suppress candidate when a folder is already set. Use the same validated save path for the picker and suggestion. The picker supports creating a folder. Report a rejected path with the GitHub field’s localized reason in card 2 when expanded and in a warning sheet otherwise. Card 2 offers the candidate or picker immediately while tool discovery runs. With no usable zoxide, show the new folder explanation. When a usable zoxide route exists and the user opens Change, use `app.setup.github.baseDirectory.help`.
- Installer computes the physical checkout parent from its own script location and counts direct readable child directories with a .git directory in the terminal. Require at least two. Reject physical home, root, and parents inside a Git work tree. Use `open "$INSTALL_DIR/$APP_NAME" --args -setupFolderCandidate "$candidate" -setupFolderRepositoryCount "$count"`. Read and validate the pair from `UserDefaults.argumentDomain`, which is volatile. If discovery fails, the arguments are invalid, or a running app receives no launch arguments, offer the picker. Use this single transport. Display the path as text without listing, resolving symlinks or probing existence in the app until confirmation. Driver verifies launch timing against the merged update path.
- One guide boolean. Initialize it once before the server can record a new request: missing becomes true for preexisting `lastRequestAt`, otherwise false. Completion or explicit dismissal sets true. Window closure ends elevation and the reopened session without marking completion. Preserve Chrome opening for first-time setup and keep the reopen boundary and Chrome opening across language rebuilds.
- Use valid hello or a parsed execution envelope for contact, including legacy clients and rejected commands with valid envelopes. Every reopen waits for new step 3 contact and step 4 success, with steps 1 and 2 recomputed and the first unfinished step expanded. Contact compares actual admission time to reopen, across profiles. Step 4 compares the successful request’s arrival time to reopen and uses the repository route captured before execution. Use the live-update observation where it covers this and feed valid legacy contact through the same app-local path. Record stage 4 at the execution response boundary, independent of hello, settings requests, terminal test and Slack. Any successful batch row counts. A later Claude delivery failure leaves a successful command successful.
- Chrome opening uses existing copy/open flow and reports preparation, clipboard or open failure before claiming the page opened. After a successful open, float only while step 3 is expanded in General and unfinished. Restore ordinary level on leaving that state, changing pane, hiding the guide or closing the window. Never raise or activate the app to apply the level.
- Later rows show only their number and muted title. Change opens a terminal menu or folder panel outside the card. The guide continues to show the first unfinished step. Auto-open Chrome on step 2 confirmation when step 3 is next and needs opening. Preserve current card and stable action roles across locale rebuilds. Use localized accessibility status and announce a settled step change once.
- Documentation and commit messages in English except translated catalogues and READMEs. Keep paragraphs on logical lines. No amend, worktree rollback commands or GUI launch in the agent session. Driver runs full gates. Agent Swift compile, if needed during implementation, uses the supplied `swift build --package-path app --build-tests --disable-sandbox` command with all configured paths below the worktree's `.git/`. Keep scratch files there. Keep loop identifiers out of durable changes.

## 배치 점검 (0라운드)

모드: ultrafast

| 점검 | 결과 |
|---|---|
| Ignore rule and worktree.baseRef | Driver pending |
| Agent first report | `/Users/choongjaelee/Codes/pull-tab-setup-guide-work` · `setup-guide-work` · `66a31a5`; previous `a9af8e4` |
| Parallel implementer | N/A. Sequential dependencies and overlapping app files |
| Repository overlay and ignore status | Driver pending |
| cmux panel | Driver pending if enabled |
| Dependency sync in baseline and worktree | Driver pending |
| External asset environment | Driver pending |
| First three incremental review durations | Driver pending |

## 작업 항목

| # | 항목 | 부류 | 확정 결함 | 파일 집합 | 의존 | 상태 | 근거 | 승격 |
|---|---|---|---|---|---|---|---|---|
| 1 | Add pure guide state, source facts and protocol tests. Leave the current UI usable. | State and evidence | Contact and first success share a signal | `app/Sources/App/{SetupGuidePresentation,Settings,AppDelegate,HostServer,SetupWindowPresentation,SetupWindowController}.swift` · `app/Sources/Core/ToolChecker.swift` · `app/Tests/AppTests/{SetupGuidePresentationTests,HostProtocolTests}.swift` · corresponding Core tool tests | Merged live-update | wip | | |
| 2 | Replace the checklist with General cards. Retain settings when closed and recovery from other panes. | App UI | All steps compete for attention and choices live elsewhere | `app/Sources/App/{SetupGuidePane,SetupWindowController,SetupWindowPresentation,SetupWindowSharedPanel,SetupWindowGeneralPane,SetupWindowSlackPane,SetupGuidePresentation,Settings}.swift` · `app/Sources/App/Resources/*.lproj/Localizable.strings` · `app/Tests/AppTests/SetupWindow*Tests.swift` · `app/Tests/AppTests/{SetupWindowTestSupport,CatalogueOwnershipTests,LocalizationCatalogTests}.swift` | 1 snapshot and evidence | verified | swift test 0: CoreTests 614, AppTests 328 | |
| 3 | Provide optional installer candidate. Keep picker-only launches usable. | Installer handoff | Choosing safely requires a supplied path and count | `tools/install-app.sh` · `app/Sources/App/{AppDelegate,SetupWindowController,SetupGuidePresentation}.swift` · `app/Tests/AppTests/{SetupWindowControllerActionTests,SetupGuidePresentationTests}.swift` · `tests/install-swap.test.js` | 2 folder card and effects | verified | swift test 0: CoreTests 614, AppTests 330 · node --test 658 | |
| 4 | Describe the shipped guide, update completion message and record rationale. | Documentation | Old instructions describe a checklist and first contact | `README.md` · `README.ko.md` · `README.ja.md` · `README.zh-Hant.md` · `install.sh` final message · `CLAUDE.md` · `docs/context/index.md` and setup evidence entry | 2–3 | claimed | node --test 0: 670 tests · locales 0: 5 catalogues | |

Commit in table order. Keep new pure state unused by the old checklist until the UI commit. Keep picker-only coverage before introducing installer transport. Keep the existing settings panes available after the guide closes. For catalogue ownership, check literal and parameterized production keys, remove orphaned keys, and cover placeholders in each language. Reuse `app.setup.github.baseDirectory.help`, `app.setup.install.chrome.step.{developerMode,keepMode,loadUnpacked,filePicker}` (the first two share numbered step 1), and existing terminal, language, list accessibility, and installer error labels. Keep existing close/choose/reopen keys with the copy below where their scope matches. Verify all consumers before deleting any shared string. In `CatalogueOwnershipTests`, check that the guide sentence contains the extension catalogue name `ext_preset_terminal` in every locale. Omit terminal permission copy unless iTerm2 is selected and permission is neither granted nor denied. Completed row values have no final period.

| Key | en | ko | ja | zh-Hans | zh-Hant |
|---|---|---|---|---|---|
| title | First-time setup | 처음 설정 | 初回セットアップ | 首次设置 | 首次設定 |
| folder.help | Pull Tab looks for repositories in this folder and clones missing ones here. | 이 폴더에서 저장소를 찾고, 없으면 여기에 clone합니다. | このフォルダでリポジトリを探し、なければここに clone します。 | 在此文件夹中查找仓库，找不到时会 clone 到这里。 | 在此資料夾中尋找儲存庫，找不到時會 clone 到這裡。 |
| folder.count | Repositories: %d | 저장소 %d개 | リポジトリ %d 件 | %d 个仓库 | %d 個儲存庫 |
| folder.zoxide | Using zoxide | zoxide 사용 | zoxide を使用 | 使用 zoxide | 使用 zoxide |
| folder.use | Use this folder | 이 폴더 사용 | このフォルダを使う | 使用此文件夹 | 使用此資料夾 |
| folder.other | Choose another folder… | 다른 폴더… | 別のフォルダ… | 选择其他文件夹… | 選擇其他資料夾… |
| chrome.title | Add the extension to Chrome | Chrome에 확장 추가 | Chrome に拡張機能を追加 | 将扩展程序添加到 Chrome | 將擴充功能加到 Chrome |
| chrome.intro | Open Chrome's Extensions page, then add Pull Tab there. | Chrome의 확장 프로그램 페이지를 열고, 거기에 Pull Tab을 추가합니다. | Chrome の拡張機能ページを開き、そこに Pull Tab を追加します。 | 打开 Chrome 的扩展程序页面，然后在那里添加 Pull Tab。 | 開啟 Chrome 的擴充功能頁面，然後在那裡加入 Pull Tab。 |
| chrome.opened | The extension folder path is copied, and the Extensions page is open in Chrome. | 확장 폴더 경로를 복사하고, Chrome에서 확장 프로그램 페이지를 열었습니다. | 拡張機能フォルダのパスをコピーし、Chrome で拡張機能ページを開きました。 | 已复制扩展程序文件夹的路径，并在 Chrome 中打开了扩展程序页面。 | 已複製擴充功能資料夾的路徑，並在 Chrome 中開啟了擴充功能頁面。 |
| chrome.reopen | Reopen the Extensions page | 확장 프로그램 페이지 다시 열기 | 拡張機能ページを開き直す | 再打开一次扩展程序页面 | 再開啟一次擴充功能頁面 |
| chrome.openFailed | Could not open Chrome. Check that Google Chrome is installed. | Chrome을 열지 못했습니다. Google Chrome이 설치되어 있는지 확인하세요. | Chrome を開けませんでした。Google Chrome がインストールされているか確認してください。 | 无法打开 Chrome。请确认已安装 Google Chrome。 | 無法開啟 Chrome。請確認已安裝 Google Chrome。 |
| chrome.received | Request received from the extension | 확장에서 요청을 받았습니다 | 拡張機能からリクエストを受信しました | 已收到扩展程序的请求 | 已收到擴充功能的請求 |
| github.title | Press the button on GitHub | GitHub에서 버튼 누르기 | GitHub でボタンを押す | 在 GitHub 上按下按钮 | 在 GitHub 上按下按鈕 |
| github.press | Press [Terminal] next to the repository name. | 저장소 이름 옆의 [터미널]을 누르세요. | リポジトリ名の横にある「ターミナル」を押してください。 | 按下仓库名称旁的“终端”。 | 按下儲存庫名稱旁的「終端機」。 |
| github.iterm | The first time, macOS asks whether to allow control of iTerm2. Press Allow and the tab opens. | 처음 한 번은 macOS가 iTerm2를 제어해도 되는지 묻습니다. [허용]을 누르면 그대로 열립니다. | 初回のみ、macOS が iTerm2 の制御を許可するか尋ねます。「許可」を押すとそのまま開きます。 | 首次使用时，macOS 会询问是否允许控制 iTerm2。按下“允许”后会直接打开。 | 第一次使用時，macOS 會詢問是否允許控制 iTerm2。按下「允許」後會直接開啟。 |
| github.open | Open GitHub | GitHub 열기 | GitHub を開く | 打开 GitHub | 開啟 GitHub |
| github.signIn | If you don't see the button, sign in to GitHub. | 버튼이 보이지 않으면 GitHub에 로그인하세요. | ボタンが見えない場合は、GitHub にログインしてください。 | 如果看不到按钮，请登录 GitHub。 | 如果看不到按鈕，請登入 GitHub。 |
| step.label | Step %1$d: %2$@ | %1$d단계: %2$@ | ステップ %1$d: %2$@ | 第 %1$d 步：%2$@ | 第 %1$d 步：%2$@ |
| state.current | Current step | 진행 중 | 現在のステップ | 当前步骤 | 目前步驟 |
| state.pending | Not started | 시작 전 | 未着手 | 未开始 | 尚未開始 |

- Reuse the existing terminal, folder, picker, Chrome opener, done and language keys. Use `app.button.change` in both the guide and Slack shortcut controls.
- Existing key updates follow.

| Key | en | ko | ja | zh-Hans | zh-Hant |
|---|---|---|---|---|---|
| app.setup.action.dismissSetupGuide | Close guide | 안내 닫기 | 案内を閉じる | 关闭指南 | 關閉指南 |
| app.setup.action.openBaseDirectorySettings | Choose a repository folder | 저장소 폴더 정하기 | リポジトリフォルダを選ぶ | 选择仓库文件夹 | 選擇儲存庫資料夾 |
| app.setup.problem.noEntry.title | (unchanged) | (그대로) | (unchanged) | 没有可进入仓库的方式 | (unchanged) |
| app.setup.problem.noEntry.cause | zoxide is unavailable and no repository folder is set, so the default command cannot enter a repository. Set a repository folder or install zoxide. | zoxide가 없고 저장소 폴더도 정하지 않아 기본 명령이 저장소로 이동하지 못합니다. 저장소 폴더를 정하거나 zoxide를 설치하세요. | zoxide がなく、リポジトリフォルダも未設定のため、既定のコマンドでリポジトリに移動できません。リポジトリフォルダを設定するか zoxide をインストールしてください。 | zoxide 不可用，且未设置仓库文件夹，因此默认命令无法进入仓库。请设置仓库文件夹或安装 zoxide。 | zoxide 無法使用，且未設定儲存庫資料夾，因此預設命令無法進入儲存庫。請設定儲存庫資料夾或安裝 zoxide。 |
| app.setup.problem.zoxide.cause | Commands still work because they enter repositories through the repository folder you set. | 버튼은 정해 둔 저장소 폴더로 이동하므로 계속 동작합니다. | 設定済みのリポジトリフォルダを使って移動できるため、ボタンは動作します。 | 按钮仍可通过已设置的仓库文件夹进入仓库，因此可以正常工作。 | 按鈕仍可透過已設定的儲存庫資料夾進入儲存庫，因此可以正常運作。 |
| app.setup.problem.zoxide.effect | Install zoxide with brew install zoxide to jump to repositories outside the repository folder. | 저장소 폴더 밖의 저장소로도 이동하려면 zoxide를 설치하세요(brew install zoxide). | リポジトリフォルダの外にあるリポジトリにも移動するには、brew install zoxide で zoxide をインストールしてください。 | 使用 brew install zoxide 安装 zoxide 后，也可以跳转到仓库文件夹之外的仓库。 | 使用 brew install zoxide 安裝 zoxide 後，也可以跳轉到儲存庫資料夾以外的儲存庫。 |
| app.setup.github.baseDirectory.noZoxide | No repository folder is set and zoxide is unavailable, so buttons have no repository location. | 저장소 폴더를 정하지 않았고 zoxide도 없어, 버튼이 저장소 위치를 찾을 수 없습니다. | リポジトリフォルダが設定されておらず zoxide もないため、ボタンの移動先がありません。 | 尚未设置仓库文件夹，且 zoxide 不可用，按钮没有可进入仓库的位置。 | 尚未設定儲存庫資料夾，且 zoxide 無法使用，按鈕沒有可進入儲存庫的位置。 |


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
| `nativeHost.title` |

Remove `app.button.installInChrome` once the checklist is removed.

## 결정 원장

| # | 유형 | 주장/위험 | 결정 | 근거 | 잔여 불확실성 |
|---|---|---|---|---|---|
| D1 | 사용자 | Reopen after dismissal or completion | Use the same first-unfinished rule. Require new contact and success | Assignment 1 | |
| D2 | 사용자 | Mixed batch or later Claude delivery failure | One successful item qualifies. Later input failure leaves command success intact | Assignment 1 | |
| D3 | 사용자 | First execution failure | GitHub owns request failure copy. Window shows existing diagnostics only | Assignment 1 | |
| D4 | 사용자 | Launch arguments unavailable | Use volatile defaults arguments when delivered. Use picker otherwise | Local Foundation probe, two invocations | LaunchServices delivery stays a driver check |
| D5 | 사용자 | Warnings during guide | Show warnings that block the first button. Retain existing opening reasons | Warning inventory below | |
| D6 | 사용자 | Card copy, names and permissions | Use route-specific folder help, clipboard confirmation, no final periods on completed values, matched repository name and conditional iTerm2 text. Reuse missing-terminal copy | Assignment 1 | |
| D7 | 사용자 | Asynchronous refresh during edits | Open the chooser outside the card. Wait in card 2 for first tool check | Assignment 1 | |
| D8 | 드라이버 | Observe success before replying | Mark setup finished and notify only if the selected terminal is installed and a repository route is ready at success | Assignment: facts and pure model | |
| D9 | 드라이버 | Tool discovery and contact | Reuse observed extension evidence. Cache zoxide history and notify even when the tool check gives no answer | Assignment: facts and pure model | 바뀜 |
| D10 | 사용자 | Configured folder is missing | Step 2 stays incomplete without zoxide history | Follow-up assignment | 바뀜 |
| D11 | 사용자 | Change and recovery | Change opens a menu or picker without changing the card. Chrome recovery uses the first unfinished step and remembers the opened page. GitHub and Slack keep their problem conditions with updated copy | Guide UI assignment | |
| D12 | 드라이버 | Repository count | Count direct readable child directories with a .git directory. Linked worktrees and submodules have a .git file and are excluded | Installer handoff assignment | |
| D13 | 드라이버 | Repository folder confidence | Require at least two repositories. Suppress suggestions for physical home, root, and any parent inside a Git work tree | Installer handoff assignment | |
| D14 | 드라이버 | Chrome installation button names | Use Chrome’s translated labels and pin them in a table-driven test | Chrome 159 locale.pak, 2026-12-23 | |
| D15 | 드라이버 | Independent review | Snapshot request readiness and arrival. Serialize Chrome opens, offer the folder picker immediately, focus guide controls and distinguish Change labels. Exclude symlink children and describe terminal opening | First independent review | Keep missing-folder zoxide status, path restrictions, Change behavior, vanished candidates, language rebuild feedback and extension-folder errors unchanged |
| D16 | Driver | Second independent review | Check zoxide history on terminal opening, clear the satisfied reopen timestamp, reject vanished candidates, surface missing extension folders after contact on step 4, and deduplicate Chrome opens by address | Second independent review | 바뀜 |
| D17 | Driver | Folder step | An existing folder or an explicit answer completes step 2. Store the answer alongside the guide completion flag. Judge the answer at request arrival, at launch and on success and treat a missing folder as no folder in the guide. | Fifth independent review | |

## 전수 소탕 표

| 대상 | 판정 | 코드로 알 수 없는 이유 또는 파일:행 |
|---|---|---|
| Default terminal selection | Reuse existing order and stored-choice precedence | `app/Sources/App/Settings.swift:9` and `:21` |
| Historical request marker | Preserve for migration and diagnostics. Reject as a live execution oracle | `app/Sources/App/HostServer.swift:272` precedes parsing. Live-update D11 excludes hello |
| Existing checklist dismissal and reopen | Replace transient checklist flags with guide completion and reopen boundary | `app/Sources/App/SetupWindowController.swift:1252` |
| Shared and pane problems | Filter only when the General guide is actually visible. Preserve other panes and opening reasons | `app/Sources/App/SetupWindowPresentation.swift:368` · `app/Sources/App/SetupWindowGitHubPane.swift:323` |
| Chrome opening and default action | Reuse the installer action and primary arbitration. Existing void open cannot support the success sentence | `app/Sources/App/SetupWindowController.swift:325` · `app/Sources/App/SetupWindowSharedPanel.swift:181` |
| Installer candidate | User consent must precede app filesystem probes | `install.sh:9` · `install.sh:237` |
| Command handling, relay and extension | Preserve wire results and all execution paths. Add observation at the app boundary | `app/Sources/App/HostServer.swift:329` · `app/Sources/Core/Request.swift:425` |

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
| Stale loaded extension | Defer. The older extension can execute | `app/Sources/App/ExtensionVersionEvidence.swift` |

## 라운드 로그

### R0

#### 설계 리뷰

- Draft accepted with Assignment 1 changes. Foundation probe completed. Predecessor merges are present. Driver gates pending.

## 열린 질문

- Driver verifies real LaunchServices delivery.
