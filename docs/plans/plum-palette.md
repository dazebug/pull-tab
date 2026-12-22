# plum-palette

- Canonical procedure — drive-agent-loop. Reload its instructions and this file after a context reset.
- Target — Pull Tab app and Chrome options page.
- Starting commit — 5350bfc.
- Baseline and work tree — `/Users/choongjaelee/Codes/pull-tab-plum-palette-work` on `plum-palette-work`, baseline identified by the starting commit.
- Current — all items verified; cold review pending
- Latest verifier verdict — design approved for two strands.

## 배경 — 확인한 원천

- [Agreed redesign, item 2](../../../../terminal-checkout-mockups/ui-refactor/plan.md) and its six supplied mockups establish the palette and glyphs. Layout and GitHub button redesign belong to later changes.
- [Setup window](../context/setup-window-design.md) records problem ordering, the existing dot, the rejected colored edge, and the old prompt-color rationale.
- [Options page](../context/options-page-design.md) records the rendering boundaries, single-save workflow and hidden-content rule.
- [Product name](../context/product-name.md) establishes the can artwork and compatibility identifiers. [Testing](../context/testing.md) establishes the source audit and display-cycle requirements. [Context index](../context/index.md) and [repository instructions](../../CLAUDE.md) identify the relevant decisions.

## 목표

Apply one matching Pull Tab palette to the settings window and options page.
Use orange only for can artwork, the primary action, and the outline of the button being edited.
Pair meaningful success, warning, and error colors with distinct shapes and accessible status wording.
Keep existing geometry, interactions, persisted data and GitHub colors.

## 완료의 정의

- Reproduce missing visual status distinctions in grayscale, duplicate primary colors, suppressed focus indicators, and palette drift. Exercise each with the corresponding regression check before changing production behavior.
- Check name/value equality for all 14 roles by deriving the AppKit values and reading the options token block through the typed Swift source-audit boundary (`app/Sources/TestSupport/SourceAudit.swift`). Reject missing, extra and duplicate roles. Keep one contrast test using sRGB relative luminance and deriving all colors from the tokens, with 4.5 for text/dim/faint/ok/warn/err on bg/panel/chip, 3 for outline on those surfaces, and 4.5 for ink on accent. No per-color expected strings. Change a role on one side to demonstrate parity failure and change a foreground on both to demonstrate contrast failure independently.
- Assert the production SF Symbol mapping and inspect the SVG geometry rendered through the actual options DOM paths. Use one renderer per surface. Use `checkmark.circle.fill`, `exclamationmark.triangle.fill`, `xmark.circle.fill` and corresponding inline SVG paths. Hide decorative images from accessibility and verify existing visible and accessibility wording. Reuse existing localized status words where possible. Keep informational text neutral and omit its glyph.
- Driver runs `node --test`, `node tools/check-locales.js`, and Swift gates. Report exit codes and executed counts. Use the supplied workspace-local Swift build command for sandbox compilation and record environment failures verbatim. Driver compares offscreen app captures across panes and problems, and captures a separate Chrome profile across all five supported locales and page kinds, including editor and confirmations. Inspect grayscale, zoom, increased contrast, focus, keyboard and AX, checking no geometry changes at matched states. Cover disabled, saving, saved, dirty, load failure, stale, migration, editor diagnostics, and drag targets.
- Atomicity and rollback — presentation changes have no new writes or retries. Verify existing save and conflict paths. Use the supplied reversible diff-patch procedure for toggles.

## 상정 행위자 — 누가 이 실패를 일으킬 수 있는가

- Users using keyboard navigation, assistive technology, zoom, increased contrast or grayscale depend on focus, status wording and shape.
- macOS 13 and later and Chrome can vary native rendering and clipping.
- A future maintainer can change one palette independently or add a state without a shape.

## 비목표 — 건드리지 않는다

- Real GitHub buttons, replica GitHub scenery, layout, sizes, copy, artwork, README, actions and persistence.
- Concurrent failure work owns `extension/content.js`, `extension/background.js`, `extension/defaults.js`, `extension/i18n.js`, `extension/_locales/`, `app/Sources/Core/`, `app/Sources/App/HostServer.swift`, `app/Sources/App/AppDelegate.swift`, and `app/Sources/App/Resources/`. Controller edits are limited to slackToolbarImage. Stop and ask if new localized wording is required.

## 불변 원칙

- Palette roles and values — bg #17121C, panel #241B2A, chip #100C14, border #3B2F43, outline #857591, text #F3EEF6, dim #B7ABC0, faint #9688A0, ok #7FC581, warn #F7C243, err #F6558A, accent #FF703C, ink #2E1E33, selected #2E1E33. Define them in `app/Sources/App/Theme.swift` and `extension/options.html`. Selected has 1.184 contrast on bg and 1.067 on panel, so pair it with outline or a checkmark.
- Keep native AppKit focus, popup buttons and checkboxes, browser focus, panel ordering, existing default-key behavior, status line heights, window sizing, `[hidden]` priority and `:lang(ko)` wrapping. Preserve [Save] as the sole options write path.
- Preserve `--gh-*` for scenery and `--gh-tc-*` for simulated live buttons. Owned interaction and state colors use the Pull Tab palette.
- One selector prioritizes the first visible error block’s first button, then the currently actionable install-guide button (existing `isPrimary`), then the first visible warning block’s first button. Both views consume its result. Test all three branches and mutual exclusion. Only the guide button gets Return while it owns orange. Problem buttons gain no Return shortcut.
- Use an `NSButtonCell` subclass with accent in `drawBezel(withFrame:in:)` and ink in `drawTitle(_:withFrame:in:)`. Keep active and inactive windows consistent. Distinguish pressed states and delegate neutral and disabled rendering to super. Compare attached accessibility roles and focus rings against the default button and preserve its 110×24 fitting size.
- Use `border` for `selectedSegmentBezelColor` with a selected-only `checkmark` SF Symbol at 10pt semibold and an empty accessibility description. AppKit provides the name and selected state. Inactive windows retain the checkmark when the tint becomes gray. The measured width grows from 194.5 to 207.5pt. Run the existing five-locale window width test. Verify macOS 13 API availability from the SDK. No macOS 13 device or availability branch.
- Use filled status glyphs. SVG inner marks are cut out to the local background. Guide step markers use filled check for complete, filled cross for error, and numbers only for pending, within 22×22. Reuse `app.setup.severity.*` and `app.setup.toolbar.slack.failure`. Stop and ask if new copy is required.
- Declare `"minimum_chrome_version": "111"` in `extension/manifest.json`. Use token-derived color-mix without fallback declarations. Verify consumers including `tests/i18n.test.js`, `app/Tests/AppTests/ExtensionCopyTests.swift`, `install.sh` and `app/build.sh`.
- Work directly in the dedicated clone. Keep scratch and caches under its `.git/`. No amend, destructive resets, or test window ordering/activation. Use English and logical lines in maintained files. Driver runs the gates and owns promotions.

## 배치 점검 (0라운드)

모드: ultrafast

| Check | Result |
|:--|:--|
| Ignore probe, baseRef, overlay, dependency synchronization, cmux and review timings | Driver pending |
| Agent first report | `/Users/choongjaelee/Codes/pull-tab-plum-palette-work` · `plum-palette-work` · `5350bfc` |
| Parallel implementers | App and sole plan editor — `/Users/choongjaelee/Codes/pull-tab-plum-palette-work`; options — `/Users/choongjaelee/Codes/pull-tab-plum-palette-work2`. Driver relays options progress. |
| External assets | Read-only mockups under `/Users/choongjaelee/Codes/terminal-checkout-mockups/ui-refactor/` |

## 작업 항목

| # | Item | Class | Confirmed defects | File set | Dependency | State | Evidence | Promotion |
|:--|:--|:--|:--|:--|:--|:--|:--|:--|
| 1 | App palette, status renderer, primary problem action, native segments and preview | App appearance | (a) Old palette and guide green (b) status dots and color-only treatments (c) decorative status colors | `app/Sources/App/Theme.swift`, `app/Sources/App/SetupWindow{GeneralPane,GitHubPane,SlackPane,SharedPanel,PreviewView}.swift`, `app/Sources/App/SetupWindowController.swift` (slackToolbarImage only), and `app/Tests/AppTests/SetupWindow{GeneralPane,GitHubPane,SlackPane,SharedPanel,Layout,Redraw}Tests.swift` as applicable, plus `app/Tests/AppTests/SetupWindowPaletteTests.swift` and `docs/context/setup-window-design.md` | None | verified | Workspace-local `swift build --package-path app --build-tests --disable-sandbox` with the prescribed `.git/` caches exited 0 (0 tests executed). `git apply --cached --check .git/red-tests.patch` exited 0. Follow-up offscreen raster probe reproduced identical solid shapes with the old palette and verified distinct marks at 10, 12 and 14pt with the two-layer palette. Red patch applicability checked against 8a5b5cc. Driver re-run: swift test → exit 0, CoreTests 603 (1 skipped), AppTests 271; five fault injections each failed the matching test. | |
| 2 | Options palette, SVG renderer, confirmation styling, strip and focus removal | Options appearance | (a) Old color copies (b) several primary actions (c) focus overrides (d) status communicated by color and side strips | `extension/manifest.json`, `docs/context/options-page-design.md`, `extension/options-{shell,editor,replica}.{js,css}`, `tests/options-{shell,editor,replica,page-source}.test.js` as applicable | None | verified | Driver re-run: node --test → exit 0, 436; captures in five locales, no page errors, no horizontal overflow, one orange action at a time. | |
| 3 | App contrast gate and app design decisions | App contract | Contrast can regress | `app/Tests/AppTests/SetupWindowPaletteTests.swift`, `docs/context/setup-window-design.md` | 1 only, app strand | verified | Covered by SetupWindowPaletteTests.testPaletteContrast; darkening one text color fails it. | |
| 4 | Cross-surface name/value parity | Shared contract | Independent definitions can drift | `app/Tests/AppTests/SetupWindowPaletteTests.swift` | 1–3, app strand, promote last | verified | Driver re-run: swift test → exit 0, CoreTests 603 (1 skipped), AppTests 272; value, missing and extra color in options.html each fail testOptionsPaletteMatchesTheme. | |

The two strands share the palette table. Each owns its surface's tests and context document. The app contrast test can pass independently. The parity test waits until both strands have promoted.

## 결정 원장

| # | Type | Claim or risk | Decision | Evidence | Residual |
|:--|:--|:--|:--|:--|:--|
| R0-1 | Driver | Competing app primary actions | Select error, guide, then warning. Return goes only to the orange guide action. | `app/Sources/App/SetupWindowSharedPanel.swift:807`, active-window measurement | |
| R0-2 | Driver | Native bezel fails contrast or inactive rendering | Custom NSButtonCell draws bezel and title, preserves native fallback, and gets attached AX and focus assertions. | Offscreen AppKit captures, 110×24 preserved | |
| R0-3 | Driver | Selected tint is darker than track and outline contrast is 4.24 | Use border plus 10pt semibold checkmark. | Offscreen measurement, width increases 13pt | Five-locale width gate pending |
| R0-4 | Driver | Outlined glyphs hard to distinguish at small sizes | Use filled glyphs and keep installation markers within 22×22. | 11pt and 13pt comparisons | |
| R0-5 | Driver | Feedback missing from sweep | Trace tone, conditional expressions, switches and returned status colors to render sites. | `app/Sources/App/SetupWindowSharedPanel.swift:691` | |
| R0-6 | Driver | Traffic lights depict native chrome | Use actual macOS colors and neutral prompts. | `app/Sources/App/SetupWindowPreviewView.swift:166` | |
| R0-7 | Driver | Fallbacks duplicate palette declarations | Require Chrome 111 in manifest and check consumers. | `extension/manifest.json` | |
| R0-8 | Driver | Toolbar scope and access to compatible APIs and copy | Limit controller changes to slackToolbarImage. Reuse existing strings, verify API availability, and ask if new wording is needed. | `app/Sources/App/SetupWindowController.swift:555` | No macOS 13 hardware |
| R0-9 | Driver | Independent implementation strands | Separate clones and context documents, app contrast first and parity last. App strand owns plan. | Driver assignment | |
| R1 test review | Driver | Duplicate palette assertions | Remove the Node palette snapshot and contrast test and the Swift declaration count. Swift palette parity and contrast, including selected surfaces and accent outlines, cover the contracts. | Test review decision | |
| R2 status wrapping | Driver | 상태 글의 폭이 기호만큼 줄어 줄 수 제한에 걸리던 실패 안내는 제한을 없앤다. 최종 검토에서 한국어 cmux 거부 안내로 확인됨. | | | |

## 전수 소탕 표

| Site | Proposed treatment | Reason or reference |
|:--|:--|:--|
| CSS accent definition | Replace palette value | `extension/options.html:19` |
| Input/select/textarea focus accent | Remove override and restore native outline | `extension/options.html:45` and `:47` |
| Saving state | dim, informational | `extension/options-shell.css:74` |
| Migration checkbox accent | Browser default | `extension/options-shell.css:130` |
| Shell default/info status | dim, no glyph | `extension/options-shell.css:183` and `:186` |
| Editor close | Neutral hover and native focus | `extension/options-editor.css:104` |
| Variable help and command/example token text | text/dim | `extension/options-editor.css:146` and `:180` |
| Variable and emoji controls | Neutral outline, native focus | `extension/options-editor.css:191` |
| Preset choice | Neutral outline and selected fill where selected, native focus | `extension/options-editor.css:321` |
| Input drop-before border and inset | outline | `extension/options-editor.css:472` and `:473` |
| Input drop-after border and inset | outline | `extension/options-editor.css:477` and `:478` |
| Example token and input type accents | text/dim | `extension/options-editor.css:491` and `:621` |
| Editor input focus | Remove custom focus border and outline suppression | `extension/options-editor.css:508` and `:510` |
| Input drag/move/remove controls | Neutral hover and native focus | `extension/options-editor.css:577` |
| Installation feedback text | dim, informational | `app/Sources/App/SetupWindowSharedPanel.swift:919` |
| Can and active edit target | Keep artwork. Add accent border only to the actual button bound to the open editor, using the current edit identity. Retain a separate native focus indicator. | `extension/options-replica.js` and `extension/options-replica.css:630` |
| Example banner, hidden label, slot markers and plus hover | Neutral panel/chip and text/dim/outline | `extension/options-replica.css:23`–`:26`, `:69`, `:632`, `:656`, `:680` |
| Current page and preset preview | selected plus outline | `extension/options-replica.css:706` and `:737` |
| Replica drop/preset destinations | Neutral outline and neutral wash if needed | `extension/options-replica.css:639` and `:754`–`:756` |
| Save alongside editor preset confirmation or migration Apply | Save alone uses accent/ink when enabled. Other confirmations stay neutral and edits continue to stage. Disabled Save is neutral. | `extension/options.html:64`, `extension/options-shell.js:94` and `:344`, `extension/options-editor.js:834` |
| Shell alertdialog while Save is visible and inert | Keep both modal actions neutral and remove background Save's accent while inert. Preserve focus trap and return. | `extension/options-shell.js:97`–`:109` and `:217`–`:222` |
| App problem actions | One winner in order of first visible error, current guide action, first visible warning. Only the guide winner gets Return. Draw enabled winner with the custom cell. | `app/Sources/App/SetupWindowSharedPanel.swift:590`–`:608`, `:807`–`:809`, `:1041` |
| Repository face preview | Preserve simulated GitHub button green under GitHub scenery token, remove shared action token | `extension/options-editor.css:236` and `extension/options-replica.css:13` |
| App problem severity dot | Warning or error glyph within existing footprint. Audit existing grouped AX title and severity wording. | `app/Sources/App/SetupWindowSharedPanel.swift:575`, `:665`, `:1071` |
| General request, popover request, terminal and detail dots | Shared renderer for request and terminal states and native-host/socket/terminal/tool detail rows. Verify popover header can be understood with its accompanying status text. | `app/Sources/App/SetupWindowGeneralPane.swift:136`–`:138`, `:476`, `:642`, `:706`–`:757` |
| Feedback tones | Add the shared status glyph for success/warning/error, and use neutral text for information. Trace the feedback switch through both call sites. | `app/Sources/App/SetupWindowSharedPanel.swift:20`, `:690`–`:695`, `app/Sources/App/SetupWindowGeneralPane.swift:43`, `:619` |
| Manifest, socket, terminal, tool and request tones | Follow each producer through the common status renderer; render semantic glyphs and leave neutral/unknown information unmarked. | `app/Sources/App/SetupWindowController.swift:728`–`:815`, `app/Sources/App/SetupWindowGeneralPane.swift:545`–`:573`, `:628`–`:642`, `:724`, `:757` |
| Preview selection surfaces | Use selected fill plus outline for terminal workspace and tab selection. This is selection, separate from semantic status. | `app/Sources/App/SetupWindowPreviewView.swift` (workspace sidebar, workspace row and GitHub tabs) |
| Slack status rows and field validation | Attach glyphs to hotkey, login-item, folder and instruction labels. Preserve existing text and hide inactive labels. | `app/Sources/App/SetupWindowSlackPane.swift` (status branches and field validation) |
| General terminal test result | Success or error glyph alongside existing result text | `app/Sources/App/SetupWindowGeneralPane.swift:668`–`:672` |
| GitHub base-folder notice | Warning/error glyph with the current notice | `app/Sources/App/SetupWindowGitHubPane.swift:370`–`:373` and `:440` |
| Slack validation, hotkey, login item and toolbar badge | Map warning/error labels to glyphs, leave idle explanatory labels neutral. Replace the toolbar dot with the filled cross only in slackToolbarImage, retaining localized failure wording through AX. | `app/Sources/App/SetupWindowSlackPane.swift:188`–`:271`, `app/Sources/App/SetupWindowController.swift:555`–`:576` |
| Installation step markers and status | Filled check for completion, filled cross for error, number only while pending. Keep the existing 22×22 slot. | `app/Sources/App/SetupWindowSharedPanel.swift:731`, `:752`, `:801`–`:803` |
| Decorative window lights and terminal prompts | Neutral preview prompts and file-local #FF5F57, #FEBC2E and #28C840 for lights depicting macOS window chrome | `app/Sources/App/SetupWindowPreviewView.swift:166`–`:172`, `:224`, `:336`, `:616` |
| Options Save feedback, stale, migration and load errors | Warning for dirty/migration, success for saved, error for stale/load/override/save failures. Before/after migration colors become neutral with existing structural descriptions. Derive transparent state decoration from tokens. | `extension/options-shell.css:29`, `:73`–`:75`, `:110`–`:125`, `:151`–`:186` |
| Diagnostics, status and confirm-copy strips | Remove left strip, preserve insets/width, use neutral surface with severity glyph for meaningful warnings/errors and neutral text for information | `extension/options-editor.css:247`–`:258` |
| Other editor notices and state-colored text | Inspect validity, input warnings/limits, sample warnings, variable markers and field errors. Use warning/error glyphs for semantic status and neutral text for command/variable syntax. | `extension/options-editor.css:214`–`:227`, `:287`–`:292`, `:326`, `:436`–`:444`, `:568`, `:627` |
| Claude hint and example warning left strips | Remove neutral and warning strips. Keep neutral chip for both, glyph only for warning. Search found no other 2px left strips in extension CSS. The caret dividers are structural. | `extension/options-editor.css:436`, `:627`, `extension/options-replica.css:619`–`:624` |
| Replica owned preset-limit warning and preset usage | Warning glyph for limit; neutral usage copy. Preserve scenery's green Open dots and status pill. | `extension/options-replica.css:546`, `:747`, `:752` |
| Focus overrides and potential clipping | Remove explicit replica focus rings and focus-only editor border changes. Verify rings inside editor overflow containers, replica frame/header/canvas and responsive filmstrip scroller near edges. Drawer and editor close buttons, command textarea and inline controls are priority tab stops. Confirm clipping visually before changing a clip rule. | `extension/options-editor.css:62`, `:157`, `:319`, `extension/options-replica.css:86`, `:123`, `:207`, `:228`, `:633`–`:637`, `:739`, `:760` |
| Owned palette fallbacks and old copied RGB values | Remove the text/dim/faint/panel/border hex fallbacks and owned `--gh-edit-*` and `--gh-slot-wash` aliases. Retain genuine GitHub tokens. Derive shell warning/error washes from token. | `extension/options-replica.css:23`–`:26`, `:60`–`:197`, `:697`–`:749`, `extension/options-shell.css:110`–`:177` |

## 라운드 로그

### R0

- Driver design review: 9 objections, all incorporated. Implementation may start on two strands (app, options page).

### R1

- App — corrected the inner status marks, wrapped-line alignment, preview tab selection and title bar. Driver checked 12 captures and ran swift test → exit 0, CoreTests 603 (1 skipped), AppTests 271. Five fault injections each failed the matching test.
- Options page — corrected glyphs overlapping the start of text. Driver ran node --test → exit 0, 436. Captures in five locales showed no page errors, no horizontal overflow and one orange action at a time.

### R2

- Cold review of bf2a377 by a new reader: not agreed. Assigned: Save stays orange while a newer stored state refuses it; the install guide's orange action is fixed to the second step. Recorded without a change: the preset question inside the editor is not modal and Save writes the commands as they stand; Chrome 111 is the declared minimum because color-mix() needs it; the check mark widens a segmented control by 13 pt; a status line that no longer fits wraps.

## 열린 질문

- None from design review. Stop and ask if a status requires new localized wording.
