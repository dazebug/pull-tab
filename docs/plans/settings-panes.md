# settings-panes

- Procedure source of truth is drive-agent-loop. Reload the skill and reread this plan after compaction or session replacement.
- Target is Pull Tab, primarily `app/`.
- Starting commit is `bf2a3771cb794f891df152e6e05ebf54e7730e0d`.
- Baseline and working checkout are `/Users/choongjaelee/Codes/pull-tab-settings-panes-work` on `settings-panes-work`. Implement on plum-palette. The driver will direct the rebase after both PRs land.
- Current round is R0, draft. Promotion and review are pending. The driver has yet to run the gates.
- Latest reviewer verdict is unrequested. No transcript.

## 배경 — 확인한 원천

- [Repository conventions](../../CLAUDE.md) and [decision index](../context/index.md) establish the app/extension boundary and the evidence required for durable documentation.
- [Setup window design](../context/setup-window-design.md) defines opening order, request receipt semantics, and primary action ownership.
- [Slack shortcut](../context/slack-thread-shortcut.md), [activation](../context/tab-activation.md), [cmux placement](../context/cmux-integration.md), and [Rex list runs](../context/rex-integration.md) establish the runtime behavior depicted by the previews.
- [Localization](../context/localization.md) and [testing](../context/testing.md) establish catalogue ownership, draft preservation, and offscreen layout settling.
- Local mockup source is `/Users/choongjaelee/Codes/terminal-checkout-mockups/ui-refactor/plan.md` item 6 and its six `img/app-*.png` settings states. Images govern depicted states. The assignment governs other states.
- Inspected `git log origin/plum-palette..origin/actionable-failures -- app docs` and the changes in `3a7c3c9` and `3489ddd`. Keep typed failure replies, proof of non-delivery, pre-write iTerm2 permission classification, and the narrowed cmux refusal classification. Keep the integrated app's localized iTerm2 denial path and problem actions. Read d48342df14e4e2b6940557744fd165afb05f7a4c in the actionable-failures checkout. Its routing and iTerm2 copy remain authoritative after integration.

## 목표

Show three task-specific panes under the Pull Tab title at 760 pt, with shared problem and installation content first.

Put tools and diagnostic detail in General Help, GitHub editing and applicable placement in GitHub, and Slack controls behind their configuration predicates.

Keep previews consistent with the selected terminal, activation, effective placement and Slack configuration.

Preserve saved settings, request handling, first-open routing and in-progress drafts.

## 완료의 정의

- Required failures to reproduce include a named preview for a stale inactive name, a fresh Slack installation with a red folder error, a login setting that disappears after shortcut deletion, multiple orange actions, and hidden controls reachable by keyboard or accessibility.
- Acceptance oracle is offscreen AppKit tests through shared `SetupWindowTestSupport.settle`, controller action and presentation tests, `CatalogueOwnershipTests`, and driver gates. Add failing assertions first and record exit codes and executed counts for red and green. The driver checks each translation and the six visual states. Use the assigned Swift build command with caches under `.git/` for local compile verification if needed. This draft ran zero tests.
- Corpus is six terminal choices, eleven placement cases (three non-placement, three each for the two cmux channels, and two for Rex), each cmux name mode and both activation modes, the six PNGs, five locales, and the Slack product of folder (empty, usable, invalid, missing), shortcut (absent, stored), login (disabled, enabled, awaiting approval, error), and message (empty, stored). Include a shortcut deletion transition and registration/recording failures. Exercise long paths and long workspace names in all locales at a constrained screen height. Assert usable scrolling, wrapping, focus traversal and accessibility visibility.
- Pair the cmux name and identity writes in one committed field action and redraw after both writes. Retain the existing keys and runtime parsing. Repeatedly committing the same value has the same result. No execution retry or settings migration is required.

## 상정 행위자 — 누가 이 실패를 일으킬 수 있는가

- New user can leave Slack unused and select a terminal without knowing its placement vocabulary.
- Returning user can reopen saved shortcut, login and workspace settings, including historical combinations of raw values.
- macOS can revoke permission, defer login approval, or impose smaller screen bounds, larger text and increased contrast.
- Keyboard-only and screen reader users can traverse fields, trigger Return, and inspect why a control is disabled.

## 비목표 — 건드리지 않는다

- Extension sources and assets, installer and update behavior, icon artwork, installation guide structure and wording, Slack request behavior, and README images.
- New preferences, terminal execution changes and migration of existing persisted values.

## 불변 원칙

- Preserve shared problem order, guards, wording, recovery actions and their lifetimes. Preserve first-open pane, scroll and drafts across language changes, hotkey recording and cancellation, and the existing action paths. Keep Slack live writes and commit the GitHub name on focus loss or Return.
- Use one primary-action selection per redraw and pane transition. Priority is first visible error action, current install action, first visible warning action, then eligible visible pane action. Install alone takes Return. Field Return commits the edit.
- A request timestamp means receipt of a frame. Keep both visible timestamp rows neutral and without a status symbol.
- Use the designated clone only. No branch switch, merge, cherry-pick, amend, stash, restore or destructive reset. Scratch files under `.git/`. No on-screen AppKit tests or forced layout. Driver owns gates. If a toggle is needed, use reversible patches.
- Keep docs and code comments in English, with logical Markdown lines. No loop IDs in implementation changes.

## 배치 점검 (0라운드)

모드: ultrafast

| Check | Result |
|:--|:--|
| Worktree ignore | Driver pending |
| Base ref setting | Driver pending |
| Agent first report | `/Users/choongjaelee/Codes/pull-tab-settings-panes-work`, `settings-panes-work`, `bf2a377` then `98ab065` |
| Parallel implementers | N/A for draft. App items share controller and view contracts |
| Repo overlay | Driver pending |
| cmux panel | Driver pending if enabled |
| Dependency synchronization | Driver pending |
| Local asset environment | Six PNGs read via absolute paths. No environment variable required for draft |
| First three incremental review times | Pending |

## 작업 항목

| # | Item | Class | Confirmed defect | File set | Depends on | State | Evidence | Promotion |
|:--|:--|:--|:--|:--|:--|:--|:--|:--|
| 1 | Window geometry, shared preview card, title, primary action and problem layout | App shell | Inconsistent fixed geometry and no pane-action fallback | `app/Sources/App/SetupWindow*.swift`, `app/Sources/App/Theme.swift`, relevant `app/Tests/AppTests/SetupWindow*.swift` | — | verified | offscreen AppKit 89 tests exit 0 before the commit; red 18 assertions in SetupWindowLayoutTests on the previous tree | |
| 2 | General and Help | General | Diagnostics crowd controls | General pane, controller, General tests and five app catalogues | 1 | verified | 드라이버 실행: node 435 · locales · Swift CoreTests 603(건너뜀 1) + AppTests 278, 모두 종료 코드 0. 화면 밖 촬영 26장을 시안과 대조. | |
| 3 | GitHub and placement name | GitHub | Edit action is misplaced and the identity control duplicates the name field | GitHub pane, controller, settings, GitHub and placement tests and five app catalogues | 1 | verified | 드라이버 게이트: node 435 통과, locales 0, CoreTests 603(건너뜀 1) + AppTests 281, 화면 33장 중 12장 시안 대조 | |
| 4 | Slack configuration and preview | Slack | Unused Slack looks broken | Slack pane, controller, Slack tests and five app catalogues | 1 | verified | 드라이버 게이트: node 435 통과, locales 0, CoreTests 603(건너뜀 1) + AppTests 283, 화면 3장 시안 대조 | |
| 5 | Align instructions and decisions | Docs | Obsolete actions and notice policy | Four root README files, `docs/new-terminal-checklist.md`, `docs/context/setup-window-design.md`, `docs/context/cmux-integration.md` | 2, 3, 4 | verified | 드라이버가 diff 전체와 처분표를 읽음, node 435 통과, locales 0 | |
| 6 | External review corrections | Settings behavior and copy | Save order, recording admission, accessibility help, scoped feedback, Slack preview, restart warning and Rex instructions | App controller and panes, Core Slack request, regression tests, four READMEs and two context records | 1, 2, 3, 4, 5 | verified | 재실행: node 436 · locales 0 · swift 603(1 skipped)+286 · 캡처 33장 → 전부 종료 0 | A background WezTerm failure followed by cmux denial kept orange on the old action. Terminal recovery now follows the terminal recorded with each failure. |

1. Centralize window width 760, left 390, gap 28, right 292 and outer inset 25. Derive shared inner width 710. Reuse the same preview card layout with panel fill, title inside and wrapping caption below. Preserve the guide and problem stacks and use their existing action objects in the primary selection. Refresh the key-view chain and accessibility children when applicable rows are added or removed. Keep the existing screen-height clamp and scroll path.
2. General orders terminal and test, activation, and language. Keep test progress/results and delayed restart UI. Show the scheduled-input caveat only under Warp's locked activation and in Help. Remove the identity header and inline diagnostic. Put a divider, relative receipt/empty text and Help below both columns. Help includes the version, installation replay only when the guide is hidden, every existing diagnostic row, cmux config action and cmux/Rex rechecks, and the existing direct-input warning. General preview draws two literal sample commands and uses effective activation, with a workspace for either cmux channel.
3. GitHub uses the existing extension receipt predicate and options action. Place the edit button first. Use one folder hint slot with existing advisories taking precedence over standard help. Render placement only for cmux stable/NIGHTLY and Rex. Show the name only for cmux pane/tab, and derive text from the parsed effective identity. An old always-new value with a leftover name and a fixed mode with an empty name both show blank. Opening, refreshing or changing arrangements does not commit a name. A deliberate name edit writes both keys at the existing commit boundary. Preserve raw name semantics and existing placement executor. Render three example rows and the matching caption, including existing content in the named cmux case.
4. Slack orders intro, folder, shortcut, optional message, login. Empty folder without shortcut shows a placeholder. Empty folder with a shortcut, or an unusable nonempty folder, retains the existing error. With no shortcut, assign is enabled only for a usable folder and exposes the disabled explanation to accessibility. With a shortcut, offer change and clear independent of folder health. Show message if a folder is present or a stored message exists. Show login if a shortcut exists, login is enabled, approval is pending, or an error exists. Clearing the shortcut leaves login actionable. The preview uses the actual shortcut when present, a folder line when present, and a sample link followed by the stored message. Wrap long unbroken URL/path content and keep the full value available to accessibility.
5. Give each sentence one catalogue key, reuse equivalent existing entries, and remove keys only after checking all callers, including shared guide and Help. Preserve parameter positions across locales. Use localized relative time and shortcut/name substitutions, with no concatenated translated sentence fragments.

| Korean | English | Japanese | Simplified Chinese | Traditional Chinese |
|:--|:--|:--|:--|:--|
| 테스트 탭 열기 | Open test tab | テストタブを開く | 打开测试标签页 | 開啟測試分頁 |
| 테스트 workspace 열기 | Open test workspace | テストワークスペースを開く | 打开测试工作区 | 開啟測試工作區 |
| 버튼을 누른 뒤 | After pressing a button | ボタンを押した後 | 按下按钮后 | 按下按鈕後 |
| 터미널 | Terminal | ターミナル | 终端 | 終端機 |
| 언어 | Language | 言語 | 语言 | 語言 |
| 폴더 선택… | Choose folder… | フォルダを選択… | 选择文件夹… | 選擇資料夾… |
| 작업 폴더 | Work folder | 作業フォルダ | 工作文件夹 | 工作資料夾 |
| 단축키 | Shortcut | ショートカット | 快捷键 | 快速鍵 |
| 로그인할 때 Pull Tab 열기 | Open Pull Tab at login | ログイン時に Pull Tab を開く | 登录时打开 Pull Tab | 登入時開啟 Pull Tab |
| 설치 안내 다시 보기 | Show setup guide again | セットアップ案内を再表示 | 重新显示安装指南 | 重新顯示安裝指南 |
| 도움말 | Help | ヘルプ | 帮助 | 說明 |
| 확장에서 마지막 요청을 받은 시간: %1$@ | Last request from the extension: %1$@ | 拡張機能からの最後のリクエスト: %1$@ | 上次收到扩展请求：%1$@ | 上次收到擴充功能要求：%1$@ |
| 아직 확장에서 받은 요청이 없습니다 | No requests received from the extension yet | 拡張機能からのリクエストはまだありません | 尚未收到扩展的请求 | 尚未收到擴充功能的要求 |
| 버튼을 누르면 | When you press a button | ボタンを押すと | 按下按钮时 | 按下按鈕時 |
| 새 터미널 탭이 열리고 그 탭으로 이동합니다. | A new terminal tab opens and comes to the front. | 新しいターミナルタブが開き、そのタブに切り替わります。 | 打开新的终端标签页并切换到该标签页。 | 開啟新的終端機分頁並切換到該分頁。 |
| 새 터미널 탭이 열리고 지금 화면은 그대로입니다. | A new terminal tab opens while you stay on the current screen. | 現在の画面を保ったまま、新しいターミナルタブが開きます。 | 打开新的终端标签页，当前画面保持不变。 | 開啟新的終端機分頁，目前畫面維持原樣。 |
| 새 workspace가 열리고 그 workspace로 이동합니다. | A new workspace opens and comes to the front. | 新しいワークスペースが開き、そのワークスペースに切り替わります。 | 打开新的工作区并切换过去。 | 開啟新的工作區並切換過去。 |
| 새 workspace가 열리고 지금 화면은 그대로입니다. | A new workspace opens while you stay on the current screen. | 現在の画面を保ったまま、新しいワークスペースが開きます。 | 打开新的工作区，当前画面保持不变。 | 開啟新的工作區，目前畫面維持原樣。 |
| 원래 탭 | Original tab | 元のタブ | 原标签页 | 原分頁 |
| 새 탭 | New tab | 新しいタブ | 新标签页 | 新分頁 |
| GitHub 버튼 편집 | Edit GitHub buttons | GitHub ボタンを編集 | 编辑 GitHub 按钮 | 編輯 GitHub 按鈕 |
| 저장소 폴더 | Repository folder | リポジトリフォルダ | 仓库文件夹 | 儲存庫資料夾 |
| 여기서 저장소를 찾고, 없으면 여기에 clone합니다. | Pull Tab looks for repositories here and clones them here if missing. | ここでリポジトリを探し、なければここに clone します。 | 在此查找仓库，找不到时clone 到此处。 | 在這裡尋找儲存庫，找不到時就 clone 到這裡。 |
| 여러 개를 실행할 때 | When running multiple items | 複数項目を実行するとき | 运行多项时 | 執行多個項目時 |
| 모아 둘 workspace 이름 | Workspace name for the group | まとめ先のワークスペース名 | 用于归组的工作区名称 | 用於集中放置的工作區名稱 |
| 비워 두면 새 workspace를 만듭니다. | Leave blank to create a new workspace. | 空欄にすると新しいワークスペースを作成します。 | 留空时会创建新的工作区。 | 留白時會建立新的工作區。 |
| PR 목록에서 세 개를 골라 실행하면 | When you run three items from a PR list | PR 一覧から 3 件選んで実行すると | 从 PR 列表选中三项并运行时 | 從 PR 清單選取三項並執行時 |
| 하나에 새 탭 하나씩 엽니다. | Each item opens in a new tab. | 項目ごとに新しいタブを開きます。 | 每项各打开一个新标签页。 | 每項各開啟一個新分頁。 |
| 새 탭 하나를 열고 하나에 pane 하나씩 나눕니다. | One new tab opens with a pane for each item. | 新しいタブを 1 つ開き、項目ごとに pane を分けます。 | 打开一个新标签页，每项占一个 pane。 | 開啟一個新分頁，每項各用一個 pane。 |
| 새 workspace를 열고 하나에 pane 하나씩 나눕니다. | One new workspace opens with a pane for each item. | 新しいワークスペースを開き、項目ごとに pane を分けます。 | 打开一个新工作区，每项占一个 pane。 | 開啟一個新工作區，每項各用一個 pane。 |
| 새 workspace를 열고 하나에 탭 하나씩 엽니다. | One new workspace opens with a tab for each item. | 新しいワークスペースを開き、項目ごとにタブを開きます。 | 打开一个新工作区，每项各用一个标签页。 | 開啟一個新工作區，每項各用一個分頁。 |
| %1$@ workspace가 있으면 원래 pane은 두고 하나에 pane 하나씩 더합니다. 없으면 그 이름으로 만듭니다. | If the %1$@ workspace exists, its original pane stays and each item gets a new pane. Otherwise, a workspace with that name is created. | %1$@ワークスペースがあれば、元の pane を残して項目ごとに pane を追加します。なければその名前で作成します。 | 如果 %1$@工作区已存在，则保留原 pane，并为每项添加一个 pane。否则以该名称创建。 | 如果 %1$@工作區已存在，就保留原 pane，並為每項新增一個 pane。否則以該名稱建立。 |
| %1$@ workspace가 있으면 원래 탭은 두고 하나에 탭 하나씩 더합니다. 없으면 그 이름으로 만듭니다. | If the %1$@ workspace exists, its original tab stays and each item gets a new tab. Otherwise, a workspace with that name is created. | %1$@ワークスペースがあれば、元のタブを残して項目ごとにタブを追加します。なければその名前で作成します。 | 如果 %1$@工作区已存在，则保留原标签页，并为每项添加一个标签页。否则以该名称创建。 | 如果 %1$@工作區已存在，就保留原分頁，並為每項新增一個分頁。否則以該名稱建立。 |
| 하나에 새 workspace 하나씩 엽니다. | Each item opens in a new workspace. | 項目ごとに新しいワークスペースを開きます。 | 每项各打开一个新工作区。 | 每項各開啟一個新工作區。 |
| 원래 pane 그대로 둠 | Original pane kept | 元の pane を保持 | 保留原 pane | 保留原 pane |
| Slack에서 메시지 링크를 복사하고 단축키를 누르면, 정한 폴더에서 Claude가 그 링크를 받아 시작합니다. | Copy a message link in Slack and press the shortcut to start Claude in your chosen folder with that link. | Slack でメッセージのリンクをコピーしてショートカットを押すと、指定したフォルダで Claude がそのリンクを受け取って起動します。 | 在 Slack 中复制消息链接并按下快捷键，Claude 就会在指定文件夹中启动并接收该链接。 | 在 Slack 複製訊息連結並按下快速鍵，Claude 就會在指定的資料夾啟動並收到該連結。 |
| 선택하지 않음 | None selected | 未選択 | 未选择 | 未選取 |
| 단축키 지정 | Set shortcut | ショートカットを設定 | 设置快捷键 | 設定快速鍵 |
| 작업 폴더를 고르면 지정할 수 있습니다. | Choose a work folder to set a shortcut. | 作業フォルダを選ぶと設定できます。 | 选择工作文件夹后即可设置快捷键。 | 選擇工作資料夾後即可設定快速鍵。 |
| 바꾸기 | Change | 変更 | 更改 | 變更 |
| 지우기 | Clear | 消去 | 清除 | 清除 |
| 링크와 함께 보낼 말 | Message to send with the link | リンクと一緒に送るメッセージ | 随链接发送的消息 | 隨連結傳送的訊息 |
| 비워 두면 링크만 보냅니다. | Leave blank to send only the link. | 空欄にするとリンクだけ送ります。 | 留空时只发送链接。 | 留白時只傳送連結。 |
| 링크를 복사하고 %1$@ 를 누르면 | When you copy the link and press %1$@ | リンクをコピーして %1$@ を押すと | 复制链接并按下 %1$@ 时 | 複製連結並按下 %1$@ 時 |
| 링크를 복사하고 단축키를 누르면 | When you copy the link and press the shortcut | リンクをコピーしてショートカットを押すと | 复制链接并按下快捷键时 | 複製連結並按下快速鍵時 |
| 폴더 | Folder | フォルダ | 文件夹 | 資料夾 |
| Claude에 보낼 첫 메시지 | First message to Claude | Claude に送る最初のメッセージ | 发送给 Claude 的第一条消息 | 傳送給 Claude 的第一則訊息 |
| Claude가 스레드를 읽으려면 그 폴더의 Claude에 Slack MCP가 연결되어 있어야 합니다. | To read the thread, Claude needs a Slack MCP connection in that folder. | Claude がスレッドを読むには、そのフォルダの Claude に Slack MCP が接続されている必要があります。 | Claude 要读取该讨论串，需要在该文件夹中连接 Slack MCP。 | Claude 要讀取討論串，必須在該資料夾中連接 Slack MCP。 |

## 결정 원장

| # | Type | Claim or risk | Decision | Evidence | Residual uncertainty |
|:--|:--|:--|:--|:--|:--|
| D1 | Driver | Integration baseline | Work on plum-palette and preserve d48342d routing and denial copy on the later driver-directed rebase | d48342d | — |
| D2 | Driver | Problem block geometry | Keep existing copy and behavior. Place one fitting action on the right and other actions below | Assignment reply | — |
| D3 | Driver | Save boundary | Slack writes while typing. GitHub name saves at commit | Assignment reply | — |
| D4 | Driver | Invalid nonempty Slack folder | Show message field and preview folder line and retain the error | Assignment reply | — |
| D5 | Driver | Missing probe | Preserve existing rules | Assignment reply | — |
| D6 | Driver | Localization ownership | Reuse established keys and revise their values in place. Use established vocabulary | Assignment reply | — |
| D7 | Driver | Slack recovery | Offer buttons only for the work folder and message. Terminal problems keep their own actions | User decision | — |

## 전수 소탕 표

| Target | Finding or expected behavior | Evidence |
|:--|:--|:--|
| iTerm2 | Missing application is an error. Granted has no block. Denied is an error. Consent required, target stopped, and unknown code are warnings. Absent probe has a warning in Help only under current guards | `app/Sources/App/SetupWindowPresentation.swift:430` · `app/Sources/App/SetupWindowController.swift:768` |
| WezTerm | Missing application is an error. Installed requires no permission row. A recorded Claude session failure still opens a problem block | `app/Sources/App/SetupWindowPresentation.swift:371` · `app/Sources/App/SetupWindowPresentation.swift:445` |
| Warp | Missing application is an error. With Accessibility granted there is no permission block. Missing Accessibility warns, or is carried by the opening reason without duplication | `app/Sources/App/SetupWindowPresentation.swift:457` |
| cmux stable | Missing installation and denial are errors. Not running and failed probe are warnings. Reachable has no block. Absent probe is currently Help-only | `app/Sources/App/SetupWindowPresentation.swift:465` · `app/Sources/App/SetupWindowController.swift:803` |
| cmux NIGHTLY | Same five outcomes and absent-probe case independently, scoped to NIGHTLY | `app/Sources/App/SetupWindowPresentation.swift:141` · `app/Sources/App/SetupWindowPresentation.swift:465` |
| Rex | Missing installation is an error from the generic installation check. Not running warns. Remote Control off warns in foreground, Help-only in background by design. Reachable has no block. Absent probe falls back to unavailable in Help without a block. Check fixture mismatch where probe says not installed but install flag is true | `app/Sources/App/SetupWindowPresentation.swift:447` · `app/Sources/App/SetupWindowController.swift:790` |
| Repository folder | Normal help takes the notice slot when no existing advisory applies. Preserve validation and actionable copy | `app/Sources/App/SetupWindowGitHubPane.swift:328` |
| Name and arrangement | Parser ignores stale always-new names and treats empty fixed names as always-new. Workspace-per-item ignores identity. Rex uses its separate preset | `app/Sources/Core/CmuxPlacement.swift:49` · `app/Sources/App/SetupWindowPresentation.swift:511` |
| Primary and keyboard | Recompute on shared state or pane change. Clear previous pane action styling. Check all precedence combinations, field Return, hidden segment/name/message/login controls, and accessibility disabled reason | `app/Sources/App/SetupWindowSharedPanel.swift:243` |
| README inventory (EN / KO / JA / zh-Hant) | Intro installer replay 60 / 61 / 61 / 61. Test action 63 / 64 / 64 / 64. GitHub folder and arrangement 65 / 66 / 66 / 66. Slack quick setup 66 / 67 / 67 / 67. Help diagnostics 72 / 73 / 73 / 73. Folder entry 75 / 76 / 76 / 76. Editor and guide 76 / 77 / 77 / 77. Slack procedure 234∼239 / 235∼240 / 235∼240 / 235∼240. Editor route 243 / 244 / 244 / 244. Folder label and table 261∼268 / 262∼269 / 262∼269 / 262∼269. cmux Help and test 374,381 / 375,382 / 375,382 / 375,382. Rex Help 395,402 / 396,403 / 396,403 / 396,403. zoxide troubleshooting 430 / 431 / 431 / 431. Update parallel sections together, preserving behavioral explanations | `README.md` · `README.ko.md` · `README.ja.md` · `README.zh-Hant.md` |
| Terminal checklist | Rename test and Help references, update named placement input steps and Rex placement label. Include failed cmux probe, both channels and terminal-specific visibility | `docs/new-terminal-checklist.md:51` · `docs/new-terminal-checklist.md:66` · `docs/new-terminal-checklist.md:70` · `docs/new-terminal-checklist.md:220` · `docs/new-terminal-checklist.md:226` · `docs/new-terminal-checklist.md:241` · `docs/new-terminal-checklist.md:245` · `docs/new-terminal-checklist.md:253` |
| Context decisions | Replace the folder notice decision while keeping lookup order out of the pane. Update General header icon mention, receipt treatment and action priority. Replace the cmux Connection Details name at lines 13, 69 and 150. Keep runtime placement and Slack handling decisions | `docs/context/setup-window-design.md:19` · `docs/context/setup-window-design.md:43` · `docs/context/setup-window-design.md:67` · `docs/context/setup-window-design.md:79` · `docs/context/cmux-integration.md:13` |

## 라운드 로그

### R0

#### 설계 리뷰 — draft

- Review and driver disposition pending. No promotion, test execution or code changes.

- R16 review of 97c0d8e ended with “이 구현에 합의하는가: no”. Reproductions: switch terminals while a Slack request is running, then receive its failure. Enter a multiline Slack message or an unavailable folder and see it in the preview.

## 열린 질문
