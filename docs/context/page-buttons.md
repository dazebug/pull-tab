# GitHub page buttons

## Default actions explain themselves in the same button shape

**Type:** decision
**Status:** active
**Evidence:** confirmed for DOM behavior in the extension tests. Reference screenshots and signed-out GitHub markup were inspected on 2026-12-23. Signed-in repository banner geometry remains unmeasured.
**Source:** `extension/page.css`, `extension/content.js`, `tests/failure-notice.test.js`
**Revisit when:** GitHub changes its header structure or the measured layout can no longer fit the can and readable actions at supported widths.

The shipped faces use words because an emoji gave first-time users no way to identify a command before running it. Detail, list and repository actions use one neutral shape because different shapes made the same action look like different controls. Previously saved faces remain literal because the user chose those strings and may recognize buttons by them on another device.

The can opens the matching options location for each button group. A request for a place keeps an editor that is already open there and otherwise puts the focus on its first button, even when a text field had it. The toolbar uses URL classification to choose an editing location, so it can open the editor even when GitHub has not drawn a header. The can’s name says which group it belongs to. Its tooltip sits outside the header because GitHub clips that row. The page stylesheet handles keyboard-only inset focus, hover, disabled appearance and forced colors. Runtime coordinates remain calculated from the anchor. A failure notice hangs under the button that was pressed. After a redraw, focus and a failure notice go to the button with the same name, description, command and stored Claude inputs, or to the can when there is none. List summaries keep their place above the list. The repository banner caps buttons at 160px to keep GitHub controls in place. The tooltip and keyboard focus tip show clipped names. Widening a focused button would move adjacent controls and an open note box. The command button's language follows its accessible name, so tooltip text in another language can be read using the name's language.

A group's redraw waits for its note box to close so the box keeps the command and inputs it showed when it opened. Redraws wait while any mouse button or the first touch is down anywhere on the page, because a group can reflow and move GitHub controls before the browser delivers the click. Closing a note box on pointerdown leaves focus to the browser because restoring focus to an offscreen caret can scroll the clicked link away.

Saved lists give no record of which button became which. Pairing by position attached drafts to other commands, following earlier saves brought back cleared drafts, and moving a draft when one fingerprint disappeared and another appeared could lose text held by an open box or an in-flight send. A note box fills the input only with the newest draft for its own button. Below an empty input it shows the newest draft whose command and inputs no longer match any button in the group, with its origin and an [Insert] button. Prefilling that draft could send it with a different command after a drop, a refused paste, or Undo, even with the text selected and labelled. Showing the draft keeps it recoverable and requires an explicit press to put it in the input. Once shown, the note stays the same until it is inserted or the box closes, so [Insert] always puts in the text the person saw.

**Rejected alternatives:** Retaining emoji defaults leaves commands ambiguous. Replacing saved faces changes a user's synced configuration. Publishing the can as a web-accessible resource would expose an asset to the page when both surfaces can share one SVG drawing checked against the source asset. Inserting before GitHub's copy control separates the branch from its own control and interleaves extension nodes with GitHub's header markup. The modern group appends after that markup.

When space runs out, the extension group and the PR ancestors that contain it shrink before GitHub's base link, list title or issue status. Center-aligned PR ancestors switch to baseline so a wrapped group leaves the branch sentence on the first line. The override uses important priority because GitHub's centering utility does, and teardown restores both the old value and priority when the override still owns them. The repository crumb uses its previously measured flex alignment because inline placement lowered the controls by about 12 px.

**Rejected alternative — grow GitHub's group.** It pushes the timestamp to the far edge.

**Rejected alternative — contain the extension group's inline size.** It collapses the group to the width of the branch link.

The count uses the same row reader as execution so the number beside a button describes the rows it will send. The controls and documentation call the optional input a note so the caret, input and validation messages name the same thing.
