<div align="center">
  <p><a href="README.ko.md">🇰🇷 한국어</a> · <a href="README.zh-Hant.md">🇹🇼 繁體中文</a> · <b>🇺🇸 English</b> · <a href="README.ja.md">🇯🇵 日本語</a></p>
  <img src="docs/assets/icon.png" width="96" height="96" alt="">
  <h1>Pull Tab</h1>
  <p><strong>One click from GitHub to your repo, branch, or worktree.</strong></p>
  <p>Start Claude Code and send it PR or issue context, with an optional note for this run.</p>
  <p>A Chrome extension and native macOS app. Claude Code is optional.</p>
  <p><sub>Formerly Terminal Checkout — <a href="#updating">what changes when you update</a></sub></p>
  <p>
    <a href="https://github.com/dazebug/pull-tab/actions/workflows/ci.yml"><img src="https://github.com/dazebug/pull-tab/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
    <a href="#requirements"><img src="https://img.shields.io/badge/macOS-13%2B-333333" alt="macOS 13+"></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT license"></a>
  </p>
  <p><a href="#installation">Installation</a> · <a href="#usage">Usage</a> · <a href="#supported-terminals">Terminals</a> · <a href="#troubleshooting">Troubleshooting</a> · <a href="CONTRIBUTING.md">Contributing</a></p>
</div>

![Eight issues picked on a GitHub issue list open eight Claude Code sessions in cmux at once; the resolved ones get closed (recording sped up)](docs/assets/demo.gif)

## Features

- **13 presets, custom commands** — choose a workflow or define your own.
- **A worktree per PR** — open selected PRs in separate worktrees and terminal sessions.
- **Context for Claude Code** — `!gh …` lines run in claude's shell mode, then a one-off ▾ note for this run.
- **Chrome needs no terminal-control permission** — the permission attaches to the native app.
- **Synced buttons and commands** — Chrome sync across machines, with five interface languages.

## Installation

### Requirements

- macOS 13+, Google Chrome, and one of the [supported terminals](#supported-terminals)
- A Swift toolchain for building — the Command Line Tools (`xcode-select --install`) are enough
- Optional: [gh](https://cli.github.com) for the presets that call it and for cloning a repository you don't have yet, `claude` for Claude Code, and [zoxide](https://github.com/ajeetdsouza/zoxide), which finds your repositories wherever they live ([Getting into the repository](#getting-into-the-repository)). The shared problem area reports missing tools from your login shell when they affect a workflow.

### Supported terminals

| Terminal | Required setup | Conditions for typed Claude input |
|:---|:---|:---|
| iTerm2 | The Automation permission, granted to Pull Tab only | None beyond the permission |
| WezTerm | No macOS permission | A WezTerm window must already be running |
| Warp | No Automation permission | The Accessibility permission, and the target tab stays visible while input is delivered |
| cmux | Socket control mode `automation` (`password` and `allowAll` also work) | Shell integration must expose the surface's tty; delivery can continue in a background tab |
| cmux NIGHTLY | The same as cmux; a separate selection that never falls back to stable | The same as cmux |
| Rex | Enable **Remote Control** in Rex settings under **General**. Required only for **Switch to terminal**. | Typed input is addressed to the new session's terminal block and continues in the background. No additional permission is needed. |

The last column applies only to typed claude input. A button with no claude input, or whose one input rides in the opening message, needs only the required setup — see [claude input](#claude-input).

### <a name="2-build-and-install-the-app"></a>1. Build and install the app

```bash
git clone https://github.com/dazebug/pull-tab.git
cd pull-tab
./install.sh
```

`install.sh` builds the app, installs it to `~/Applications/Pull Tab.app`, and launches it. No sudo, non-interactive, idempotent.

### <a name="3-finish-in-the-setup-window"></a>2. Finish in the settings window

The settings window opens on General with the **First-time setup** guide: four steps, one open at a time. A finished step shows what was chosen.

1. **Terminal** — Pull Tab starts with one of the [supported terminals](#supported-terminals) installed on this Mac. Press [Change] to use another.
2. **Repository folder** — The folder that holds your clones. If Pull Tab suggests one, press [Use this folder]; otherwise press [Choose folder…]. Commands look there for a repository zoxide doesn't know and clone a missing one into it with `gh`. If zoxide already finds your repositories, you can press [Continue without a folder] instead.
3. **Add the extension to Chrome** — When you choose a folder in step 2 or continue without one, the app opens `chrome://extensions`. If the extension is already connected to the app, this step is done and is skipped. If the page did not open, press [Open the Extensions page]. In Chrome, turn on **Developer mode**, then drag the **Pull Tab extension** folder from the settings window onto that page. If you cannot drag it, press [Copy the folder path instead], click **Load unpacked** in Chrome, then press **⇧⌘G → ⌘V → Return → Select**. Leave Developer mode on — from Chrome 133, turning it off disables unpacked extensions.
4. **Press the button on GitHub** — The guide's button opens GitHub, or `dazebug/pull-tab` once the app finds a clone named `pull-tab` in the folder you chose. On a repository's page, press **Terminal** next to its name ([Press your first button](#3-press-your-first-button)). If you have changed your repository buttons, for example on another Mac, click the orange can in front of them first to see what each one runs. The guide closes when the command has opened in your terminal. Whether the command worked shows there.

After the guide, the three toolbar panes hold the settings:

- **General** — Use [Open test tab] ([Open test workspace] for cmux, [Open test session] for Rex) to check that a command opens in a new tab, workspace or session. This test does not verify that Chrome sent a request or that claude input was delivered. Under **After pressing a button**, choose whether the new terminal comes to the front or the current screen stays. Warp always switches to its new tab and shows this choice disabled. For Rex, enable Remote Control before testing **Switch to terminal**. With **Keep current screen**, open Rex first.
- **GitHub** — Change the repository folder here. In cmux pane or tab placement, leave **Workspace name for the group** blank for a new workspace, or enter a name to reuse a matching workspace or create it. With Rex selected, a list run opens one new session, by default with a pane per row, up to 25 rows. Choose **tab** under **When running multiple items** in the GitHub pane to open a tab per row in that session.
- **Slack** — Set the work folder and, optionally, a message to send with the link. Set a shortcut if you want to open Slack threads from the keyboard.

<details>
<summary>More on the settings window</summary>

- **First-time setup** — Native Host registration is checked and repaired when the app starts. Step 3 ends when the extension contacts the app, and step 4 when a command from GitHub has opened in the terminal, because a loaded extension does not show that a button works. The orange can only opens the button editor. [Close guide] ends the guide; [Show setup guide again] in Help brings it back, and it then waits for a new contact and a new command. A guide opened this way also ends when you close the window.
- **Help** at the bottom of General shows the version, last extension request, Native Host, app socket, selected terminal and login-shell tool results. For cmux, use [Copy cmux settings and open the file] or [Check cmux status again]. Rex reports one of these states: **Rex not installed**, **Rex unavailable**, **Remote Control required for foreground sessions**, **Reachable**.
- **Permissions and problems** — iTerm2 automation, cmux socket access and Warp Accessibility requirements appear as problem blocks when they need attention. The cmux status does not treat access denial as “not running.” Automation is recommended for cmux socket control; password and allowAll modes also permit it.
- **Warp claude input** — Accessibility is needed only for buttons that schedule typed claude input. The four shipped presets that schedule claude input all use that route. Delivery can continue only while the Warp tab is visible; without the permission, the app refuses the button before opening a tab.
- **Repository folder** — Commands try zoxide first. If zoxide has no matching repository and this field is set, the app looks under the selected folder and clones a missing repository there with `gh`, which must be installed and authenticated.
- [Edit GitHub buttons] at the top of GitHub opens the extension options page after the app has received an extension request.
- The app is invisible in daily use — no menu-bar icon, and it appears in the Dock only while the settings window is open. Reopen it from Spotlight (⌘Space) or Launchpad. Pressing an extension button starts the app automatically if it is off.
- Already using Pull Tab on another machine? If Chrome syncs under the same Google account, your buttons and commands come down automatically after you load the extension — no reconfiguration needed.

</details>
### 3. Press your first button

Open the GitHub page of a repository whose clone zoxide has recorded under the repository's name, or that sits at `<base>/<repo>` — or can be cloned there with `gh` — and press **Terminal** next to its name: a new terminal tab opens inside that repository. From there, [Usage](#usage) shows what each page offers.

## Updating

**Did you last install or update Pull Tab in 2026?** Before you start, wait until every tab you asked for is open and its claude input has been typed, and copy any note you have not sent.

```bash
git pull --ff-only
./install.sh
```

`install.sh` lets the app finish the work it has already accepted, for up to five minutes, and then replaces it. Buttons you press in the meantime run nothing and say that Pull Tab is shutting down. If the work takes longer, the script stops and tells you what to do next.

Then click ↻ on the Pull Tab card at `chrome://extensions`. Open GitHub tabs switch to the new buttons without a reload. Buttons drawn by an older version cannot switch: if a button in an open tab only flashes ❌ or asks you to reload the page, or a tab's buttons disappear, reload that tab. A reload discards any note you have not sent, so copy it first. A button that was still waiting for its result says that it could not confirm whether the command ran, so check the terminal before you press it again.

A rebuild whose code changed also changes the app's ad-hoc signing identity, so iTerm2 users allow the Automation prompt once more, and Warp users of typed claude input grant Accessibility again ([Troubleshooting](#troubleshooting)). Rex needs no macOS permission, so a rebuild changes nothing for it.

**Coming from Terminal Checkout?** Run the same two commands above. `install.sh` installs `Pull Tab.app` and removes `Terminal Checkout.app`. Your buttons, commands, and app settings carry over. The extension card shows the old name until you refresh it. If you had the app set to open at login, check **Open Pull Tab at login** in the Slack pane once: we haven't verified that macOS carries that setting over to the renamed app. GitHub redirects the old repository address. To update your clone's remote, run `git remote set-url origin https://github.com/dazebug/pull-tab.git`.

<details>
<summary>Presets improved since you last saved?</summary>

Your saved buttons keep the exact command you already had — nothing is rewritten behind your back. When presets change, the options page lists each affected button as `old → new`, explains the change and provides a checkbox. Shipped preset rewrites are pre-checked; a customized command is unchecked and marked as a behavior change because the rest will run in the directory chosen by the new entry clause. Applying selected changes updates the draft; [Save] writes it, while [Keep mine] records the review without changing your command. If another device changes settings after this page loads, Save is refused rather than overwriting them, and your edits stay on this page. If the page shows a sync conflict, choose [Load the latest settings], make your edits again, then press [Save]. Export contains only saved settings. A command you customized is rewritten only when its first clause is exactly the old one — anything else is listed for you to handle. Since the schema version travels in `storage.sync`, deciding once settles it on every machine on your account.

</details>

## Usage

<a name="pr-pages"></a><a name="issue-pages"></a><a name="pr-and-issue-list-pages"></a><a name="repository-pages"></a>Each GitHub page kind gets its own set of up to five buttons, labelled with short text or an emoji. The orange can at the front of each group opens that group in the button editor. Pull Tab's icon in Chrome's toolbar does the same for the page you are on.

| Page | Where the button appears | Default button |
|:---|:---|:---|
| PR | Next to the branch names in the PR header | **Checkout** — checks out the PR branch, or enters its `../{repo}-{branch_underbar}` worktree if that fails |
| Issue | Next to the Open/Closed badge | **Open in Claude** — starts claude with the issue, its comments and its cross-reference numbers, fetched in shell mode |
| Repository | Next to the repository name | **Terminal** — moves into the repository |
| PR list | Above the list | **Checkout + Claude** — one detached worktree (`../{repo}-pr-{number}`) and claude session per selected PR, via `gh pr checkout` |
| Issue list | Above the list | **Open in Claude** — one claude session per selected issue, with its comments |

- **List pages** — select rows with GitHub's checkboxes (Pull Tab adds its own where GitHub shows none); each selected row opens its own session, up to 25 per batch. If only some rows open, check the result beside each row and the summary above the list. With an unchanged selection and known results for every row, Pull Tab leaves only confirmed unsent rows selected, and an unknown result leaves the selection intact.
- **The default PR checkout** expects the branch on `origin`, so it doesn't handle fork PRs; the PR-list preset uses `gh pr checkout`, which does.
- **Presets that call `gh`** — Review with Claude on PRs, Checkout + Claude on PR lists, Open in Claude and Start work on issues, and Open in Claude on issue lists — need it installed and logged in (`brew install gh`, then `gh auth login`); the shared problem area reports when it is missing.

<details>
<summary>All 13 presets</summary>

Press + beside a button spot, then [Add] next to one of that spot's presets or next to [Blank button]: the button is added and its editor opens. To turn an existing button into a preset, click the button and choose [Replace with a preset], which appears when that spot has a preset other than the button's own. A replaced button loses its edits to the command, Claude inputs, text and description. Pull Tab asks first if the button differs from a preset or an untouched blank. You can also write your own commands with [variables](#variables).

| Page | Button text | What it runs |
|:---|:---|:---|
| PR | Checkout | `{cd} && git fetch origin && { git checkout {branch} \|\| cd ../{repo}-{branch_underbar}; }` |
| PR | Checkout + Claude | the same, then `claude` |
| PR | Worktree + Claude | fetch, create or reuse `../{repo}-{branch_underbar}` as a worktree of `{branch}`, fast-forward it, then `claude` |
| PR | Worktree | the same, without claude |
| PR | Review with Claude | `{cd} && claude`, then `!gh pr view {number} --comments` and `!gh pr diff {number}` in claude's shell mode |
| PR list | Checkout + Claude | per selected PR: a detached worktree `../{repo}-pr-{number}`, `gh pr checkout {number} --detach`, then `claude` |
| Issue | Open in Claude | `{cd} && claude`, then the issue, its comments, and the numbers of the issues and PRs that cross-reference it, through shell mode |
| Issue | Start work | creates or reuses a worktree `../{repo}-issue-{number}` (a new branch `issue-{number}` from `origin/{main}` when it creates one), then `claude` with the issue's comments |
| Issue | Terminal | `{cd}` |
| Issue list | Open in Claude | per selected issue: `{cd} && claude`, then the issue's comments |
| Repository | Terminal | `{cd}` |
| Repository | Open in Claude | `{cd} && claude` |
| Repository | Update main | `{cd} && git checkout {main} && git pull --ff-only` |

On issues, Open in Claude schedules these shell-mode lines. Start work on issues and Open in Claude on issue lists schedule only the second:

```bash
!gh issue view {number}                       # body and metadata
!gh issue view {number} --comments            # comments
!gh api repos/{owner}/{repo}/issues/{number}/timeline \
  --jq '[.[]|select(.event=="cross-referenced")|.source.issue.number]'   # numbers of issues/PRs that cross-reference this one
```

</details>

## Claude Code

### claude input

If a button's command runs `claude`, select it on the example page to edit up to 10 inputs in the panel beside the example — for example `!gh pr diff {number}` followed by `Summarize the risky parts`; reorder rows by dragging or with `↑`/`↓`. [Example run] under the command shows the command with example values for display only; the app builds the real command when the button runs. The app supplies an eligible opening message at launch or types inputs into the running session:

- **`!` inputs are typed into claude's shell mode**, so they run as real shell commands and their output stays in the session. Consecutive ones are merged into one line only when the safety checks pass and the line fits within 4 KiB.
- **Exactly one plain-text input can become the opening message** when the command, shell and executable checks below pass; otherwise it is typed.
- Slash commands, `#` memory lines, and other input combinations are typed.

<details>
<summary>How inputs are delivered</summary>

**`!` inputs are typed, and a run of them is typed as one line.** A `!` line only means "run this in the shell" to claude's own input box: passed as an argument at startup it arrives as ordinary text, and claude then decides to run it with its Bash tool — which can stop for a permission prompt and costs a turn (measured). Typed, it runs as a command and stays in the session as one.

- **Consecutive `!` inputs are merged into a single line** joined with `;`, each preceded by a banner so the outputs can be told apart. Three inputs are then one type-and-submit cycle instead of three. `;` and not `&&`: separate `!` lines never stopped each other, and the merge keeps that — a failing command does not swallow the ones after it.
- **Merging is skipped when it would change what runs.** Submitted separately, each `!` line gets a fresh shell — `!export TOKEN=x` does not carry into the next input — but a merged line shares one. So a run containing anything that changes shell state (`cd`, `export`, `source`, `set`, `exit`, `VAR=…`) is typed one input at a time, as is a run whose syntax could run past its own end. That second test is deliberately blunt: **any unquoted `#` or `=` stops the merge wherever it sits**, and so do a heredoc, a trailing `&`, an unterminated quote, a compound-command keyword (`if`, `for`, `while`, `case`…), and a body that begins or ends with an operator. `echo a#b` is harmless and gets typed on its own anyway — the check does not try to prove which `#` is a comment, because it got that wrong twice. Quote it (`echo 'a#b'`) and the run merges again. It costs a cycle and keeps `["!cd sub", "!rm -rf build"]` deleting the directory you meant.
- **A merged line longer than 4 KiB is typed input by input instead.** Nothing is ever truncated — the limit exists because Warp's injection helper refuses more than 8 KiB in one request, and merging, being the optimisation, is what gives way.
- What runs is exactly the text you wrote, in the directory claude is running in, through claude's shell mode — so it appears in the session as a command, with its output, the way it would if you had typed it.
- A plain-text input, a slash command and a `#` memory line are each typed on their own; a run of `!` ends at the first input that is not one.
- An input containing a NUL byte is rejected outright rather than delivered altered — a tty cannot carry it.

**A list holding exactly one plain-text input can become the opening message instead.** Plain text is just a message, so it can be appended to your command as claude's first argument and the session starts with it already in — no typing, no screen reading, no waiting for claude to boot. It is appended only when every rule below holds; otherwise it is typed:

- It is handed to **`command claude`**, not to `claude`. `command` is POSIX for "skip functions and aliases, run the executable", so a wrapper of that name cannot receive your text. It does **not** skip shell builtins, which is why a command that loads one (`zmodload`, `enable`) stops the append instead.
- Because of that, **appending needs a `claude` executable to exist**. The app asks your login shell at startup — in a child shell, so a function or an alias of yours does not hide the file behind it, and it checks the file is actually runnable. If `claude` is *only* a function or an alias, the input is typed instead of being passed as the first message and the shared problem area explains this. Slack links can only be passed as the first message, so they will not open.
- The append only happens when the rendered command is a plain chain (`&&`, `||`, `;`, `|`, groups, subshells) whose **last command is a bare `claude`** — no flags, not on the receiving end of a pipe, no redirect, nothing after it. Flags are out because some of them (`--resume`) swallow the argument as their own value.
- Beyond that, **every word of the command has to be one that would be safe as a command name**: nothing that can rebind a name in that shell (`function`, `alias`, `eval`, `source`/`.`, `hash`, `trap`, `export`, an assignment like `PATH=…`, a compound keyword such as `if`/`for`/`while`/`case`) and nothing quoted or expanded, which the app cannot read. The price is over-folding — `git add . && claude` and anything with a quoted argument are typed instead, which is what they did before.
- Your login shell has to be POSIX-family (`sh`, `bash`, `zsh`, `dash`, `ksh`…), and the message must be single-line. In csh/tcsh a `!` anywhere in your text is history-expanded **even inside single quotes** and takes the whole command line with it (measured: `echo START; /bin/echo -- 'do it!x'` prints only `x: Event not found.` — `START` never runs), and a newline would end the command line early in both iTerm2 and WezTerm.
- **Mixing is not allowed.** If the list has plain text *and* anything else, everything is typed. Sending an opening message and typing into the same session races claude's startup: submitting that message clears the input box 2∼3 seconds in, and anything typed before then is wiped (measured).

**What typing costs, and what the app will and won't tell you.**

- The app waits up to **2 minutes** for claude to be ready in the new tab, then gives up and says so in its log. It never types into the shell: it waits for claude to be the foreground process with the tty in raw mode first.
- Before each input it types a short random marker, watches it appear, clears the box, and watches it go — that is how it knows the screen it reads is this pane, that what appears is really in the input box, and that the terminal's Ctrl+U was actually acted on. Then it types the input once and submits it.
- Delivery holds while claude's trust prompt for a first-time folder is up. Accept within about **15 seconds** and it continues; take longer and it gives up from that input on.
- The log says **sent**, not delivered. Whether claude turned a submitted line into a message is not something anything outside the TUI can establish, so the app does not claim it. If a return key never took effect, that input is lost and the log still counts it as sent.
- **On cmux and cmux NIGHTLY, delivery is addressed to the created surface and continues in a background tab**; neither channel uses Warp's focus-dependent screen proof or needs Accessibility permission.
- **Rex sends typed input to the new session's terminal block**. Delivery continues in background sessions and needs no Accessibility permission.

</details>

### A note for Claude

A button whose command has the word `claude` in it gets a ▾ caret, on page headers and list batch buttons — even one that stores all 10 inputs, because your note takes a slot of its own. It opens a one-line box with the inputs the button already sends listed above it. Your note is sent after them, so Claude reads it with any fetched context already there; it belongs to that one click and is never saved, and on a list page every session in the batch gets it.

The note is one line of plain text, at most 4096 bytes of UTF-8. It may not start with `!`, `/`, `#` or another kind of space or invisible character, contain a `{…}` span, or hold line breaks, tabs or other control characters.

Enter or the send button sends; the button shows ⏳, then ✅, ❌, or ⚠️ if the result could not be confirmed. ✅ means the app accepted the command and opened the terminal; delivery to Claude is reported in the app's log. On detail and repository pages, if the send fails, the box stays open with your note, the reason, and what to do next. If that spot no longer runs the same command with the same Claude inputs, the box closes and the reason appears below the buttons. For a list run, the box closes and each row shows whether it opened. If not every row did, a line above the list says why and what to do next; when the reasons differ, each row gives its own. If the whole run was refused or its reply was lost, only that line appears. Your note is still there when you open the box again, unless every row opened.

<details>
<summary>More on notes</summary>

- The list above the box shows the stored inputs in order, with `{number}` and the other variables still unfilled — they are filled in when you send. A button with no stored inputs shows no list.
- Ordinary spaces at either end are removed before the checks. The first-character rule exists because the app would read those characters as a shell command or an input-box command, and a `{…}` span because the app would read it as a variable. Line breaks, tabs and other control characters are refused rather than removed, and text with a line break in it is refused as you paste or drop it, instead of being flattened onto one line.
- Saving in the options page or syncing from another device updates buttons in open GitHub tabs. A group whose note box is open is updated when the box closes. If a button was edited, moved or deleted before you send, and that spot no longer runs the same command with the same Claude inputs, Pull Tab sends nothing, closes the box, redraws the buttons, and keeps the draft. If no button in that group runs the command and inputs you wrote a note for any more, the next note box you open empty in the same group shows the latest such note below the input, and [Insert] puts it in.
- Keys an IME is still composing with are left to it: in Korean one Enter commits the last syllable and sends the whole note once, and Esc closes the box with the note kept; in Japanese the Enter that confirms a conversion only confirms it, and the next Enter sends.
- On detail and repository pages, a failed button press shows the reason and next step below the button. If a note could not be sent for any other reason, they appear in the box. The original error stays in the console. A note you close without sending, or one that failed, comes back the next time you open that button's box on that page, until the page reloads.
- On list pages the batch carries the rows selected when you press send.
- The route it takes — typed into the session or handed over as the opening message — follows the [claude input](#claude-input) rules, and the app decides it after its own trimming, so it is not promised here. A typed note on Warp needs the Accessibility permission like any typed input.

</details>

### Known limits

- With Rex, each press opens its own session. Pull Tab does not close sessions, so close the ones you no longer need in Rex.
- With **Keep current screen**, open Rex first. Pull Tab refuses background requests while Rex is closed.
- Inputs are single-line only.
- The app clears the input box before each input and attempts cleanup when delivery ends; this can erase a draft you type during delivery. Cleanup can fail, leaving text that Enter would submit.
- A button whose inputs are typed is **refused before anything opens** — ❌, no tab — when the app can tell it couldn't deliver them: on Warp without the Accessibility permission or the bundled injection helper, and on WezTerm with no WezTerm window running. A button with no claude input, or whose one input rides in the opening message, is unaffected; a click that carries a note is judged with the note included.
- **On Warp, typed input is delivered only while its tab is on screen.** Switching away pauses delivery; coming back resumes it.
- A ✅ means the app accepted the command and opened the terminal. The app's log reports inputs sent and delivery failures; it cannot confirm that claude received each input.

<details>
<summary>What the app cannot see in your shell</summary>

Two things need your shell and filesystem at run time, so the app cannot check them before appending an opening message: a **`PATH` that resolves `claude` to a different program**, and a **`command` function or alias in your rc**, which would capture the `command claude` invocation.

</details>

### Open a Slack thread in claude

1. In Pull Tab's Slack pane, set the work folder and, optionally, **Message to send with the link**.
2. Click **Set shortcut** and press the key combination you want, such as ⌃⇧⌘C. It must include ⌘, ⌃ or ⌥.
3. Tick **Open Pull Tab at login**. The shortcut works only while the app is running, and this opens the app when you log in.
4. In Slack, use **Copy link** on a message, then press the shortcut. Pull Tab reads the link from the clipboard, starts claude in the configured folder and passes one opening argument with the link first and the optional message after it. claude must be able to use your Slack MCP to read the thread.

The shortcut works whichever app is in front, Slack included. The clipboard decides only which Slack message claude reads; the work folder, the message sent with the link and the command come from Pull Tab's settings.

## Configuration

The app's General, GitHub and Slack panes hold its settings. Buttons, commands and the main branch live in the extension options page — after the app receives an extension request, choose [Edit GitHub buttons] in GitHub, or open `chrome://extensions` → Pull Tab → Extension options. The page shows an example GitHub view for editing, not a live GitHub page.

- The save bar shows whether your edits are unsaved, saving or saved. [Discard changes] discards unsaved edits, and [Save] is the only action that writes extension settings.
- Choose a page tab, then select a button in the example to edit its command, Claude inputs, text or description beside the example. Use + at a location to add a preset or a blank button. Drag buttons within their location or use `←` and `→` to change their order on GitHub.
- Settings live in Chrome's `storage.sync`, so Chromes signed into the same Google account with "Extensions" sync enabled share them. Backups record the settings generation, and importing a partial backup reviews the combined draft against the older generation.
- The **Backup** section contains [Reset to Defaults], [Export (JSON)] and [Import…]. Reset requires confirmation and updates the draft; export contains saved settings only, and import fills the draft for review before [Save].

<details>
<summary>More on sync and backups</summary>

Sync works across machines because the extension ID is pinned by the manifest `key`, so it is the same everywhere. Duplicating a button adds a `(1)`-style suffix to its button text, or to the description of an emoji button when it has one. Older versions can read and run buttons with empty descriptions, but their options page requires a description before it can save settings.

The backup file records which generation of the presets it was written against: an older backup gets the same update notice as saved buttons do, covering the whole form afterwards rather than just the keys the file carried, and a backup from a newer extension is refused instead of half-read.

</details>

### <a name="1-decide-how-commands-find-your-repositories"></a>Getting into the repository

Every preset opens with `{cd}`, the clause that moves into the repository. The app renders it from the **Repository folder** in the GitHub pane:

| Repository folder | What `{cd}` becomes |
|:---|:---|
| not set | the zoxide jump — into the folder zoxide has recorded under exactly the name `{repo}`, ignoring case |
| `<base>` | the zoxide jump, falling back to `<base>/{repo}` **if that is a git repository**, falling back to `gh repo clone {owner}/{repo} <base>/{repo}` |

The jump is tried first, so a folder it finds is never overridden. With a repository folder, a repository found neither way is cloned with `gh repo clone`, using your `gh` protocol and authentication settings. The repository folder is stored only on this Mac, never in the synced extension settings.

<details>
<summary>Using zoxide</summary>

[zoxide](https://github.com/ajeetdsouza/zoxide) jumps to a repository wherever it lives. Install it and add its init line to your shell config:

```bash
brew install zoxide
echo 'eval "$(zoxide init zsh)"' >> ~/.zshrc && source ~/.zshrc
```

The commands run the `zoxide` executable, so z.sh and its ports don't count. zoxide learns the directories you visit, so a repository you have never `cd`'d into isn't in its database yet — until it is, the jump fails, which is exactly what the repository folder covers. With a repository folder set, the GitHub pane notes that a missing `zoxide` still leaves the fallback available.

The jump asks `zoxide query --list` for the folders zoxide has recorded under the repository's name and enters the highest-ranked one whose name is exactly `{repo}`, ignoring case. That is deliberately not `z {repo}`: zoxide matches `{repo}` anywhere in a folder's name and prefers the more recently used match, so `z` can land in a `{repo}-<branch>` worktree the presets create next to the checkout — and from inside the checkout itself it always goes somewhere else, because `z` skips the current directory. A clone kept under a different folder name isn't found by the jump either.

A freshly installed zoxide has an empty database, so the jump prints `zoxide has not recorded a directory named {repo}`, exits non-zero, and nothing after the first `&&` runs. The command *was* delivered and the failure happened inside your shell, so the button still reports success and that message in the terminal is the only sign. A missing zoxide (`command not found`) fails the same way, and the repository folder covers both.

The middle step checks that `<base>/{repo}` really is a git repository rather than just entering it. A directory that exists but isn't a checkout — an empty folder left over from an interrupted clone, a scratch directory — would otherwise pass for "found it", and the rest of the command (`git fetch`, `git checkout`) would run there. When the check fails, git says so on screen (`fatal: not a git repository`) and the clone step takes over; if that folder isn't empty, the clone stops with `destination path ... already exists and is not an empty directory` rather than touching what's in it.

</details>

### Variables

| Variable | Value | PR | PR list | Issue | Issue list | Repo |
|:---|:---|:---:|:---:|:---:|:---:|:---:|
| `{cd}` | move into the repository — filled in by the app, not the page ([above](#getting-into-the-repository)) | ✓ | ✓ | ✓ | ✓ | ✓ |
| `{repo}` | repository name | ✓ | ✓ | ✓ | ✓ | ✓ |
| `{owner}` | repository owner (for `gh api repos/{owner}/{repo}/…`) | ✓ | ✓ | ✓ | ✓ | ✓ |
| `{main}` | main branch (see below) | ✓ | — | ✓ | — | ✓ |
| `{number}` | PR/issue number (digits only; on a list page, from the selected row) | ✓ | ✓ | ✓ | ✓ | — |
| `{branch}` | the PR's head branch (the side being merged) | ✓ | — | — | — | — |
| `{base}` | the PR's base branch (the side merged into) | ✓ | — | — | — | — |
| `{branch_underbar}` | `{branch}` with `/` replaced by `_` (for worktree directory names etc.) | ✓ | — | — | — | — |

Variables work identically in commands and claude inputs. Page-supplied values are restricted to ASCII letters, digits, and `-_./`. `{cd}` is app-generated shell syntax assembled from validated ingredients, and it requires `{repo}`. A detail-page template works on a list only when every variable it uses is available there; a missing variable gets the run rejected.

**`{main}`** resolves as per-repo exception → page detection → global default. PR pages detect the base branch; repository and issue pages detect the repository's default branch, so a `master` repository needs no exception.

**`{base}`** is read from the PR page as-is, with no exception or fallback — use it where the true merge target matters (`git rebase origin/{base}`). If it can't be read, the run is rejected rather than substituted.

### Language

Pull Tab ships **English, Korean, Japanese, Simplified Chinese and Traditional Chinese**. The app follows the **Language** row in the General pane, your macOS language by default; the extension follows **Chrome's** display language, so the two can differ.

> **Translation notice.** The app's and the extension's English and Korean text is written by hand. **Their Japanese, Simplified Chinese and Traditional Chinese text is a machine-translated first pass and has not been reviewed by a speaker.** Corrections are welcome as issues or pull requests. Nothing we translate reaches a shell.

<details>
<summary>How each side resolves its language</summary>

- **Nothing that reaches a shell is translated**: the test command and the clause the app builds to enter a repository are fixed English by construction, and your own command templates are never touched.
- **[Follow the system language]** is the default. It follows your macOS language order and picks the first of the five it can answer; a language none of them covers falls back to **English**. Choose an explicit language and it is honoured as chosen — it never falls through to a third language you did not name. The list is written in each language's own script, so you can find your way back out of one you cannot read.
- **The app's own text changes immediately.** Choosing [Follow the system language] resolves against the system-owned language order, not an `AppleLanguages` value this app wrote earlier. System dialogs drawn by macOS — file pickers, alerts, the menu bar's standard items — follow from the **next launch**, which is why the General pane offers a restart after you change the app language. Pressing restart while a claude input is still being delivered does nothing except say so: the delivery would be cut off, so it is refused rather than queued, and you press again when it has finished.
- **The extension does not ask the app anything.** Message ids are resolved from Chrome's display-language catalogue when the extension draws, so changing that language (at `chrome://settings/languages`) and reloading a page is all it takes — Chrome has no per-extension language setting. Saved button labels are text snapshots from when they were saved, so changing Chrome's language does not rewrite those labels; recreate or edit the button to give it new text. A language Chrome is set to that we do not ship falls back to **English**, and the page says so in its own `lang` attribute.
- `zh-Hant` covers Hong Kong and Macau as well, which is what macOS itself does with those regions.
- **[Follow the system language] clears only an override this app recorded and that still has the same value.** A per-app choice made in System Settings, an `-AppleLanguages` argument, or something with higher priority remains in charge; the app does not delete a value it cannot prove it wrote. The macOS permission prompt is a separate case again: it is drawn by macOS itself, and whether it follows your choice here is not known.

</details>

## How it works

```mermaid
flowchart LR
    EXT["Chrome extension"] -->|stdio| RELAY["relay<br>(forwarding only)"]
    RELAY -->|unix socket| APP["Pull Tab.app"]
    APP --> TERM["your terminal"]
```

macOS attributes Automation permission to the *responsible process*, so a native host that Chrome spawned and that drove the terminal itself would put that permission on Chrome. Here the relay Chrome spawns only forwards bytes to the app's unix socket, launching the app in the background if it isn't running. The app, started through LaunchServices as its own responsible process, validates the request, renders the command, decides how claude input is delivered, and drives the terminal — so the permission attaches to Pull Tab, never to the browser. Why each piece is shaped this way is recorded in [`docs/context/`](docs/context/index.md). Rex uses its own Remote Control setting to show foreground sessions and requires no macOS Automation permission.

## Security

- Command templates are trusted configuration you wrote; values read from GitHub pages pass the [variables](#variables) character whitelist, which prevents command injection.
- The app socket, cmux automation mode, the local Rex server, and the Warp injection helper trust every process of the same macOS user.
- The extension runs only on `https://github.com`.
- A script running on the GitHub page — an XSS, or another extension with access to the site — can change a note's text before you press send, and claude takes it as yours. It cannot send a note by itself: faked clicks and key presses are ignored.

<details>
<summary>Mechanics</summary>

- Chrome launches the Native Host relay only for whitelisted extension IDs (`allowed_origins`) — enforced by Chrome, not by the relay itself.
- The app socket is mode 0600 with peer verification, and the Warp injection helper is killed the moment delivery ends.

</details>

The full trust model and how to report a vulnerability are in [SECURITY.md](SECURITY.md).

## Troubleshooting

<details>
<summary><b>"Native host has exited", or the extension doesn't respond</b></summary>

Open the settings window (launch Pull Tab from Spotlight); the shared problem area shows the issue. If Native Host registration needs attention, use [Register or update Native Host]. If you moved the repository or reinstalled the app, run `./install.sh` again.

</details>

<details>
<summary><b>You denied a permission</b></summary>

For iTerm2, click **Open System Settings** in the problem block. Under **Privacy & Security → Automation**, turn on iTerm2 under Pull Tab, then press the button again on GitHub. For Warp screen reading, use the action in its problem block to open **Accessibility** settings.

</details>

<details>
<summary><b>cmux or cmux NIGHTLY socket access is denied</b></summary>

In General, open Help and choose [Copy cmux settings and open the file] to copy the JSON fragment and open `~/.config/cmux/cmux.json`. The app recommends `automation`; `password` and `allowAll` also permit socket control. Both channels share this file, and the app never writes it.

</details>

<details>
<summary><b>cmux or cmux NIGHTLY is not running</b></summary>

[Open test workspace] in General starts the selected channel without arguments. After its socket appears, open Help and choose [Check cmux status again]. NIGHTLY is a separate bundle and is never silently replaced by stable. [Copy cmux settings and open the file] only copies the JSON fragment and opens the existing file or its folder; it never starts cmux or writes a file.

</details>

<details>
<summary><b>The cmux or cmux NIGHTLY command ran but claude input is missing</b></summary>

The pane's shell integration may be off, so `debug.terminals` has no tty for the surface; the command is kept, but claude input is abandoned. Check the app log with `log show --predicate 'subsystem == "com.dazebug.terminal-checkout"' --last 15m --info`.

</details>

<details>
<summary><b>Rex Remote Control is off</b></summary>

If Help shows **Remote Control required for foreground sessions**, a foreground request fails before creating a session. For “Switch to terminal”, enable Remote Control in Rex Settings → General → Remote Control. “Keep current screen” works without it. Then select [Check Rex status again].

</details>

<details>
<summary><b>Rex is not running</b></summary>

If Help shows **Rex unavailable**, select [Open Rex] in the problem block at the top of the settings window. Then, in Help, select [Check Rex status again] before requesting a background session. Background sessions require Rex to be running. Foreground requests start Rex when needed.

</details>

<details>
<summary><b>claude input isn't delivered on Warp</b></summary>

Typed input (every `!` input, so all four shipped presets that schedule claude input) needs the Accessibility permission; an input that rides in the opening message does not. A note from the ▾ caret is one more input: added to a button that already schedules one, it makes a list of two, which is typed — the app counts after its own trimming, so a stored input made only of characters it trims away does not count. If the button showed ❌ and no tab opened, the app knew up front it couldn't deliver: follow the Warp Accessibility problem block in the shared problem area or reinstall to restore the bundled helper. If the tab did open and only the input is missing: were you looking at that tab until delivery finished? Switching away makes the app wait (it resumes when you return). Otherwise the reason is in `log show --predicate 'subsystem == "com.dazebug.terminal-checkout"' --last 15m --info`.

</details>

<details>
<summary><b>A claude input was typed instead of riding in the opening message</b></summary>

That is the normal path for anything with a `!`, a slash command or a `#` line in the list: only a list holding exactly one plain-text input is appended to the command (two plain lines would need a newline between them, so they are typed). A note from the ▾ caret counts as one of the inputs. If a single plain-text input is still being typed, the command has to end in a bare `claude` (no trailing flag, redirect, pipe or comment), every word you wrote has to be readable and safe as a command name (`git add .`, `-m 'msg'`, `export …` and `PATH=…` all stop it; the app's own `{cd}` clause counts as one plain word), the message must be single-line, your login shell has to be POSIX-family, and `claude` has to be a real executable rather than a function or an alias.

</details>

<details>
<summary><b>Permission prompts again after rebuilding</b></summary>

Ad-hoc signing means a build whose code changed also changes the signing identity; allow the Automation prompt once more. The Accessibility grant fails worse than that: the old entry stays listed in System Settings with its switch on but no longer applies, and toggling it does not revive it. `./install.sh` compares the installed and freshly built code hashes and, only when they differ, resets that entry so you can grant it again — it matters only if you use Warp claude input. If the reset can't run, the script prints the single command to run yourself instead of doing anything interactive.

</details>

<details>
<summary><b><code>zoxide has not recorded a directory named …</code>, and nothing after it runs</b></summary>

zoxide has no folder of exactly that name: you haven't `cd`'d into the repository since installing zoxide, or your clone's folder is named differently from the repository. The first clause of the command fails and the `&&` chain stops there. The app can't see this: the command was delivered and died inside your shell, so the button still reports success. Set a **repository folder** in the GitHub pane and the command falls through to `<base>/<repo>`, cloning it when missing — or `cd` into the repository once by hand, which is what teaches zoxide. See [Getting into the repository](#getting-into-the-repository).

</details>

<details>
<summary><b><code>command not found: zoxide</code></b></summary>

Make sure zoxide is installed, your terminal uses a login shell that has it on its `PATH`, and `eval "$(zoxide init zsh)"` (or your shell's equivalent) is in your shell config — without the init line zoxide never learns new folders. A repository folder covers this case too, since a missing zoxide fails the same way an empty database does.

</details>

<details>
<summary><b>Buttons don't appear</b></summary>

GitHub sometimes changes the parts of its pages that the buttons attach to. Reload the page first. If the buttons stay away, update Pull Tab as described in [Updating](#updating). The icon in Chrome's toolbar still opens the button editor.

</details>

## Development

```bash
swift test --package-path app   # Core unit tests
node --test                     # extension (JS) unit tests — no dependencies
app/build.sh                    # build the app bundle (app/build/Pull Tab.app)
app/e2e.sh                      # relay ↔ socket ↔ server round-trip regression test (after building)
node tools/check-locales.js     # _locales structure: name parity and argument bindings against en
```

Start with [CONTRIBUTING.md](CONTRIBUTING.md). Architecture constraints and measured pitfalls are in [`CLAUDE.md`](CLAUDE.md), the touch points for a new terminal in [`docs/new-terminal-checklist.md`](docs/new-terminal-checklist.md), and the reasons behind the design in [`docs/context/`](docs/context/index.md).

## Uninstall

```bash
./uninstall.sh
```

Remove the Chrome extension yourself at `chrome://extensions`.

## License

[MIT](LICENSE)
