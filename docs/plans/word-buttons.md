# word-buttons

- Procedure: drive-agent-loop plan template.
- Target and working tree: `/Users/choongjaelee/Codes/pull-tab-word-buttons-work` (`word-buttons-work`).
- Starting commit and reference tree: `40a5403167928897134b3f093322f9efa37dc7f9` in the working clone.
- Current: R0 draft · no promotion or review · implementation checks passed for item 1 · driver execution pending.
- Latest verifier verdict: not requested.

## 배경 — 확인한 원천

- [GitHub page reading](../context/github-page-reading.md) and [batch fan-out](../context/batch-fan-out.md) define page recognition, selection and request boundaries.
- [Actionable failures](../context/actionable-failures.md) defines anchored notices, row outcomes and when selection can be repaired.
- [Options design](../context/options-page-design.md), [localization](../context/localization.md) and [testing](../context/testing.md) define preview behavior, catalogue authority and behavioral checks.
- [UI refactor plan, item 3](/Users/choongjaelee/Codes/terminal-checkout-mockups/ui-refactor/plan.md:9) and its [mockup CSS](/Users/choongjaelee/Codes/terminal-checkout-mockups/ui-refactor/src/gh_inpage.js:3). Visual references are new-pr, new-pr-light, new-list, new-note, new-failed and new-partial in `/Users/choongjaelee/Codes/terminal-checkout-mockups/ui-refactor/img/`. Use stable DOM structure in production. The mockup's coordinate-based copy-button search is a staging aid.

## 목표

- First-time users can read the purpose of each default command and find the options entry at the start of all five groups.
- Both list kinds show the current selection before execution. Saved commands and their displayed strings remain literal across devices.
- Text and emoji use the same neutral button, with stable width and accessible names during execution. The options replica shows the same shape and order.

## 완료의 정의

- Reproduce the current PR insertion before GitHub's copy button, clipping of five long faces, unreadable emoji-only defaults, repo face replacement during execution, and the absence of a count before and after partial results. Add focused failing behavior checks before implementation where the harness can observe the change.
- Acceptance oracle: driver runs `node --test`, `node tools/check-locales.js`, the supplied Swift compile check and driver Swift gates. Record exit codes and executed counts where applicable, with environment errors verbatim. Driver compares the six images, checks 1280 and 1012 px plus narrower and zoomed widths, light/dark/forced colors, keyboard and screen reader, signed-in banner and both kinds of list selection. VM tests establish DOM and messaging behavior. Real layout, trusted input and actual speech need driver checks.
- Corpus: five page kinds, modern PR markup in merged/open/fork/draft and legacy copy markup, both GitHub and extension row selection controls, 13 presets across five locales, four README files, saved emoji and text, empty descriptions, five 24-character faces, and partial/unknown outcomes.
- Atomicity: insert and remove the group as one DOM unit. Recheck generation, live anchor and duplicate group after storage awaits. One accepted command press issues one request. Keep pending-run and result identity, note draft and stale `shown` rejection. A failed can click has no command side effect and opens no native settings. Save remains explicit and keeps the stale-storage refusal.

## 상정 행위자 — 누가 이 실패를 일으킬 수 있는가

- A first-time user reading a button instead of trying it, and looking for its editor on the page.
- An existing user with up to five custom emoji or long text faces per kind and devices in different languages.
- Keyboard and screen-reader users, and users of dark, light, forced colors or zoom.
- GitHub replacing headers, breadcrumbs, rows and the body or navigating without a reload.

## 비목표 — 건드리지 않는다

- Scope ends at refactor item 3. Contextual options tabs, toolbar routing, live redraw after save, options layout/panels/tabs, terminal execution, `app/Sources/` and README GIFs are outside the change.

## 불변 원칙

- Keep preset IDs, command and input bytes, execution routing and native protocol. Keep `SETTINGS_VERSION` and migration registry. Resolve translations only for preset-derived defaults and explicit new editor choices. Saved payload fields remain literal through reads and Save. Preserve the existing selection-repair conditions, failure reasons, and result ownership.
- Reuse the same selection reader for display and execution. Preserve the existing invalid-selection title and refusal even beyond the cap. Preserve the `shown` fingerprint check when defaults are resolved independently in page and worker.
- Work in the assigned clone, with any throwaway files under `.git/`. No amend or destructive work-tree restoration. Use the specified patch toggle when proving a regression. Avoid Chrome and chrome-headless-shell in the agent environment and visible windows in tests. Driver owns gate verdicts.

## 배치 점검 (0라운드)

모드: ultrafast

| 점검 | 결과 |
|:--|:--|
| Worktree ignore | Driver |
| Base-ref configuration | Driver |
| Agent first report | `/Users/choongjaelee/Codes/pull-tab-word-buttons-work` · `word-buttons-work` · `40a5403` |
| Parallel implementers | N/A for drafting |
| Repository overlay | Driver |
| cmux panel | Driver if enabled |
| Dependency sync | Driver |
| Local asset paths | All six supplied images and mockup source readable |
| Incremental review duration | Pending |

## 작업 항목

| # | 항목 | 부류 | 확정 결함 | 파일 집합 | 의존 | 상태 | 근거 | 승격 |
|:--|:--|:--|:--|:--|:--|:--|:--|:--|
| 1 | Names, descriptions, defaults, editor choices and README labels | Names | — | `extension/defaults.js` · `extension/options{,-editor,-replica}.js` · `extension/options-{editor,replica}.css` · `extension/_locales/` · `tests/` · `tools/check-locales.js` · `app/Tests/AppTests/CatalogueOwnershipTests.swift` · four README files | Starting HEAD | verified | node --test 487 pass · check-locales 0 · CatalogueOwnershipTests 6 pass (driver) | 13830db993e527e165a50fb22d83f13e43d0db5b |
| 2 | Button shape, mounts, can and replica rendering | Presentation | — | `extension/{content,layout,background,defaults,options-replica}.js` · manifest, page and replica CSS, five catalogues and pins · extension tests · `docs/context/` · `docs/new-terminal-checklist.md` | 1 | verified | node --test 500 pass · check-locales 0 · live GitHub pages at 1012 and 1280 px, short and five long labels, light and dark (driver) | |
| 3 | Selection count, checkbox inset and note styling | List and note | — | `extension/content.js` · `extension/layout.js` · DOM tests | 2 | verified | node --test 501 pass · check-locales 0 · live GitHub lists signed out, 3 rows checked one by one, note box empty and typed (driver) | |
| 4 | Close list notes on completion and keep results above the list | List result presentation | — | `extension/content.js` · `tests/{buttons,failure-notice,i18n}.test.js` · four README files · `docs/context/actionable-failures.md` · `docs/new-terminal-checklist.md` | 3 | claimed | Focused Node red: exit 1, 1 failed. Node suite: exit 0, 521 passed. Locale check: exit 0, 5 catalogues. | |
| 5 | Recover from extension reloads, serialize same-page list runs, and restore missing row controls | Final review fixes | — | `extension/{content,i18n}.js` · `tests/{failure-notice,i18n}.test.js` · four READMEs · `docs/context/actionable-failures.md` · `docs/new-terminal-checklist.md` | 4 | claimed | Focused red: exit 1, 3 failed. Node: exit 0, 524 passed. Locale check: exit 0, 5 catalogues. | |

Implement and commit in order 1, 2, 3, one commit per item.

1. Change the 13 preset definitions to use one lazy name key for both name and face, with the relocated preset description keys as the label source for presets and defaults. Read through accessors while projecting defaults, snapshot when seeding edit state or saving, and keep explicit saved literals independent of locale. Inspect preset replacement and import, reset, Save and migration comparisons for eager spreads or rewritten stored values. Keep untouched buttons clean on language changes. Bound the numbered copy face using the existing 24-unit validation convention without splitting a character, select the smallest unused rendered suffix, leave emoji faces intact, and keep text copy descriptions verbatim. The new blank action uses its own key.
2. Consolidate the page's command faces, including repo, into the same neutral style using the mockup's GitHub variables and light/dark fallbacks. Use about 26 px height, 6 px radius, 600-weight 12 px text and 9 px horizontal padding, a one-pixel shared split divider, min-width zero and single-line ellipsis. Use inset keyboard-only focus and check forced colors. Keep the normal face in layout during pending/success/failure and overlay the hidden-from-AT phase glyph. Retain the full name through truncation and phases. Use face for text and description for emoji, retain title for description or selection refusal, and announce translated phases without replacing the accessible name.
3. For item 2, mount one `role="group"` in each slot. Use the measured branch link and adjacent copy control with `svg.octicon-copy`, skipping hidden tooltip siblings. Retain the legacy `.head-ref`/wrapper with `clipboard-copy`. Allow the group to wrap as a unit after copy, with 8 px before time when adjacent. Keep the GitHub time node in its existing position and wrap buttons within the group if needed. Check both clipping ancestors and constrain the group's intrinsic width. Mount after the issue state and list title, and after the repository name with shrinkable text, a 160 px limit per button, and no line wrap or displacement of GitHub controls. Own and undo any host layout changes on teardown. Test repeated insertion, detached/replaced anchors, cleanup on navigation and a storage reply after a page move.
4. For item 2, draw the 18 px can via `createElementNS` from the structure of `docs/assets/extension-icon.svg`. Compare normalized generated SVG elements and attributes against the asset in a regression test. Reuse the drawing in the static replica. A body-mounted, AT-hidden hover/focus tip uses the same local name as the button and clears on leave, blur, Esc, click, scroll, anchor removal and navigation. Send an options-only action from a trusted click, with the same gesture gate pattern as native settings. Worker opens the registered options page and returns explicit success or failure. Reuse the failure notice positioning and cached invalidated-context copy with a can identity, including rejected responses and synchronous runtime exceptions.
5. For item 3, present a muted count after list buttons using the existing active selection mode and one persistent polite announcement region. Update on delegated change/click, insertion and the existing poll, and after result repair, without repeating unchanged counts or counting another query's rows. Indent only extension-owned checkboxes by 10 px. Keep selection limits and result badges. For the note apply the 520 px/viewport width cap, numbered monospace inputs, translated heading and caret name, neutral disabled send and primary green enabled send. Keep draft/rejection and keyboard behavior.
6. Item 2 draws the replica can and neutral buttons in page order inside the existing layout. Item 1 uses face plus label once in the drawer and add choices. Update editor labels and references in help and validation. Replace affected source-string checks in `tests/claude-note.test.js:525` with action and DOM assertions in the existing `page(sendMessage)` harness. Reuse its list fixture for outcomes and selection changes. Keep one assertion per contract. Pin preset command/input and literal-storage invariants and test language changes in a single loaded context. Update live catalogue pins and the four README lists and button tables together. Record the retired fixed-face/UI-shape decision, why preserving the emoji split was rejected and when to revisit it if translated actions cannot fit the supported mounts.

| Name key suffix and preset IDs | ko | en | ja | zh_CN | zh_TW |
|:--|:--|:--|:--|:--|:--|
| checkout · pr.checkout | 체크아웃 | Checkout | チェックアウト | 检出 | 簽出 |
| checkoutClaude · pr.checkoutClaude, pr-list.checkoutClaude | 체크아웃 + Claude | Checkout + Claude | チェックアウト + Claude | 检出 + Claude | 簽出 + Claude |
| worktree · pr.worktree | 워크트리 | Worktree | ワークツリー | 工作树 | 工作樹 |
| worktreeClaude · pr.worktreeClaude | 워크트리 + Claude | Worktree + Claude | ワークツリー + Claude | 工作树 + Claude | 工作樹 + Claude |
| review · pr.review | Claude로 리뷰 | Review with Claude | Claude でレビュー | 用 Claude 审查 | 用 Claude 審查 |
| openClaude · issue.read, issue-list.triageClaude, repo.openClaude | Claude로 열기 | Open in Claude | Claude で開く | 用 Claude 打开 | 用 Claude 開啟 |
| startWork · issue.startWork | 작업 시작 | Start work | 作業を開始 | 开始处理 | 開始處理 |
| terminal · issue.open, repo.open | 터미널 | Terminal | ターミナル | 终端 | 終端機 |
| updateMain · repo.updateMain | main 갱신 | Update main | main を更新 | 更新 main | 更新 main |

| Description preset | ko | en | ja | zh_CN | zh_TW |
|:--|:--|:--|:--|:--|:--|
| pr.checkout | 저장소 폴더에서 PR 브랜치로 바꿉니다. | Switch to the PR branch in the repository folder. | リポジトリのフォルダーで PR のブランチに切り替えます。 | 在仓库文件夹中切换到 PR 分支。 | 在儲存庫資料夾中切換到 PR 分支。 |
| pr.checkoutClaude | PR 브랜치로 바꾼 뒤 Claude를 시작합니다. | Switch to the PR branch, then start Claude. | PR のブランチに切り替えてから Claude を起動します。 | 切换到 PR 分支后启动 Claude。 | 切換到 PR 分支後啟動 Claude。 |
| pr.worktree | PR 전용 폴더를 만들거나 다시 써서 엽니다. | Open a dedicated folder for the PR, creating it if needed. | PR 専用のフォルダーを開きます。なければ作成します。 | 打开 PR 专用文件夹，没有则新建。 | 開啟 PR 專用資料夾，沒有則新建。 |
| pr.worktreeClaude | PR 전용 폴더에서 Claude를 시작합니다. | Start Claude in a dedicated folder for the PR. | PR 専用のフォルダーで Claude を起動します。 | 在 PR 专用文件夹中启动 Claude。 | 在 PR 專用資料夾中啟動 Claude。 |
| pr.review | Claude를 시작하고 PR 댓글과 diff를 불러옵니다. | Start Claude and load the PR comments and diff. | Claude を起動し、PR のコメントと差分を読み込みます。 | 启动 Claude，并载入 PR 评论和 diff。 | 啟動 Claude，並載入 PR 留言和 diff。 |
| pr-list.checkoutClaude | 선택한 PR마다 전용 폴더에서 Claude를 시작합니다. | Start Claude in a dedicated folder for each selected PR. | 選択した PR ごとに専用のフォルダーで Claude を起動します。 | 为每个选中的 PR 在专用文件夹中启动 Claude。 | 為每個選取的 PR 在專用資料夾中啟動 Claude。 |
| issue.read | 이슈 본문과 댓글을 불러옵니다. | Load the issue body and comments. | Issue の本文とコメントを読み込みます。 | 载入议题正文和评论。 | 載入議題內文和留言。 |
| issue.startWork | 이슈 전용 폴더와 브랜치를 만들고 Claude를 시작합니다. | Create a dedicated folder and branch for the issue, then start Claude. | Issue 専用のフォルダーとブランチを作成して Claude を起動します。 | 为议题创建专用文件夹和分支，然后启动 Claude。 | 為議題建立專用資料夾和分支，然後啟動 Claude。 |
| issue.open, repo.open | 저장소 폴더에서 터미널을 엽니다. | Open a terminal in the repository folder. | リポジトリのフォルダーでターミナルを開きます。 | 在仓库文件夹中打开终端。 | 在儲存庫資料夾中開啟終端機。 |
| issue-list.triageClaude | 선택한 이슈마다 Claude를 시작하고 댓글을 불러옵니다. | Start Claude for each selected issue and load its comments. | 選択した Issue ごとに Claude を起動し、コメントを読み込みます。 | 为每个选中的议题启动 Claude，并载入其评论。 | 為每個選取的議題啟動 Claude，並載入其留言。 |
| repo.openClaude | 저장소 폴더에서 Claude를 시작합니다. | Start Claude in the repository folder. | リポジトリのフォルダーで Claude を起動します。 | 在仓库文件夹中启动 Claude。 | 在儲存庫資料夾中啟動 Claude。 |
| repo.updateMain | main 브랜치로 바꾸고 최신 상태로 맞춥니다. | Switch to the main branch and bring it up to date. | main ブランチに切り替えて最新の状態に更新します。 | 切换到 main 分支并更新到最新状态。 | 切換到 main 分支並更新到最新狀態。 |

| Control | ko | en | ja | zh_CN | zh_TW |
|:--|:--|:--|:--|:--|:--|
| PR can | PR 버튼 편집 | Edit PR buttons | PR ボタンを編集 | 编辑 PR 按钮 | 編輯 PR 按鈕 |
| PR list can | PR 목록 버튼 편집 | Edit PR list buttons | PR 一覧のボタンを編集 | 编辑 PR 列表按钮 | 編輯 PR 清單按鈕 |
| Issue can | 이슈 버튼 편집 | Edit issue buttons | Issue ボタンを編集 | 编辑议题按钮 | 編輯議題按鈕 |
| Issue list can | 이슈 목록 버튼 편집 | Edit issue list buttons | Issue 一覧のボタンを編集 | 编辑议题列表按钮 | 編輯議題清單按鈕 |
| Repo can | 저장소 버튼 편집 | Edit repository buttons | リポジトリのボタンを編集 | 编辑仓库按钮 | 編輯儲存庫按鈕 |
| Selection | {count}개 선택 | {count} selected | {count} 件選択中 | 已选择 {count} 项 | 已選取 {count} 項 |
| Note caret | 메모 추가 | Add a note | メモを追加 | 添加备注 | 新增備註 |
| Note heading | Claude에 먼저 보낼 입력 | Inputs to send to Claude first | Claude に先に送る入力 | 先发送给 Claude 的输入 | 先傳給 Claude 的輸入 |
| Blank face | 새 버튼 | New button | 新しいボタン | 新按钮 | 新按鈕 |
| Face field | 버튼 글자 | Button text | ボタンの文字 | 按钮文字 | 按鈕文字 |
| Label field | 설명 | Description | 説明 | 说明 | 說明 |

Use the current catalogue placeholder convention for the count. Driver reviews translations line by line. Keep the preset Terminal key and the grammatical failure fallback independently, and declare the deliberate exact-value overlaps in Swift. The cross-store test groups exact values per supported locale, checks every app/extension pair and requires allowed pairs to be seen in at least one locale. The within-store test groups every exact duplicate in each filled locale by the full sorted key set, and the containment test checks a separate threshold. Audit all three and remove unused keys as decided in the ledger.

## 결정 원장

| # | 유형 | 주장/위험 | 결정 | 근거 | 잔여 불확실성 |
|:--|:--|:--|:--|:--|:--|

| D1 | 사용자 | Signed-in measurements unavailable | Single-line banner, 160 px maximum per button, shrink only extension controls, retain native checkbox selectors. Verify manually after install. | User assignment | — |
| D2 | 사용자 | Failure screenshots | Preserve triggering controls, existing notice anchor and list summary placement. | User assignment | — |
| D3 | 사용자 | PR time and wrapping | Leave time in GitHub layout. Allow wrapping inside the group and ellipsize oversized buttons. Preserve default counts. | User assignment | — |
| D4 | 사용자 | Stored values | Keep existing serialization trim and input normalization. Introduce no new transformation. | User assignment | — |
| D5 | 사용자 | Emoji with empty description | Use emoji as accessible name. Keep saved description empty and retain Save validation. | User assignment | — |
| D6 | 사용자 | Copy | Number text faces, keeping description. Number emoji descriptions. Use (1) suffix and shorten by whole graphemes within the 24-unit limit. | User assignment | — |
| D7 | 사용자 | Blank | Use ext.button.newButton for both fields. | User assignment | — |
| D8 | 사용자 | Terminal | Keep both keys. English failure fallback requires the article. Declare same-store and cross-store collisions. | User assignment | — |
| D9 | 사용자 | Key retirement | Delete unused keys. See the 2026-08-25 entry in docs/context/localization.md. | User assignment | — |

## 전수 소탕 표

| 대상 | 판정 | 코드로 알 수 없는 이유 또는 `파일:행` |
|:--|:--|:--|
| PR modern and legacy | Modern order gap and clipping risk | `extension/content.js:1395` · `extension/layout.js:21` |
| Issue state | Row-end insertion must become state-relative | `extension/content.js:1445` |
| PR and issue lists | Reuse selection reader and post-result reconciliation | `extension/content.js:258` · `extension/content.js:630` |
| Repository public/private and legacy | Existing mount and phase differ. Signed-in layout pending | `extension/content.js:21` · `extension/content.js:1377` |
| Direct and note sends, stale commands | Preserve established execution contracts | `extension/content.js:1025` · `extension/background.js:334` |
| Failure settings and options opening | Distinct worker actions and shared notice presentation | `extension/background.js:656` · `extension/content.js:1796` |
| Preset, default, saved, blank and copied buttons | Scope includes projection and editor actions | `extension/defaults.js:33` · `extension/defaults.js:199` · `extension/defaults.js:1295` · `extension/defaults.js:1314` |
| Replica face and description | Existing face variant and separate description lookup | `extension/options-replica.js:194` · `extension/options-replica.js:323` |
| Catalogue, pins and README | Verify exact values per locale and retained names | `app/Tests/AppTests/CatalogueOwnershipTests.swift:199` · `tools/check-locales.js:195` · `tests/readme-catalogue-labels.test.js` |

## 라운드 로그

### R0

#### 설계 리뷰 — 미요청

- Challenger findings are pending driver disposition in the open questions. No design review or execution gates have run.

## 열린 질문

- Signed-in banner and native checkbox verification remains a manual install check.
