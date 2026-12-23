# Options-page reordering

## Keep movement within the payload being edited

**Type:** decision
**Status:** active

Moving a Claude input between buttons would change two execution payloads in one gesture and would require a destination limit check. Moving it within one button keeps the operation local. Preset dragging was removed because a drop could ambiguously mean insertion or replacement. The panel presents replacement as an explicit action with the affected button visible.

## A valid index does not identify what was grabbed

**Type:** incident
**Status:** active
**Evidence:** confirmed with a disposable DOM harness
**Source:** PR #57, which measured the stale-index failure during the earlier options editor implementation.

A same-length replacement can leave a captured drag index in range while changing the item at that index. In the earlier editor, replacing three inputs during a drag moved a replacement row the user never picked up. A short-list test can miss this because the range guard rejects its stale index. Include a same-length case when changing drag ownership or redraw behavior.
