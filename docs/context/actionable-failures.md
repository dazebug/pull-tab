# Actionable failures

## The app identifies the cause and the page chooses the words

**Type:** decision
**Status:** active
**Evidence:** confirmed by the shared failure contract and the app and extension tests.
**Source:** [failure contract](../../tests/fixtures/failure-contract.json), [localization](localization.md), and `tests/worker-note.test.js`.
**Revisit when:** the page and app share a locale or the response contract changes.

Chrome and the app choose their languages independently. App and macOS diagnostics can also be translated, so matching their prose on the page can silently misidentify the cause. The shared fixture pins the codes on both sides, and the page uses its own catalogue. The original `error` stays intact for diagnostics and older extensions. The only change to that text is for non-English cmux control denials. Previously, `error` included the raw RPC diagnostic. It now carries the same message as an English denial, “cmux socket access denied.” The fields are additive and optional for readers, so a newer extension can display an older app's failure as an unknown outcome.

**Rejected alternatives:** send localized page copy from the app, or classify an app error by matching its text.

## A non-send claim needs evidence at the submission boundary

**Type:** decision
**Status:** active
**Evidence:** confirmed by terminal and Chrome measurements and by fault injection around the submission boundary.
**Source:** [cmux integration](cmux-integration.md), `app/Tests/CoreTests/FailureContractTests.swift`, and `tests/worker-note.test.js`.
**Revisit when:** a terminal changes what its reply proves about submission.

`command_not_sent: true` requires evidence that the submitting bytes never crossed the boundary or that the terminal rejected the request before doing anything. Without it, the outcome is unknown. The page asks the user to check the terminal first and offers neither a retry instruction nor a settings action. A command can already be running when its acknowledgement is lost, and repeating the press could run it twice.

Measured: iTerm2 control denial ends in an `execution error` with `(-1743)` and creates no tab. The script's first authorization check counts iTerm2 windows before writing text. Chromium emits fixed diagnostics for an unregistered host and a forbidden extension ID before starting the host. Other native-host errors can occur after the app received the request.

**Rejected alternatives:** infer submission from exit status or elapsed time, and automatically resend after failure.

## A failure notice stays at the pressed control until dismissed

**Type:** decision
**Status:** active
**Evidence:** confirmed by the approved interaction and extension tests.
**Source:** `extension/content.js`, `extension/defaults.js`, and `tests/failure-notice.test.js`.
**Revisit when:** the failure surface or dismissal rules change.

The earlier button showed a brief ❌ and left the reason in the console. Keeping the notice beneath the pressed button, or inside the note popover that sent the request, lets the user read the reason where the action happened after the phase marker clears. Raw diagnostics help when the outcome or cause is unknown, or when a generic terminal or invalid-command diagnosis needs detail. Other causes have specific copy. A deferred failure notice can appear after a note is sent from another button so the original failure is still seen beneath the button that failed. An unknown outcome counts as seen once its notice has stayed in the window of a visible tab for one second, or has been closed. Escape leaves an unseen one alone while less than half of it is in the window. Until then it survives a move to another page or list search, and pressing a button of the same group that runs the same command with the same inputs, or its ▾, shows the notice and does nothing else, because the command may already be running. Being on screen for one frame is not enough: when the extension reloads during a run, the copy about to be replaced shows the outcome for less than a tenth of a second (measured), and a notice can cross the window while GitHub replaces the page. A repository button is one button on every page of its repository. A notice goes on the side of its button that shows more of it, and pressing the button again moves it to the other side only when less than half of it is in the window. Notices that wait are shown one at a time: first the one for the button just pressed, then the oldest. A failure that was certainly not sent goes away when the page changes, when its button runs again, or when GitHub removes the button and the next insertion pass finds no replacement.

**Rejected alternatives:** a corner toast disappears away from the pressed control, a page-wide banner displaces GitHub content for a single failure, and automatically opening settings takes focus.

## The page can ask the app to open settings

**Type:** decision
**Status:** active
**Evidence:** confirmed by request tests, including a blocked command queue and a blocked main thread. Foreground activation on a real desktop has yet to be measured.
**Source:** [failure contract](../../tests/fixtures/failure-contract.json), `app/Tests/AppTests/SettingsRequestTests.swift`, and the [hands-on checklist](../new-terminal-checklist.md).
**Revisit when:** LaunchServices foreground behavior is measured or the app can resolve a different set of causes.

Only an actual user press sends the cause, and only the six causes with a useful place in settings are accepted. The app still opens Warp guidance automatically for both older and current extensions. Current extensions also show the page notice and its settings action.

Acknowledgement means the request was handed over for presentation, so it precedes drawing and does not wait behind commands or modal UI. macOS may deny a background app's activation request. Opening the running bundle by path asks LaunchServices to bring that copy forward and avoids selecting another installed copy by bundle ID. Automatic Warp guidance remains because older extensions cannot explain these rejections and the app does not detect the extension generation.

**Rejected alternatives:** queue settings behind terminal work, wait synchronously for the main thread, or depend on background activation alone.

## Selection changes require a complete known list result

**Type:** decision
**Status:** active
**Evidence:** confirmed by the list implementation, tests with hand-built DOM stand-ins in `tests/failure-notice.test.js`, and a browser check on 2026-12-23 of real GitHub issue and PR lists while signed out. With Pull Tab’s checkboxes, row results, the summary, and remaining selection were checked in five languages, in both themes, at viewport widths of 768∼1280px. Signed-in GitHub’s native checkboxes have yet to be checked in the browser.
**Source:** `finishListRun` and `paintListResults` in `extension/content.js`; `listSelectionRepair` in `extension/defaults.js`; `tests/list-pages.test.js`.
**Revisit when:** the native-checkbox behavior has been measured or GitHub changes how it replaces lists.

Each repository and list kind runs one batch at a time because there is one summary and a second press must not erase an unconfirmed result before the user sees it. The lock survives search changes because two searches can contain the same rows and the note draft belongs to the button. A redraw of the sending search reattaches the results without repeating the announcement. Leaving a search discards a result already shown there unless it contains an unknown outcome nobody has seen. Pending results stay available. When a reply arrives elsewhere, selection stays untouched and the sending search shows and announces the result on return. Each search owns its run record. A new batch replaces only the record for its sending search, so batches started elsewhere preserve results the user has yet to see. A press in the sending search shows a completed result that has yet to appear before allowing another run. An unknown result nobody has seen is shown by the next press on that list, whichever search is on screen. A whole-request rejection or lost reply has only a summary because every row has the same result. When all rows open and every one of them is on the page as the result is first drawn, only the rows show it. If a row is missing at that moment, the summary gives the count as well and stays until it is closed. The selection remains available for another button either way. When failed rows have different causes, a missing row’s cause is unavailable until that row is on the page. A list note closes when its run settles so it cannot cover the summary. Failure or uncertainty preserves the draft for reopening. The summary owns the result and guidance about rows. When that result belongs to another search, the press shows an ordinary notice beneath the pressed button. The result on screen stays as it is, and the other search still shows its own on return. On detail and repository pages a stale-button refusal closes the note and preserves the draft while the buttons redraw. Other note failures appear inside the open note. If the user clicks a native GitHub checkbox just after it reappears and before the extension’s next check, the selection transfer restores the value held by the extension’s checkbox.

The selection can become a safe subset for a deliberate repeat only if every result is known and the current selection still equals the submitted selection. Then the opened rows can be unchecked, leaving only confirmed unsent rows. If the selection changed while the run was pending and the previous selection cannot be narrowed, the summary asks the user to select only failed rows before following the remedy. When Pull Tab narrows the selection, the summary reports the change it made. For a shared cause, the selection instruction comes before the remedy, and a settings button supplies the remedy instead of a second sentence when the summary includes selection guidance. With any unknown row, the selection remains intact and the summary directs the user to the terminal. A list with different failure causes puts those causes on their rows and offers no settings button in the summary.

**Rejected alternatives:** keep separate, competing row results for each button, clear checks when a result might already have run, or write directly to GitHub's checkbox state without confirming that its own selection changed.
