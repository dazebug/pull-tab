# Updates

## An update waits for the work the app has accepted

**Type:** decision
**Status:** active
**Evidence:** confirmed by the app, installer and end-to-end tests. Replacing a running installed app through LaunchServices has yet to be measured.
**Source:** `app/Sources/App/WorkDrain.swift`, `tools/install-app.sh`, `tests/install-swap.test.js`, and the `SIGTERM` cases in `app/e2e.sh`.
**Revisit when:** the app gains an updater of its own, or deliveries regularly take longer than the wait.

Replacing the app used to end it at once, in the middle of a list run, a reply, or input still being typed into claude. The page then reported an unknown outcome for commands that would have finished. On `SIGTERM` the app now refuses new work as proven unsent and leaves after its last reply and delivery. The installer stages the new bundle, waits, and swaps with two renames, so the install path is empty only between them. A second wait follows the swap because a button pressed in between can make Chrome's relay start the app again. Only one installation runs at a time, because two would share the staged and the previous bundle.

The wait ends after five minutes. Without a limit a stuck app could never be replaced, and reinstalling is the usual way out of a stuck app. When the first wait expires, the installed app has not been replaced. When the second one expires, the new app is in place but has not been opened.

An app from before this change has no such handling, so the update away from it still ends running work at once. `uninstall.sh` sends `KILL` because removal must not wait.

**Rejected alternatives:** a quit request over the socket, because older apps record any request as the extension's first contact and would hide the install guide; the quit Apple event, because it could hold up a logout and whether it raises an Automation prompt was not measured; and a lock shared with the relay, which has to stay a forwarder.

**Cost, accepted:** a Slack run that fails as the app's last piece of work is only recorded in the log, because the window that would explain it closes with the app.

## The app compares the extension Chrome runs with the one it ships

**Type:** decision
**Status:** active
**Evidence:** confirmed by the app and worker tests and by reloads in Chrome 159 on 2026-12-23.
**Source:** `app/extension-version.sh`, `app/Sources/App/ExtensionVersionEvidence.swift`, and `extension/background.js`.
**Revisit when:** the extension ships through the Chrome Web Store, or Chrome offers another way to read the version of a loaded unpacked extension.

Installing the app replaces the extension's files, but Chrome keeps running the copy it loaded until someone clicks ↻. `version` stays the same across builds, so the build adds a `version_name` that contains a hash of the extension's files. The worker sends it with every run, and in a `hello` when Chrome installs or updates it. The settings window warns when the last version it saw differs from the one it ships. The setup guide leaves that warning out while it shows. A copy loaded from the repository has no `version_name` and reports `unknown`, which never warns, because its files change without a build.

`hello` is contact, not a request. It ends the Chrome step of the setup guide. The GitHub step still waits for a command that opened in the terminal, because a loaded extension proves less than that. The app records `hello` even while it is finishing its work, so a ↻ clicked then counts. An app from before this change still takes `hello` for the first request.

**Cost, accepted:** after a restart Chrome runs the new files without an install or update event, so the warning can stay until the next button press. Clicking ↻ then changes nothing in the extension, but Chrome drops the pages it keeps for the Back button, as at every reload.

**Rejected — let the extension reload itself after an update.** The worker could compare the `version_name` on disk with its own and call `chrome.runtime.reload()` once a command has opened in the terminal and Chrome is behind it. But when an extension reloads, Chrome drops every page it keeps for the Back button, in all tabs. In Chrome 159 the text typed into another site's editor, a note begun on a pull request and the rows ticked in a list were gone after going back; without a reload all three were kept. The extension cannot see such pages. Clicking ↻ does the same, but at a moment the person chose.

## Open GitHub tabs change over in place

**Type:** decision
**Status:** active
**Evidence:** measured in Chrome 159 on 2026-12-23 with signed-out GitHub. This version was reloaded twice in a row under PR and issue-list tabs, which then followed a soft navigation. It was installed under PR, issue and issue-list tabs that were already open. It was reloaded under 30 tabs, one of them frozen and two discarded. Every tab it drew had one set of buttons, and each press sent one request. PR tabs drawn by three earlier versions kept their buttons until the tab was reloaded. In 104 randomized runs of 50 actions on GitHub-like pages, with shortened timers, no command ran twice and no unknown outcome disappeared unseen.
**Source:** `injectOpenTabs` in `extension/background.js`, the handover at the end of `extension/content.js`, and `tests/failure-notice.test.js`.
**Revisit when:** Chrome runs a reloaded extension's content scripts in open tabs itself, or the page gains state that text cannot carry.

Chrome does not run a reloaded extension's content scripts in tabs that are already open. Their buttons stayed on the page and could only ask for a reload. The worker now injects the files the manifest declares. The new copy fires a DOM event. The old copy answers only when its extension context is gone: it stops its listeners and timers, removes what it drew, and leaves its unsent notes, the unconfirmed outcomes nobody has seen, its list results, and the rows selected with Pull Tab's own checkboxes as JSON on the document element. A notice counts as seen after one uninterrupted second with at least half of it in a visible tab’s window, or when the user closes it. Notices that were seen and failures that certainly ran nothing are dropped, as they are when the page changes. Nothing is sent again. A run still waiting for its answer becomes an unknown outcome because the old copy can no longer receive it.

The page can read and forge that JSON. Notes only fill the note box. Notices and list results use Pull Tab’s own wording, with any diagnostic shown as plain text.

Versions from before the handover leave no mark on the page, so an update skips their tabs, and a press there asks for a reload as it always has. Until such a tab is reloaded, a note that was closed cannot be opened, and going back within the page can remove its buttons. Replacing their buttons in place was tried. Such a copy cannot report a run that waits on another page or a note that is closed, so the same command could go out twice without a warning, and its own navigation listener later removed the new buttons and the selection. A first install has no earlier copy to meet, so tabs without the mark get the files too, unless Pull Tab's buttons are already there.

**Cost, accepted:** a tab that is navigating during the reload can receive the files twice. The second copy stops at its first declaration, so the page keeps one set of buttons and the extension card lists "Identifier … has already been declared".

**Rejected alternatives:** reloading the tabs, which loses text typed into GitHub and the scroll position. Pinning the injection to a document id, inserting the styles first, and delaying the check left the card errors in place (measured).
