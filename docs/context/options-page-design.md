# Options page design

## Keep the example beside the controls

**Type:** decision
**Status:** active
**Evidence:** confirmed in Chrome against the approved options designs

People choose a button by where it appears on GitHub. An earlier design grouped buttons into separate lists by location and was rejected because users had to search through the lists. The fixed example lets them see that placement while they edit, independent of the repository that opened the options page. A floating editor covered the placement it was meant to explain. A separate preset drawer and draggable presets required another search for the right place or a drop on the right target. Keeping addition, editing and replacement in one adjacent panel gives a clicked place one destination and keeps the example visible.

The layout starts stacking at 1000 CSS pixels. Around that width the 428px editor, gap and page gutters leave roughly 500px for the example. Stacking preserves space for both the editor and the GitHub header at narrower widths or higher browser zoom. The layout was checked in Chrome at 1010, 1000, and 760 CSS pixels.

## Preserve native text editing

**Type:** decision
**Status:** active
**Evidence:** confirmed in Chrome with Korean composition and undo

The input DOM node carries the browser's composition, selection and undo history. Rebuilding it on settings notifications would interrupt these operations. The highlight layer only paints variable backgrounds, allowing the native textarea to own text, focus and accessibility. The two layers need the same font metrics and line-breaking rules, including the width remaining after any scrollbar.

A legacy Claude input may already contain line breaks. Loading or saving an unrelated edit keeps those bytes so changing a button label cannot silently change what it sends. Editing that row is the point at which its line breaks become spaces.

## Reveal validation at the point of correction

**Type:** decision
**Status:** active
**Evidence:** confirmed in Chrome by refusing Save for a field on a different tab

A validation message beside an invisible field leaves the user searching for the rejected value. Save refusal opens the relevant tab or exception row and focuses the value with its local explanation. Storage names and indexes are useful for locating problems in an import file. On the form the field itself supplies that context.

Descriptions are optional because a button's text already supplies its name. An older extension can read and run a button with an empty description, but its options page requires a description before it can save settings.

## Review choices survive automatic sync

**Type:** decision
**Status:** active

A migration checkbox chooses what a later Apply will do. It changes nothing that Save would write, so it does not affect the unsaved indicator. A background reload would silently discard that decision, so the choice still blocks automatic adoption. Opening the review alone carries no such intent. Loading the latest settings explicitly can clear the choices without a discard prompt when there are no settings edits.

## Keep presentation boundaries local to the page

**Type:** decision
**Status:** active

The page-level hidden rule fixes a cascade bug in which the load-failure panel stayed visible after a successful load because its flex rule won over the browser's hidden styling. Korean text keeps word boundaries so labels do not split between syllables. Applying the same rule to Japanese or Chinese leaves prose with fewer wrap opportunities.

The example uses fixed English GitHub scenery and GitHub color tokens. Extension-authored controls use the selected language and the app palette. This lets a theme or translation change in Pull Tab leave the GitHub example recognizable.

## Orange marks actions and locations that are current

**Type:** decision
**Status:** active

Orange identifies Save when the draft can be written and marks the edited button or the active +, alongside the orange product icon. A newer settings snapshot from another device blocks the write, so Save stays neutral until it can act on the current draft. Confirmation and migration review controls stay neutral because they resolve or stage a decision for Save.

## Status glyphs distinguish severity by shape

**Type:** decision
**Status:** active

A check, triangle, or cross remains distinct in grayscale, while a colored left edge gave every severity the same shape and was rejected. The glyph is hidden from assistive technology so the live region announces the message once.

## Discard reads the store

**Type:** decision
**Status:** active

Discard abandons the draft by reading the current settings. Writing the previous snapshot back would turn cancellation into a sync mutation that could erase settings written on another device.

## Views own confirmation

**Type:** decision
**Status:** active

Views project engine state so validation and pending writes have one authority. The view presenting an action owns its confirmation because it can name the affected target in context and restore focus, which an engine-owned browser confirm dialog would take away from the view.
