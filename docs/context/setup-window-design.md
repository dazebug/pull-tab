# Setup window design

## Three toolbar panes with per-pane previews

**Type:** decision
**Status:** active
**Evidence:** confirmed — the user chose B2 on 2026-10-03 and said they liked B with explanatory illustrations added; the dimensions below are from the mockups, not the shipped window
**Source:** user decision (2026-10-03); PR #108; mockups A, B, B2 and C, not kept in the repository; `app/Sources/App/SetupWindowController.swift`, `app/Sources/App/SetupWindowGeneralPane.swift`, `app/Sources/App/SetupWindowGitHubPane.swift`, `app/Sources/App/SetupWindowSlackPane.swift`, and `app/Sources/App/SetupWindowPreviewView.swift`
**Revisit when:** the user chooses a different settings-window structure or preview treatment

The old setup window stacked eleven equally weighted cards into a 600 × 1410 pt scroll and showed its help paragraphs even when nothing needed attention. The chosen B2 mockup has a macOS preference toolbar for General, GitHub and Slack and shows one pane at a time, with a shared problem and first-install area below the toolbar (first-time setup is now [a guide in General](#first-time-setup-opens-one-step-at-a-time)). Showing one pane at a time lets each category include its own preview without stacking all three panes into a long window. In the A mockup, terminal and after-running settings were shared by two entry points and sat above the tabs, so they remained visible from either tab; its usual mockup size was 720 × 515 pt. B2's mockup sizes were General 720 × 405 pt, GitHub 720 × 328 pt and Slack 720 × 364 pt. The B mockup was the shortest usual state at 600 × 279 pt for General, but had no illustration; the user asked to add the explanatory illustration. C used A's tab and shared-settings structure without illustrations as a comparison.

**Rejected — A, tabs with previews and shared settings above the tabs.** A kept terminal and after-running settings visible from both tabs and measured 720 × 515 pt in its usual mockup state; the user chose B2's pane-specific arrangement.

**Rejected — B, toolbar without previews.** B was the shortest usual mockup at 600 × 279 pt for General, but omitted the illustrations the user wanted added.

**Rejected — C, A's tab structure without previews.** C was the comparison layout; the user chose B2 with one illustrated pane visible at a time.

## A request record, not a pipeline health claim

**Type:** decision
**Status:** active
**Evidence:** confirmed — the user decided that the status must report receipt of an extension request rather than say “normal”; the app records arrival, not command success
**Source:** user decision (2026-10-03); PR #108; `app/Sources/App/SetupWindowPresentation.swift` and `app/Sources/App/SetupWindowGeneralPane.swift`
**Revisit when:** the recorded event changes from request arrival to evidence of command completion

General and its Help popover show the same relative time for the last extension request. Both treat the receipt as neutral text. The request record does not prove that the request parsed, a command succeeded, or claude input finished.

**Rejected — a pipeline strip and “normal” status.** The strip was read as a claim that the command had succeeded, which the request record cannot support.

## Problems appear first and use color and shape

**Type:** decision
**Status:** active
**Evidence:** confirmed — the user chose opening reasons first, newest first, followed by errors and warnings, and rejected a colored edge strip as “AI-like”
**Source:** user decisions (2026-10-03); PR #108; `app/Sources/App/SetupWindowPresentation.swift`, `app/Sources/App/SetupWindowSharedPanel.swift`, and `app/Sources/App/SetupWindowController.swift`
**Revisit when:** problem ordering, opening-reason lifetime, or the shared problem area's placement changes

The common problem area sits below the toolbar and before every pane. It lists the reason that opened the window first, newest first, then errors and warnings; a filled warning triangle or error circle before each title conveys severity together with text. Status glyphs start inside the text column, and wrapped lines align with the first line of text after the glyph. Opening reasons are not saved across app restarts because they describe the event that opened this window and would look current if shown on a later launch. Slack request failure clears when a later Slack request succeeds; a claude-input rejection clears when the window closes or its cause is resolved.

**Rejected — a colored strip along a block edge.** The user said that treatment looked “AI-like”; neutral surfaces and filled status symbols carry state instead.

## The repository base folder speaks only when unusable

**Type:** decision
**Status:** superseded by [Settings and next actions come first](#settings-and-next-actions-come-first)
**Evidence:** confirmed — the user said the window does not need to explain repository lookup order and should show a notice only when the setting cannot be used
**Source:** user decision (2026-10-03); PR #108; `app/Sources/App/SetupWindowPresentation.swift` and `app/Sources/App/SetupWindowGitHubPane.swift`
**Revisit when:** the user asks for repository lookup guidance or the base-folder fallback changes

The GitHub pane keeps the repository base-folder field without a help paragraph about search order or advice about an older button. It shows a notice only for an invalid saved value, a folder that does not exist yet, or an empty value with no zoxide fallback.

**Rejected — explaining lookup order and the older button in the pane.** The user judged that sequence did not need to be taught there.

## Initial selection follows the opening cause

**Type:** decision
**Status:** active
**Evidence:** confirmed — the user chose Slack for a Slack-request failure, General for a claude-input rejection, and otherwise the last pane selected during this app run, defaulting to General
**Source:** user decision (2026-10-03); PR #108; `app/Sources/App/AppDelegate.swift` and `app/Sources/App/SetupWindowController.swift`
**Revisit when:** the opening causes or pane-selection behavior changes

The selected pane is temporary navigation context for the current app run, not a machine preference to restore after a later launch. A language rebuild keeps the current pane.

**Rejected — saving the pane in UserDefaults.** The user chose not to carry a selection across app runs; an old pane choice is not an opening cause for a later launch.

## App and extension icon identity

**Type:** decision
**Status:** active
**Evidence:** confirmed — the user asked for more app identity in the settings window
**Source:** user decisions (2026-10-03, 2026-12-22); PR #108; `app/Sources/App/SetupWindowGeneralPane.swift`, `app/Sources/App/SetupWindowController.swift`, and `app/Sources/App/SetupWindowPreviewView.swift`
**Revisit when:** the user changes the icon treatment in the settings window

The General toolbar item uses the app icon, and the window title carries the app name. GitHub and Slack use SF Symbols. Preview prompts are neutral. The preview window lights use macOS colors because they depict macOS controls. The artwork, and why the extension no longer takes its icons from the app icon, are in [product-name.md](product-name.md).

**Rejected — use a gear for General.** The user asked for the app identity to be more visible, so the app icon is used in the toolbar.

## A single app action uses orange

**Type:** decision
**Status:** active
**Source:** `app/Sources/App/SetupWindowSharedPanel.swift` and offscreen AppKit design review
**Revisit when:** AppKit can preserve the primary colors in both window states

The first visible error action takes priority over the first visible installation step action, which takes priority over the first visible warning action. The visible pane's main action comes last and has no Return shortcut. Only the installation action takes Return while primary. The native bezel tint drew white text with insufficient contrast on orange. An attributed ink title improved the active window, but the native bezel turned gray in an inactive window. Drawing the primary bezel and title in a button cell preserves that treatment across both window states and keeps native sizing and interaction. AppKit stops using its own views for a button whose cell overrides a drawing method, and its older drawing makes a neutral title dimmer and thinner than the controls beside it, so only a button that can turn orange has that cell. Replacing the cell when the role changes was tried and dropped: in the older look, a button that had been laid out but not yet drawn kept AppKit's bezel and title views on top of the orange.

## The build names the SDK itself

**Type:** workaround
**Status:** active
**Evidence:** Swift 6.4.4 and Xcode 27.3 on macOS 27.2, 2026-12-28: `vtool -show-build` on an executable built each way
**Source:** maintainer decision to show the current macOS look, 2026-12-28; swiftlang/swift-driver#2240, swiftlang/swift-build#1887
**Revisit when:** no toolchain older than Swift 6.5 builds the app (swiftlang/swift-driver#2158 fixes it there). Then drop the linker options from `app/build.sh`; `app/verify-bundle.sh` tells whether that was right

AppKit has two looks for the same controls. macOS 15 and earlier draw the older one. macOS 26 and later draw the current one unless the executable names an older SDK in its build version. The default build engine of Swift 6.4 writes the deployment target there (13.0), so installed builds had the older look while every test drew the current one. `app/build.sh` gives the linker both versions, and `app/verify-bundle.sh` fails when an executable names another SDK. `swift build --sdk` and `SDKROOT` change nothing, and the older engine (`--build-system native`), which wrote the right version, is deprecated.

The SDK version switches more than the look. Apple's release notes mark such changes with "linked on" or "built with". One of them reaches this window: from the macOS 15 SDK on, a right click on a settings toolbar offers icons only or text only. The app keeps that off. The labels are the names of the panes, and the window does not save the choice.

## Titles are centred by hand in the older macOS look

**Type:** workaround
**Status:** active
**Evidence:** measured with off-screen AppKit probes on macOS 27.2, 2026-12-23
**Source:** maintainer report that a button's title sat too high in the installed app, 2026-12-23
**Revisit when:** the app no longer runs on macOS 15 or earlier

macOS 13 to 15 draw the older look. `xctest` names a current SDK, so a picture or a layout made in a test on a newer macOS does not show it. A copy of the test runner changed with `vtool -set-build-version macos 13.0 13.0 -replace` and signed again draws the older look there.

In the older look a push button keeps 5 pt above and 7 pt below its visible shape, a pop-up menu 1 pt and 4 pt, and AppKit places both titles 1 pt above the middle. The app moves them with `titleRect(forBounds:)`, the one override that leaves AppKit's own drawing in place. The current look centres titles itself and ignores it.

Segmented controls keep AppKit's position, about 1 pt high in the older look. Overriding `drawSegment` centres them but switches to the dimmer drawing.

## Segment selection has a persistent mark

**Type:** decision
**Status:** active
**Source:** `app/Sources/App/Theme.swift` and offscreen AppKit design review
**Revisit when:** native segment selection remains visible across active and inactive windows without the checkmark

The selected segment uses the border tint and a checkmark. The selected palette fill made the selected segment darker than its track, while the outline tint gave white text only 4.24 contrast. The checkmark still identifies selection when AppKit grays the bezel in an inactive window. AppKit supplies the keyboard and accessibility selection behavior.

## Settings and next actions come first

**Type:** decision
**Status:** active
**Source:** user decision (2026-12-22)
**Revisit when:** routine diagnostics become necessary to choose or complete the next action

Diagnostics mixed with settings made it hard to tell what to do first. Each pane now leads with the current settings and the next available action. Help holds diagnostics and detailed status. The repository folder field says in one sentence what the folder is for, and a notice takes that place when the setting cannot be used. General's preview shows what comes to the front. For cmux, the GitHub preview shows the inside of the workspace receiving the selected rows. A named workspace is drawn as if it already exists, and the caption explains what happens when it is missing. The previews illustrate settings rather than checking terminal health.

**Rejected — collapse diagnostics in place.** Even collapsed, diagnostics would occupy the settings pane and compete with its actions.

**Rejected — always show unused Slack controls.** Showing every control made untouched Slack settings look incomplete even for people who never use the shortcut.

## First-time setup opens one step at a time

**Type:** decision
**Status:** active
**Evidence:** confirmed — the user chose a guide that takes the General pane until it is finished or closed (2026-12-22), a folder step that the person answers, and a last step that recommends a page only from the chosen folder and points to the can (2026-12-23)
**Source:** user decision (2026-12-22); `app/Sources/App/SetupGuidePresentation.swift`, `app/Sources/App/SetupGuidePane.swift` and `tools/install-app.sh`
**Revisit when:** the extension is installed from the Chrome Web Store, or setup needs a step whose end the app cannot observe

The first-install checklist showed all of its steps at once, while the terminal and the repository folder were chosen elsewhere in the window, and any request finished it, even a rejected one. The guide opens only the first unfinished step. The steps end with an installed terminal, an existing folder or the person's choice to go on without one, a contact from the extension, and a command that opened in the terminal. What the command did there is not observable. A `hello` ends the Chrome step but not the GitHub step, because a loaded extension does not show that a button works.

The app stores two values for the guide: whether it was finished or closed, and whether the person went on without a folder. The open step is worked out from the current state each time, so a terminal removed later or a folder set elsewhere cannot leave a wrong mark. When the guide is opened again from Help, contacts and commands that arrived before that moment do not count, and the folder question is asked again unless the folder exists. Otherwise someone who opened it because a button does not work would see four finished steps. The button that repairs a missing extension folder goes straight to the Chrome step, because that person already used Pull Tab. Closing the window ends a guide opened in one of these two ways. The first-time guide comes back the next time the window opens, until its last step is done or the person presses [Close guide]. A command ends the guide only if the folder step was answered when the command arrived, when it started and once it had opened. In between, the folder can be chosen, cleared or unplugged, so the command may have found no way into the repository, and the app cannot see that. In the guide, a saved folder that does not exist counts as no folder: the step is open until the person answers it, and someone without zoxide is told that commands have no way into a repository. The saved path stays, because the folder may be on a disk that is not connected.

While the guide shows, the problem area leaves out what the steps already say. Other errors stay, and a warning appears only if it would make the first button fail or is the reason the window opened.

The folder suggestion comes from the installer. It looks at the folder Pull Tab was cloned into and passes the path and the number of repositories as launch arguments. The app shows the path as text and does not read the folder until the person accepts it, because macOS asks for permission when an app first reads Desktop, Documents or Downloads. The installer needs at least two repositories there: Pull Tab's own clone alone does not show that repositories are kept in that folder.

The extension is added by dragging its folder out of the window. The other way, **Load unpacked**, needs the path in a file picker, so [Copy the folder path instead] copies it and then shows those steps. The app writes the path to the clipboard only then. It used to do so each time it opened the Extensions page, and whatever the person had copied was gone. The drag offers a copy and nothing else, so dropping the folder in Finder leaves the app's own folder where it is.

The last step needs a repository page on which the first command finds a folder. If the chosen folder contains the directory `pull-tab/.git`, the button opens `dazebug/pull-tab`. Otherwise it opens GitHub. A `.git` file does not count: a linked worktree keeps it when its clone moves, and Git then refuses the folder. The app looks for that path in the background each time it draws this step, because macOS may have to download a folder whose contents iCloud keeps elsewhere. Until that look answers, the button opens GitHub. An earlier answer is not used, because the clone may have been moved since.

The step names the default button. Chrome's sync brings saved buttons along, so on a second Mac the button of that name may run something else or be missing. The app does not try to find out: the buttons live in Chrome, change with every Save and differ between profiles. It tells people who changed their buttons to press the can in front of them first. The can opens the editor in the Chrome profile that will run the command.

**Rejected — send the button's name with `hello`.** It was true only when Chrome installed the extension. A Save, a second button of the same name, another Chrome profile or a restart of the app each made the guide name the wrong button.

**Rejected — open the repository Pull Tab was installed from.** The installer passed the `owner/repo` of its checkout, and the app asked the login shell whether `{cd}` would enter that checkout. But a command looks for the name on the page. After a fork was renamed on GitHub, or right after another folder was chosen, the first command cloned a second copy, and another fork put in the same place was taken for the old one.

**Rejected — open the button editor from the guide.** The app can open a page only in the Chrome profile that was used last. If that profile has no Pull Tab, Chrome shows an error page while the app sees a success.

**Rejected — let zoxide's history end the folder step.** It saved people who use zoxide a step but no click, because answering the folder step also opens Chrome. The history changes in the person's shell while the app runs. An answer from launch was out of date, and asking again after a command could end the guide with a folder that was recorded after the command had failed. Setting a folder takes nothing away from these people: commands ask zoxide first.

**Rejected — finish setup when the extension connects.** The first press can still fail on a missing folder or a macOS permission, and the guide would already be gone.

**Rejected — let the app search for repositories.** It would read folders before the person accepted one.

**Rejected — pass the suggestion in a file or a default.** It would outlive the installation that made it.
