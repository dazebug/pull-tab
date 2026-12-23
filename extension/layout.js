// Layout fixes needed when wedging buttons into the GitHub header, and where the note popover goes.
// This only touches DOM nodes and rectangles and knows nothing about the chrome APIs or the global
// document, so it is tested as pure functions (tests/layout.test.js). Its one global dependency,
// getComputedStyle, is passed in as an argument — node's test runner has no such global.

// PR header structure (measured): [button cell overflow:hidden] → [branch row] → [header meta row
// overflow:hidden].
// A flex item's default min-width:auto means "never shrink below the content", so the branch row
// grows by however much the buttons add, that row spills out of the header meta row, and the
// rightmost buttons get clipped away.
// The button cell clips too, so stopping there leaves the enclosing row free to overflow.
// Constrain the path to the clipping ancestor so the extension group can shrink or wrap while the
// GitHub sentence and branch links keep their space on the first line.
const UNCLIP_MAX_DEPTH = 6; // upper bound so a missing clipping ancestor doesn't spread this across the whole page

// Restore the former inline value and priority only if the page still has our override.
function overrideInlineStyles() {
  const restore = [];
  return {
    set(element, property, value, priority = '') {
      const { style } = element;
      const previous = style.getPropertyValue(property);
      const previousPriority = style.getPropertyPriority(property);
      style.setProperty(property, value, priority);
      const applied = style.getPropertyValue(property);
      restore.push(() => {
        if (style.getPropertyValue(property) === applied && style.getPropertyPriority(property) === priority) {
          style.setProperty(property, previous, previousPriority);
        }
      });
    },
    restore() { for (const undo of restore.reverse()) undo(); },
  };
}

function unclipButtonRow(buttonHost, styleOf) {
  const overrides = overrideInlineStyles();
  overrides.set(buttonHost, 'flex-wrap', 'wrap');
  for (let el = buttonHost, depth = 0; el && depth < UNCLIP_MAX_DEPTH; el = el.parentElement, depth++) {
    const style = styleOf(el);
    const parentStyle = el.parentElement && styleOf(el.parentElement);
    overrides.set(el, 'min-width', '0');
    // Shrink the side containing our controls before GitHub's adjacent branch links.
    if (parentStyle && ['flex', 'inline-flex'].includes(parentStyle.display) &&
        ['row', 'row-reverse'].includes(parentStyle.flexDirection)) {
      overrides.set(el, 'flex-shrink', '9999');
    }
    // A wrapped group must not center the surrounding sentence against both lines.
    // GitHub's flex-items-center utility is important, so the baseline override must be too.
    if (depth > 0 && ['flex', 'inline-flex'].includes(style.display) && style.alignItems === 'center') {
      overrides.set(el, 'align-items', 'baseline', 'important');
    }
    if (depth > 0 && style.overflowX !== 'visible') break;
  }
  return overrides.restore;
}

// The note popover opens from a caret inside those clipping rows, so it cannot live there: it hangs in
// <body>, positioned absolutely from the caret's viewport rectangle. Under the caret when the space
// below holds it, above when only the space above does, and on the roomier side when neither does —
// moved in from the edge then, so its top and bottom stay inside the viewport. It is never taller than
// the viewport either (`maxHeight`, applied as its max-height, the rest scrolling inside it), so the
// input and the send button can always be reached. Sideways it stays inside the viewport, and when it
// is wider than that its left edge stays visible. The result is page coordinates (viewport plus
// scroll), so the popover scrolls with the page.
const NOTE_POPOVER_GAP = 4; // between the caret and the popover
const NOTE_POPOVER_MARGIN = 8; // between the popover and the viewport edge

function notePopoverPosition({ anchor, size, viewport, scroll }) {
  const maxHeight = Math.max(0, viewport.height - 2 * NOTE_POPOVER_MARGIN);
  const spaceBelow = viewport.height - anchor.bottom - NOTE_POPOVER_GAP - NOTE_POPOVER_MARGIN;
  const spaceAbove = anchor.top - NOTE_POPOVER_GAP - NOTE_POPOVER_MARGIN;
  const below = size.height <= spaceBelow || spaceBelow >= spaceAbove;
  const wanted = below ? anchor.bottom + NOTE_POPOVER_GAP : anchor.top - NOTE_POPOVER_GAP - size.height;
  // A popover taller than the viewport lands on the top margin, and its max-height brings it inside
  const top = Math.max(NOTE_POPOVER_MARGIN, Math.min(wanted, viewport.height - NOTE_POPOVER_MARGIN - size.height));
  const left = Math.max(NOTE_POPOVER_MARGIN, Math.min(anchor.left, viewport.width - NOTE_POPOVER_MARGIN - size.width));
  return { placement: below ? 'below' : 'above', left: left + scroll.x, top: top + scroll.y, maxHeight };
}

function failureNoticePosition(anchor, width, viewportWidth, scrollX, scrollY, height, viewportHeight, above, reconsiderSide = false) {
  const below = anchor.bottom + 8;
  const upper = anchor.top - height - 8;
  const visibleHeight = top => Math.max(0, Math.min(top + height, viewportHeight) - Math.max(top, 0));
  if (above == null || (reconsiderSide && visibleHeight(above ? upper : below) < height / 2)) {
    above = below + height > viewportHeight && (upper >= 0 || visibleHeight(upper) > visibleHeight(below));
  }
  return {
    left: Math.max(8, Math.min(anchor.left - 4, viewportWidth - width - 8)) + scrollX,
    top: (above ? upper : below) + scrollY,
    above,
  };
}
