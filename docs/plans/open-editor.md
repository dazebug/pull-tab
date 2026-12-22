# open-editor

- Canonical procedure is the drive-agent-loop skill. Reload the skill and reread this plan after compaction or session replacement.
- Target and working tree are `/Users/choongjaelee/Codes/pull-tab-open-editor-work` on `open-editor-work`.
- Baseline is the same checkout at `fc19a72acf7c4139aa1601f6eb8722d68acf91c2`. No separate baseline checkout was supplied.
- Current state is R0 draft. Promotion, review, and gate results are pending.
- Latest verifier verdict is unrequested. There is no transcript.

## 배경 — 확인한 원천

- [UI refactor plan](../../../terminal-checkout-mockups/ui-refactor/plan.md) scopes this work to item 4.
- [Repository rules](../../CLAUDE.md) and the [context index](../context/index.md) identify the execution and storage boundaries.
- [Page buttons](../context/page-buttons.md), [GitHub page reading](../context/github-page-reading.md), and [options design](../context/options-page-design.md) explain the anchors, navigation fence, and Save boundary.
- [Actionable failures](../context/actionable-failures.md), [Claude input delivery](../context/claude-input-delivery.md), and [batch fan-out](../context/batch-fan-out.md) define notice ownership, note and run lifetime, and whole-batch refusals.
- [Localization](../context/localization.md) and [testing](../context/testing.md) establish catalogue and verification conventions.
- User-supplied Chrome 159 measurements on 2026-12-23 show options-tab reuse with its state intact, including a fragment URL, session events in the live options page, and a single sync event per set containing all changed keys, delivered within 2 ms in the measured hidden tab. Treat that timing as an observation.

## 목표

A GitHub can opens its own editing location, and the toolbar always opens editing, with a location when the current repository page can be identified.
Save and remote sync update only affected groups on existing GitHub pages.
Selections, drafts, run feedback, existing failure notices, and keyboard focus survive the update according to their existing page ownership.

## 완료의 정의

- Reproduce a held old read followed by a sync change, then release reads out of order. Only the current read can commit. Repeat with GitHub navigation and a detached header. Exercise both groups on one page and unrelated-key events, including a multi-key Save, remote sync, storage rejection followed by recovery, and a same-index stale worker refusal. Keep the old visible group on read rejection.
- In the worker harness cover all five can and toolbar destinations, unsupported and inherited kind names, non-GitHub and repository lookalike URLs, script injection failure, and zero native messages from toolbar clicks. Cover cold and warm options receivers, repeated same-kind requests, reverse read/event ordering, failed opens, and confirmation gating. Compare the editor state and dirty, migration, and conflict indicators before and after navigation.
- In DOM tests hold a run during redraw, with a matching, reordered, changed, and deleted button. Include duplicate fingerprints and assert one native dispatch per accepted click. Verify active and pending failure anchoring, native and owned checkbox identity and count, list summaries and ordinary batch repair, role and focus restoration, open-note closure on detail and list, draft reattachment, collision and no-destination retention, and completion of a run whose draft moved. Add a red test first where the harness can express the behavior.
- Acceptance is the exit status and test count from `node --test`, plus the exit status of `node tools/check-locales.js` and four README label checks. Report exact environment errors separately. No tests have been run for this draft. Fixtures are the five button kinds, both list checkbox modes, existing saved-list and failure fixtures in `tests/fixtures/`, and the browser matrix below.
- A group update commits one complete drawing from a validated read. A failed or superseded read leaves the last drawing in place. A redraw, refusal, or read retry sends no command. Keep the worker's index and fingerprint check and final page gate. Preserve list repair and the existing evidence for safe retry.

## 상정 행위자 — 누가 이 실패를 일으킬 수 있는가

- A person editing commands across tabs or windows can save repeatedly while a note, selection, or execution is live.
- A person accustomed to the toolbar shortcut now reaches the editor. Keyboard and screen-reader users depend on predictable focus and announcements.
- Another device on the same account can sync changes. GitHub can replace anchors or rows and navigate without reloading.

## 비목표 — 건드리지 않는다

- The new options layout, extension-reload reinjection, app implementation, command and input execution behavior, and undo are outside this change.

## 불변 원칙

- Save remains the only settings writer. Session navigation data has no settings meaning. Keep Chrome 111 and the current permissions.
- Keep trusted clicks, per-click dispatch, the native submission gate, fingerprint and target validation, and navigation cleanup. Keep list and repository placements distinct even on the same page.
- Use the same replica selection action for external and manual navigation. Preserve the options engine state. Keep the implementation in this clone, use its `.git/` for scratch files, leave the gate to the driver, and skip browser and GUI launches in the sandbox.

## 배치 점검 (0라운드)

Mode requested by the assignment.

모드: ultrafast

| Check | Result |
|:--|:--|
| Worktree ignore probe and `worktree.baseRef` | Driver pending |
| Agent first report | `/Users/choongjaelee/Codes/pull-tab-open-editor-work`, `open-editor-work`, `fc19a72 feat(extension): a list run reports above the list only, and the note box makes way for it`, followed by `41a87a3 feat(extension): a list says how many rows are selected, and the note box has room for what it shows` |
| Parallel implementers | N/A. Assignment calls for direct work. |
| Overlay, cmux pane, dependencies, external assets, review duration | Driver pending |

## 작업 항목

| # | Item | Class | Confirmed defects | Files | Dependency | Status | Evidence | Promotion |
|:--|:--|:--|:--|:--|:--|:--|:--|:--|
| 1 | Open the matching editor from the can and toolbar | Editor navigation | Default view and toolbar execution | `extension/` worker, options, content, replica, manifest, catalogues, related tests, locale checker and documentation | None | verified | node --test 525 passed, check-locales passed, driver diff review 2026-12-23 | |
| 2 | Redraw saved buttons on open pages | Live settings | Stale drawings after save | `extension/content.js`, `extension/defaults.js`, catalogues, related tests and documentation | Commit 1 | claimed | node --test 536 passed, check-locales passed, 9 red tests before the implementation | |

- Add editor navigation and remove toolbar execution.
- Add live redraw and preserve selection, drafts, runs, focus, and notices.

## 결정 원장

| # | Type | Claim or risk | Decision | Evidence | Residual |
|:--|:--|:--|:--|:--|:--|
| D1 | 드라이버 | Session delivery | Write one kind before opening. Subscribe before reading. Events supersede the startup read. Receiver removes the key. Leave failed opens alone. | `extension/background.js:656` | |
| D2 | 드라이버 | Application gate | Keep the latest kind while #app is inert during initial load or full-screen confirmation. Inline preset confirmation follows manual card behavior. | `extension/options.js:267` | |
| D3 | 드라이버 | Card selection | Use the manual render and focus path for all five kinds, including repo. | `extension/options-replica.js:592` | |
| D4 | 드라이버 | Toolbar | Use URL classification alone. Remove toolbar execution and the absent-fingerprint bypass. | `extension/background.js:615` | |
| D5 | 드라이버 | Read ordering | Use one revision per kind and retry through the existing pass. Keep old drawing on read failure. | `extension/content.js:1340` | |
| D6 | 드라이버 | DOM update | Replace only command controls. Keep the can, count, selection, and layout. Restore focus by index and role. | `extension/content.js:733` | |
| D7 | 드라이버 | Identity | Use page, kind and fingerprint for run and draft slots. Focus and notices also compare the face and label. Keep the wire index. | `extension/defaults.js:1130` | |
| D8 | 드라이버 | Draft fallback | Leave drafts in a page-and-kind list. Fill only the newest matching draft. Show an unmatched draft in full below an empty input and keep that choice until Insert claims it or the box closes. An unchanged resend keeps its position. | `extension/content.js:1191` | |
| D9 | 드라이버 | Failure anchors | Prefer the pressed node, then match fingerprint, face and label, preferring the same index. Fall back to the can. | `extension/content.js:1513` | |
| D10 | 드라이버 | Stale refusal | Close the note, keep its draft, redraw, and show the confirmed redraw action in the notice or list summary. | `extension/content.js:949` | |
| D11 | 드라이버 | Other guidance | Keep branch_missing, variable_missing, extension_reloaded, and options_unavailable wording. | `extension/defaults.js:1453` | |

## 전수 소탕 표

| Target | Disposition | Reason or source |
|:--|:--|:--|
| Shared failure actions | Give button_changed its own action. Preserve existing page and extension recovery guidance. | `extension/defaults.js:1453` |
| Toolbar copy, replica, and documentation | Remove execution claims and update manifest title, replica tests and locale key authority, catalogue hashes and the four README label checks together. Audit overview, lists, notes, options order, and troubleshooting, plus checklist and context history. | `extension/options-replica.js:284`, `tests/i18n.test.js:125`, `README.md:105`, `docs/new-terminal-checklist.md:85` |
| Driver browser check: cold and warm options | Try all can locations and toolbar fallback. Verify existing tab is raised without reload, including fragment URL, unsaved edits and confirmation, repeat opens, and direct management-page open after consumption. | Requires real Chrome tab and window activation. |
| Driver browser check: hidden tab and two windows side by side | Save repeatedly from the options window, including with two groups on a single GitHub page. Observe foreground and hidden tabs without reload. Confirm current count, native and owned selection, draft reuse, retained active run and notice, and unrelated groups unchanged. Repeat with remote sync where available. | Requires browser delivery and real GitHub anchors. Record visibility, final drawing, and request counts. |
| Driver browser check: keyboard and screen reader | Exercise focus restoration and failure anchoring on reordered and removed buttons, draft preservation on refusal, and toolbar title in five languages. | Requires actual focus, accessibility and catalogue behavior. |

| Locale | Toolbar title | Confirmed redraw action |
|:--|:--|:--|
| en | Edit Pull Tab buttons | The buttons have been redrawn. Check them, then click again. |
| ko | Pull Tab 버튼 편집 | 버튼을 다시 그렸습니다. 내용을 확인하고 다시 누르세요. |
| ja | Pull Tab のボタンを編集 | ボタンを再表示しました。内容を確認してから、もう一度押してください。 |
| zh-CN | 编辑 Pull Tab 按钮 | 按钮已重新显示。请确认内容后再次点击。 |
| zh-TW | 編輯 Pull Tab 按鈕 | 按鈕已重新顯示。請確認內容後再按一次。 |

## 라운드 로그

### R0

#### 설계 리뷰

- Review, gate, and promotion pending.

## 열린 질문

- Driver verification of real tab activation, hidden-tab delivery, and two-window behavior is pending.


- A rejection can arrive a few milliseconds before the storage event, and a new box can open in that interval.
- Two options tabs can receive a location at startup.
- A rejected `tabs.getCurrent()` is cached.
- The selected options tab can close immediately before activation.
- Chrome 111∼120 does not provide `lastAccessed`.
