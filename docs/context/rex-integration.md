# Rex integration

Unless otherwise noted, the measurements below were made on 2026-12-08 with Rex 1.0.1 / API revision 31.

## Foreground placement uses Rex Remote Control

**Type:** decision
**Status:** active
**Evidence:** confirmed by the Rex foreground and background placement probes
**Source:** user decision on macOS Automation and live Rex placement probes, 2026-12-08 and 2026-12-23
**Revisit when:** the server can make a new session visible in the local Mac app without a client action, or Remote Control changes its refusal contract

A `session.new_window` call with `focus:true` changed the server's active window, but the new block still had no owner and no desired size after ten seconds. The displayed block had a Mac app owner and a desired size of 306×91. With `session.create`, the local app was attached at the first `client.list`, and the new blocks still had no owner or desired size 1.6 s after creation. The user chose Rex's own **Remote Control** setting in General for tab selection and declined an AppleScript path that would require macOS Automation permission.

In an existing session, `session.select` made the new tab visible within 124 ms without bringing Rex in front of Finder. Foreground placement writes the command, selects the new session through Remote Control and then activates Rex through LaunchServices. The command goes first because a person who is typing when the view changes types into the new shell, and their text would run in front of the command on the same line ([tab activation](tab-activation.md) has the case seen with iTerm2). A block takes input while nothing displays it, as in every background run. When Rex accepts the permission check but then fails to show the session, Pull Tab logs it and the press still counts as successful: the command is already running, and a failure on the button would invite a second press. Through the built app, with Rex already in front, a single press was answered after 373 ms and its new session was on screen after 506 ms at 306×91 cells. A command of 1.5 kB, which waits for the shell's raw mode before it is written, was on screen after 876 ms. A three-row run was on screen after 712 ms as panes, with the first pane focused, and after 714 ms as tabs, with the last tab focused. Selecting a nonexistent session failed after 5.3 s, showing that the app itself waits for a session it does not know yet. A read-only `client.update.status` action checks permission before anything is created. With Remote Control disabled the observed refusal was 403 with code `refused`. Checking after creation would leave a session behind on refusal. Creating a session changes neither the frontmost app's view nor what Rex shows, so background placement needs neither a client action nor app activation.

## Every press opens its own session

**Type:** decision
**Status:** active
**Evidence:** confirmed by creation, replay and batch probes
**Source:** user decision, 2026-12-23, and live Rex probes, 2026-12-08 and 2026-12-23
**Revisit when:** users ask to collect runs in one session, or Rex limits how many sessions a Mac can hold

One request creates one session for a single command, a whole list run, the Slack shortcut or the test button. In foreground mode the session is shown in the Rex window that is already open when one exists. Pull Tab never closes the session.

Before, a press added a tab to an existing session and Pull Tab had to guess which one. Rex lists a client's sessions in attachment order and does not identify the frontmost window.

Pull Tab still chooses the local client that can show the session. A connected client with `info.kind=app`, `info.platform=macos` and `principal.kind=peer` identifies the local Mac app. A Tailscale-connected iOS app reported `principal.kind=tailscale`.

`client.tab.new` was tried with Finder in front. It created a new session, but the reply only identified `performed_by`, leaving no tab or block ID for command delivery. The server call returns session, tab and block IDs. With no working directory given, the shell starts at home. The `rex new` CLI path uses the caller's directory.

Pull Tab sends no label. Rex names the session itself (for example, `shy-hollow`), and the start hook Rex installs for Claude Code asks the agent to rename the session it runs in.

A background request while the local app has no session is refused because the effect of creating the first session on the front window remains unmeasured.

## Session creation is retried once when its answer is lost

**Type:** decision
**Status:** active
**Evidence:** confirmed by a dropped-reply relay probe and live session creation replays
**Source:** live Rex relay probe, 2026-12-08, and live session creation replay probes, 2026-12-23
**Revisit when:** the CLI changes the exit status or text of a control-stream read failure, or Rex changes what an idempotency key covers

A relay between the CLI and the live server forwarded a `session.new_window` request and then closed the connection instead of passing the answer back. Rex had already created the tab. The CLI exited 1 with `Error: reading API control: reading control message: failed to get reader: failed to read frame header: EOF`. A second call with the same `idempotency_key` returned the same window and block IDs at the same revision, and the session had gained exactly one tab. `rex api describe` states the rule for both `session.new_window` and `session.create`: a call that repeats the key of an earlier successful call to the same method by the same principal, a short time later, creates nothing and returns the earlier response. Replaying `session.create` with the same key returned the identical answer and left one session in each probe, with three and 25 panes and with three and 25 tabs.

Creation is therefore retried once with the same key in two cases: the CLI process failed to run or was stopped at its timeout, and the CLI reported that it could not read the control stream (exit 1 and the `Error: reading API control: ` prefix). The CLI attaches the session on the same connection before it sends the request, so that message can also mean Rex never saw the request. The same key makes the retry correct in both cases, and the retry is immediate because the contract promises the replay only for a short time. Without the retry the button reported a failure and left an idle session behind, and pressing it again, with a new key, opened a second one.

An explicit answer is never retried. A rejection arrives in another form, such as the `session.new_window` rejection, which exited 3 with `Error: stream response "control-1" failed: session <id> not found (status=404 code=session_not_found)`, and a retry would only be rejected again. A failed dial exits 4 and has sent nothing. The command write is not retried either: a write carries no key, and a command typed twice runs twice.

## List runs open one session, with a pane per row by default

**Type:** decision
**Status:** active
**Evidence:** confirmed by live creation and layout probes on 2026-12-23 and split layout and framed list probes on 2026-12-19
**Source:** live `session.create` and `session.view` probes, plus earlier split probes and background and foreground runs through the built app's headless server
**Revisit when:** Rex changes layout creation, the order or lifetime of returned blocks, or the limits on a split tab

`session.create` takes all tabs and their layouts in one call: one tab split into a pane per row for **pane**, or one tab per row for **tab**. The response keeps the order of `initial_windows` and each tab's `block_ids` in depth-first order, visiting `before` first. Both orders matched `session.view` for 3 and 25 rows and are the sole basis for mapping rows to blocks. With **tab** the last tab is active and is selected for foreground placement; with **pane** the first pane has the focus. The command for that block is written before the session is shown, and the other rows follow. A background run keeps the same order, because the person can open the session while the run is still writing. The tab arrangement previously made one creation call per row. Creating one session for the run takes one call.

A split's `ratio` is the fraction occupied by `before`. The balanced tree allocates `first = ceil(n/2)` leaves to that side and sets `ratio = first/n`, starting horizontally and alternating direction at each depth. For 3 panes the normalized rectangles `[x,y,width,height]` were `[0,0,0.667,0.5]`, `[0,0.5,0.667,0.5]`, and `[0.667,0,0.333,1]`. At 25 panes every area was 0.04 and creation produced no blocks-per-window conflict. The app caps both Rex arrangements at 25 rows, the same as cmux's pane cap and the request's batch cap, so a request over 25 rows is refused by the batch cap before any launch and no fallback to tabs is reachable. The server's actual blocks-per-window limit remains unmeasured. With `idempotency_key` and `initial_windows`, creation took 64∼195 ms for one shell, 115 ms for three panes in one tab, 100 ms for three tabs, 1.2 s for 25 panes and 1.3 s for 25 tabs. Creation uses a 5-second CLI timeout. A slower creation can still be in progress when the same-key retry arrives, a case the idempotency contract does not specify.

Every new block reported raw mode on the first poll, and each write appeared only in its intended block. Background blocks measured 80×24 cells before display. The displayed three-pane split reported 203×44, 203×44, and 100×91 cells with focus on the first pane. Bringing the app to the front remained unconfirmed in that run. In two background runs of the shipped issue-list preset, each of three panes received only its own typed claude input.

Rex stores its arrangement separately in `rexPlacement.arrangement` because cmux's workspace-per-item mode and workspace name lookup have no Rex equivalent. Sharing the key would require an implicit mapping. Named session reuse and a session per row are outside this feature.

After the response deadline, the app starts no new selection, activation, raw-mode probe, or command write, and each row the deadline kept from being sent reports a deadline failure. That includes a row whose oversized command was still waiting for raw mode: the wait ends at the deadline, which is reported in place of the raw-mode timeout. A creation whose answer was lost is not repeated after the deadline either: nothing would use the answer, and a first call that never reached Rex would then leave an empty session. A session can remain with blocks whose commands were never sent. When Rex reports success but the creation response is unreadable, the app leaves any created objects in place because the reply does not establish a safe cleanup target.

## Discovery leaves Rex stopped until a foreground request needs it

**Type:** decision
**Status:** active
**Evidence:** confirmed CLI error and focus behavior; foreground cold-start timing and first-window behavior remain unmeasured
**Source:** live Rex CLI and placement probes, 2026-12-08; [tab activation](tab-activation.md)
**Revisit when:** Rex offers a background startup path that preserves keyboard focus, or the CLI changes its exit and error streams

Every CLI call passes `--autostart=false`. The app removes the variables that pick a Rex server or target (`REX_SERVER`, `REX_SESSION`, `REX_BLOCK`, `REX_CLIENT`) and preserves local settings such as `REX_RUNTIME_DIR` that locate this Mac's Rex. Discovery and status checks need to observe an absent server without starting it, and a background request must preserve the user's keyboard focus. With no server the CLI exited 4 and wrote `Error: no Rex server is running at <path>, and autostart is disabled` to stderr. CLI errors are emitted on stderr. A background request without a connected local Mac app is refused before launch, even if a server is available. A foreground request can explicitly launch Rex and wait for the app client before creating the session. The cold-start timing and first-window behavior remain device checks.

The settings window distinguishes four cases because they call for different user actions: Rex is absent, the local Mac app client is unavailable, the client refused Remote Control, or the client is reachable. An available server alone leaves the second case unresolved. Remote Control refusal is an instruction for foreground placement only, since the background server operation never asks the client to select a session. Pull Tab leaves the setting under the user's control.

## Write preserves terminal bytes and requires an explicit target

**Type:** decision
**Status:** active
**Evidence:** confirmed by keyboard-byte and Claude input probes
**Source:** live Rex keyboard, block targeting, and Claude input probes, 2026-12-08
**Revisit when:** Rex changes keyboard encoding, paste framing, or the CLI's default session resolution

With kitty keyboard flag 1, `send-key` encoded Ctrl+U as `CSI 117;5u` instead of the byte Claude expects. The `paste` path wrapped text in bracketed-paste delimiters. Use the block's `write` method (`rex api list` shows `com.superlogical.terminal.write`) for command text, Claude input, and control bytes, carrying user text as UTF-8 JSON on stdin to avoid Foundation's argv and environment normalization. The write response counts bytes accepted by the queue. A zero-byte acknowledgement leaves the outcome unknown, so the user is asked to check the terminal first. The shared screen check establishes whether the body became visible before submission.

A block selector `-b` without `-s` resolves in the session of `REX_BLOCK`. An inherited terminal environment can therefore direct a lookup to the caller's session. Pass both session and block IDs, including for screen reads. The local server authenticates by peer UID. A process running as the same user is inside that trust boundary, and explicit routing addresses accidental target selection within it.

## Only the final physical rows can confirm input reflection

**Type:** constraint
**Status:** active
**Evidence:** confirmed by Rex format and blob probes
**Source:** live Rex scrollback and alternate-screen probes, 2026-12-08
**Revisit when:** Rex exposes a viewport-only read or changes format row boundaries or blob offsets

`format` includes scrollback, so finding an input in all returned text could count text outside the viewport. Without unwrapping, the output uses physical rows. Use the final `size.rows` rows. Claude's alternate screen returned the current screen as its content in the probe.

A large result can fail with `too_large` above 960 KiB. Request bounded text and use `blob_read` when the reply provides an ID. With 3,000 lines of scrollback and `max_bytes=2000`, the reply reported 14,310 total bytes and a blob ID. Reading from 300 bytes before the end reached `eof:true`. The probe did not cover an offset inside a multibyte character. If the viewport tail cannot be established, withhold CR rather than using an earlier match as evidence of reflection.
