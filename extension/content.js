const contentLifetime = new AbortController();
const contentTimers = new Set();
function contentTimeout(run, delay) {
  const timer = setTimeout(() => {
    contentTimers.delete(timer);
    if (!contentLifetime.signal.aborted) return run();
  }, delay);
  contentTimers.add(timer);
  return timer;
}

function listenOnPage(target, type, listener, capture = false) {
  target.addEventListener(type, listener, { capture, signal: contentLifetime.signal });
}

// Send a single button's message (`buildButtonMessage`, defaults.js). sendMessage does not reject when
// the background returns {success:false}, so without inspecting the response a rejected command would
// still show up as success on the button.
//
// The index says which button; the fingerprint says what that button was going to run when it was
// drawn; the target says which page it was clicked on. The service worker reads storage again for
// the command and the page again for the branch, and refuses if either disagrees — so what runs is
// what was on screen, for the page it was on screen for.
//
// What the fingerprint deliberately leaves out is the face and the tooltip: they are display text
// and will be translated, so adjacent contexts that rendered through different catalogue
// generations would otherwise refuse a command neither of them changed (defaults.js).
//
// Both are comparison keys, never sources. The command still comes from storage, and the repository,
// number and branch still come from the tab and its DOM; these two only decide whether to refuse.
// Sending them as sources would let a message name its own repository. The one value a click adds is
// a note typed into a claude button's popover, and it can only become that run's last claude input:
// the worker judges it again and puts it after the stored inputs.
function sendExecutionMessage(message) {
  try {
    return chrome.runtime.sendMessage(message);
  } catch (error) {
    if (error.message === 'Extension context invalidated.') {
      throw { success: false, error: error.message, failure_code: 'extension_reloaded', command_not_sent: true };
    }
    throw error;
  }
}

async function sendButtonMessage(message) {
  const response = await sendExecutionMessage(message);
  if (response?.success !== true) {
    throw response?.success === false ? response : new Error('unknown error');
  }
}

// Send a list batch (`buildListBatchMessage`, defaults.js), whose selection is a comparison snapshot.
// The worker reads the current document again and builds every item from that read; this side never
// turns the snapshot's repo or number into a command source. A normal app-level failure is returned as
// structured data so the result view can show its overall and per-item verdicts without confusing it
// with transport failure.
async function sendListBatchMessage(message) {
  const response = await sendExecutionMessage(message);
  const outcome = interpretListBatchResponse(response);
  if (outcome.appSuccess === false && outcome.items.length === 0) throw response.batch;
  if (!outcome.transportSuccess || outcome.appSuccess === null) {
    const failure = outcome.transportSuccess ? response?.batch : response;
    throw { ...failure, success: false, error: failure?.error || outcome.error };
  }
  return outcome;
}

// Button configs per page type (BUTTON_KINDS in defaults.js is the single source of truth for the
// storage keys).
//
// Returns null when storage could not be read at all. Drawing the defaults there looked harmless
// and was not: the service worker does its own read when the button is clicked, so a page showing
// our presets would have run whatever the user actually had saved. Nothing is drawn instead, and the
// one-second poll retries — a read that fails now usually succeeds a moment later, and until it does
// the honest answer is that we do not know what this user's buttons are.
//
// A read that *succeeds* still falls back to the defaults for a value it cannot use (readStoredButtons):
// there both sides read the same storage and reach the same verdict, so what is drawn is what runs.
async function loadButtonConfigs(kind) {
  const { storageKey, defaults } = BUTTON_KINDS[kind];
  try {
    const data = await chrome.storage.sync.get([storageKey]);
    // Stored buttons are validated here too, not only on the options page: an entry another device
    // wrote as null would otherwise throw while drawing and take the whole button row with it
    return readStoredButtons(data[storageKey], defaults);
  } catch (error) {
    if (error.message === 'Extension context invalidated.') throw error;
    // **Latent, not diagnostic.** "Could not read your
    // buttons, will retry" is addressed to a *user*: it says what failed, whose it was, and what
    // happens next. It reaches only the console today, which is why it stays English, but the
    // boundary that decides that is **who a sentence is addressed to**, not where it is written.
    // "Everything in `console.*` is a diagnostic" was the broad version, and this is where it leaked.
    console.warn('Pull Tab: could not read your buttons, will retry —', error);
    return null;
  }
}

// GitHub list rows have changed their module class names over time. These are structural anchors:
// semantic rows first, the stable Primer Box-row token second, and no hashed class name.
const LIST_ROW_SELECTOR = '[role="row"], [role="listitem"], li, div[class~="Box-row"]';
const OWNED_LIST_CHECKBOX_CLASS = 'terminal-list-checkbox';
const LIST_ROW_ANCHOR_PATTERN = /^\/([^/]+)\/([^/]+)\/(pull|issues)\/(\d+)\/?$/;
const LIST_BUTTON_CLASS = 'terminal-list-btn';
const LIST_BUTTON_ROW_CLASS = 'terminal-list-btn-row';
const LIST_RESULT_BADGE_CLASS = 'terminal-list-result-badge';
const nativeListCheckboxVisibility = new WeakMap();
let listSelectionState = null;
const listRuns = new Map();

function listRowElementFor(anchor) {
  return anchor.closest(LIST_ROW_SELECTOR);
}

function checkboxAttributeText(control) {
  return [
    control.getAttribute('aria-label'),
    control.getAttribute('name'),
    control.getAttribute('id'),
    control.getAttribute('data-testid'),
    control.getAttribute('title'),
  ].filter(Boolean).join(' ').toLowerCase();
}

function isSelectAllCheckbox(control) {
  if (control.matches('[data-check-all], [data-select-all]')) return true;
  return /\b(?:select|check)\s+all\b|\ball\s+(?:issues|pull requests|items)\b/.test(checkboxAttributeText(control));
}

function nativeCheckboxesIn(row) {
  return [...row.querySelectorAll('input[type="checkbox"], [role="checkbox"]')]
    .filter(control => !control.classList.contains(OWNED_LIST_CHECKBOX_CLASS))
    .filter(control => !isSelectAllCheckbox(control));
}

function ownedCheckboxIn(row) {
  return row.querySelector(`.${OWNED_LIST_CHECKBOX_CLASS}`);
}

function listRowBelongsToTarget(href, expectedTarget) {
  if (!expectedTarget || typeof expectedTarget.owner !== 'string' || typeof expectedTarget.repo !== 'string') {
    return false;
  }
  let parsed;
  try {
    parsed = new URL(href, GITHUB_ORIGIN);
  } catch {
    return false;
  }
  if (parsed.origin !== GITHUB_ORIGIN) return false;
  const match = parsed.pathname.match(LIST_ROW_ANCHOR_PATTERN);
  return !!match && match[1] === expectedTarget.owner && match[2] === expectedTarget.repo;
}

// DOM reading is deliberately separate from parseListRowAnchor and the selection contracts in
// defaults.js. The pure functions stay testable without pretending a jsdom fixture proves which
// GitHub surface is live today.
function readListRows(root = document, expectedKind, expectedTarget = pageTargetOfUrl(location.href)) {
  const anchors = [];
  if (root.matches?.('a[href]')) anchors.push(root);
  if (root.querySelectorAll) anchors.push(...root.querySelectorAll('a[href]'));

  const rowsByKey = new Map();
  for (const anchor of anchors) {
    const href = anchor.getAttribute('href') ?? anchor.href;
    if (!listRowBelongsToTarget(href, expectedTarget)) continue;
    const parsed = parseListRowAnchor(href, anchor.textContent, expectedTarget);
    if (!parsed || (expectedKind && parsed.kind !== expectedKind)) continue;

    const element = listRowElementFor(anchor);
    if (!element) continue;
    const nativeCheckboxes = nativeCheckboxesIn(element);
    const candidate = {
      ...parsed,
      element,
      anchor,
      nativeCheckboxes,
      native: nativeCheckboxes.length > 0,
      ownedCheckbox: ownedCheckboxIn(element),
    };
    const current = rowsByKey.get(parsed.key);
    // A row can expose the same canonical link more than once. Prefer the occurrence that gives us
    // native coverage, then the one with the more useful title, while retaining one row per key.
    if (!current || (candidate.native && !current.native) || candidate.title.length > current.title.length) {
      rowsByKey.set(parsed.key, candidate);
    }
  }
  return [...rowsByKey.values()];
}

function readCheckboxChecked(control) {
  if (!control) return false;
  if ('checked' in control) return control.checked === true;
  return control.getAttribute('aria-checked') === 'true';
}

function setCheckboxChecked(control, checked) {
  if (!control) return;
  if ('checked' in control) {
    control.checked = checked;
  } else {
    control.setAttribute('aria-checked', String(checked));
  }
}

function listCheckboxForRow(row, mode) {
  if (mode === 'native') return row.nativeCheckboxes?.[0] || null;
  return row.ownedCheckbox || ownedCheckboxIn(row.element);
}

function rowsWithListChecks(rows, mode) {
  return rows.map(row => ({ ...row, checked: readCheckboxChecked(listCheckboxForRow(row, mode)) }));
}

function readListSelection(root = document, expectedKind) {
  const target = pageTargetOfUrl(location.href);
  const rows = readListRows(root, expectedKind, target);
  const mode = listCheckboxMode(rows);
  const selected = selectedListRows(rowsWithListChecks(rows, mode));
  return { rows, mode, selected, status: listSelectionStatus(selected) };
}

function readSelectedListRows(root = document, expectedKind) {
  return readListSelection(root, expectedKind).selected;
}

function rememberNativeListCheckbox(control) {
  if (!nativeListCheckboxVisibility.has(control)) {
    nativeListCheckboxVisibility.set(control, {
      hidden: control.hidden,
      ariaHidden: control.getAttribute('aria-hidden'),
    });
  }
  return nativeListCheckboxVisibility.get(control);
}

function setNativeListCheckboxVisible(control, visible) {
  if (!control) return;
  const original = rememberNativeListCheckbox(control);
  if (visible) {
    control.hidden = original.hidden;
    if (original.ariaHidden === null) control.removeAttribute('aria-hidden');
    else control.setAttribute('aria-hidden', original.ariaHidden);
  } else {
    control.hidden = true;
    control.setAttribute('aria-hidden', 'true');
  }
}

function restoreNativeListCheckboxes(rows) {
  for (const row of rows || []) {
    for (const control of row.nativeCheckboxes || []) setNativeListCheckboxVisible(control, true);
  }
}

function removeOwnedListCheckboxes(root = document) {
  const checkboxes = [];
  if (root.matches?.(`.${OWNED_LIST_CHECKBOX_CLASS}`)) checkboxes.push(root);
  if (root.querySelectorAll) checkboxes.push(...root.querySelectorAll(`.${OWNED_LIST_CHECKBOX_CLASS}`));
  for (const checkbox of checkboxes) checkbox.remove();
}

function sameListRows(previousRows, currentRows) {
  if (!Array.isArray(previousRows) || previousRows.length !== currentRows.length) return false;
  const previousByKey = new Map(previousRows.map(row => [row.key, row.element]));
  return currentRows.every(row => previousByKey.get(row.key) === row.element);
}

function createOwnedListCheckbox(row, checked) {
  const checkbox = document.createElement('input');
  checkbox.type = 'checkbox';
  checkbox.className = OWNED_LIST_CHECKBOX_CLASS;
  checkbox.checked = checked;
  checkbox.dataset.listRowKey = row.key;
  checkbox.title = row.title || row.number;
  checkbox.setAttribute('aria-label', row.title || row.number);
  checkbox.addEventListener('click', event => event.stopPropagation());

  const before = row.anchor === row.element.firstElementChild ? row.anchor : row.element.firstElementChild;
  row.element.insertBefore(checkbox, before || null);
  return checkbox;
}

function syncListSelectionControls(kind, rows, mode) {
  const previous = listSelectionState;
  const sameRows = previous?.kind === kind && sameListRows(previous.rows, rows);
  // The row can survive an inner redraw. Keep attached controls and replace only missing owned boxes.
  if (sameRows && previous.mode === mode) {
    for (const row of rows) {
      const control = listCheckboxForRow(row, mode);
      if (control?.isConnected && row.element.contains(control)) continue;
      if (mode === 'owned') row.ownedCheckbox = createOwnedListCheckbox(row, false);
    }
    listSelectionState = { kind, mode, rows };
    return;
  }

  const selectedKeys = sameRows
    ? attachedCheckedListRowKeys(previous.rows.map(row => ({
      ...row,
      selectionControl: listCheckboxForRow(row, previous.mode),
    })))
    : [];

  restoreNativeListCheckboxes(previous?.rows);
  restoreNativeListCheckboxes(rows);
  removeOwnedListCheckboxes();

  if (mode === 'owned') {
    for (const row of rows) {
      for (const control of row.nativeCheckboxes) setNativeListCheckboxVisible(control, false);
    }
    const carriedRows = carryListRowChecks(rows, handedSelection.length ? handedSelection : selectedKeys);
    handedSelection = [];
    for (const row of carriedRows) {
      const current = rows.find(candidate => candidate.key === row.key);
      current.ownedCheckbox = createOwnedListCheckbox(current, row.checked);
    }
  } else if (mode === 'native' && sameRows && previous.mode !== 'native') {
    for (const row of carryListRowChecks(rows, selectedKeys)) {
      const control = listCheckboxForRow(row, mode);
      if (control && row.checked !== readCheckboxChecked(control)) control.click();
    }
  }

  listSelectionState = { kind, mode, rows };
}

function clearListBatchResult(search, retain = false) {
  const run = listRuns.get(search);
  if (run?.summary) unwatchOutcome(run.summary);
  if (listRuns.get(search)?.copy && failureAnnouncement) failureAnnouncement.replaceChildren();
  if (retain) delete run.summary;
  else listRuns.delete(search);
  document.querySelectorAll(`.${LIST_RESULT_BADGE_CLASS}, .terminal-list-result-summary`)
    .forEach(node => node.remove());
}

function resetListSelectionState() {
  restoreNativeListCheckboxes(listSelectionState?.rows);
  removeOwnedListCheckboxes();
  listSelectionState = null;
}

function tryInsertListSelection(kind) {
  const expectedKind = kind === 'pr-list' ? 'pr' : 'issue';
  const target = pageTargetOfUrl(location.href);
  const rows = readListRows(document, expectedKind, target);
  if (rows.length === 0) {
    resetListSelectionState();
    paintListResults(rows);
    document.querySelectorAll(`.${LIST_BUTTON_ROW_CLASS}`).forEach(node => node.remove());
    return false;
  }

  syncListSelectionControls(kind, rows, listCheckboxMode(rows));
  paintListResults(rows);
  return true;
}

// The list header is not a stable class name: GitHub rebuilds those module classes. Find a control
// row by its layout and its position before the first canonical list row instead. This also keeps a
// button from landing in a row when the page happens to contain nested forms or navigation lists.
function listToolbarLooksLike(element) {
  if (!element || !element.querySelector) return false;
  const display = getComputedStyle(element).display;
  if (!['block', 'flex', 'grid', 'inline-block', 'inline-flex'].includes(display)) return false;
  return !!element.querySelector('button, input, select, [role="button"], [role="combobox"]');
}

function documentElementBefore(left, right) {
  return !!left && !!right && left !== right &&
    !!(left.compareDocumentPosition(right) & Node.DOCUMENT_POSITION_FOLLOWING);
}

function listToolbarAnchor(rows) {
  const firstRow = rows[0]?.element;
  if (!firstRow) return null;

  let child = firstRow;
  for (let depth = 0; depth < 8 && child.parentElement; depth += 1) {
    const parent = child.parentElement;
    const siblings = [...parent.children];
    const childIndex = siblings.indexOf(child);
    const previous = siblings.slice(0, childIndex).reverse().find(listToolbarLooksLike);
    if (previous) return previous;

    const toolbar = parent.matches?.('[role="toolbar"]') ? parent : parent.querySelector?.('[role="toolbar"]');
    if (toolbar && documentElementBefore(toolbar, firstRow) && listToolbarLooksLike(toolbar)) return toolbar;
    child = parent;
  }

  let preceding = null;
  for (const candidate of document.querySelectorAll('[role="toolbar"], form, nav')) {
    if (documentElementBefore(candidate, firstRow) && listToolbarLooksLike(candidate)) preceding = candidate;
  }
  return preceding;
}

// Where the list buttons mount — two GitHub list generations, two chosen spots. The new issue-list
// UI has a visible page-title h1 row ("All issues") with empty space beside the title, so the
// buttons go inline right after that h1. The legacy PR-list UI has no visible h1 (only a
// screen-reader one, which offsetWidth filters out) — there the buttons get a dedicated full-width
// row right above the filter/search block. Hashed module class names cannot be selectors, so both
// anchors are structural.
function listButtonMount(rows) {
  const firstRow = rows[0]?.element;
  if (!firstRow) return null;

  let heading = null;
  for (const h1 of document.querySelectorAll('h1')) {
    if (h1.offsetWidth > 1 && h1.offsetHeight > 1 && documentElementBefore(h1, firstRow)) heading = h1;
  }
  if (heading?.parentElement) {
    return { parent: heading.parentElement, before: heading.nextSibling, inline: true };
  }

  const toolbar = listToolbarAnchor(rows);
  if (toolbar?.parentElement) {
    return { parent: toolbar.parentElement, before: toolbar, inline: false };
  }
  return null;
}

const LIST_RESULT_LABELS = {
  success: () => tr('ext.list.result.opened'),
  error: () => tr('ext.list.result.failed'),
  warning: () => tr('ext.list.result.unconfirmed'),
};
const LIST_RESULT_COUNTS = {
  success: count => tr('ext.list.result.openedCount', count),
  error: count => tr('ext.list.result.failedCount', count),
  warning: count => tr('ext.list.result.unconfirmedCount', count),
};

function listResultCopy(copy) {
  const terminal = copy.terminal || failureControls.terminal();
  return {
    title: copy.title(...(copy.args ?? [copy.variable || terminal])),
    action: copy.action ? copy.action(terminal) : '',
  };
}

function listResultAnchor(row) {
  const number = `#${row.number}`;
  const qualified = `${row.key.split('/').slice(0, 2).join('/')}${number}`;
  const matches = [...row.element.querySelectorAll('*')].filter(element => {
    const text = element.textContent.trim();
    return text === number || text === qualified;
  });
  return matches.find(element => !matches.some(other => other !== element && element.contains(other))) || row.anchor;
}

function createListBatchResultBadge(result, showRowReason) {
  const badge = document.createElement('span');
  applyElementLanguage(badge);
  badge.className = LIST_RESULT_BADGE_CLASS;
  badge.dataset.listRowKey = result.key;
  const copy = result.success ? null : failurePresentation(result);
  const glyph = copy?.glyph ?? 'success';
  const label = LIST_RESULT_LABELS[glyph]();
  const explanation = copy ? listResultCopy(copy) : null;
  const lines = [label, explanation?.title, explanation?.action].filter(Boolean);
  const accessible = lines.map((line, index) => index < lines.length - 1
    ? line.replace(/[.。]$/, '') : line).join('. ');
  const tooltip = [...lines, rawFailureText(copy, result)].filter(Boolean).join('\n');
  badge.title = tooltip;
  badge.setAttribute('role', 'img');
  badge.setAttribute('aria-label', accessible);
  const icon = createFailureGlyph(glyph);
  badge.dataset.glyph = icon.dataset.glyph;
  const labelNode = document.createTextNode(label);
  if (showRowReason && glyph === 'error' && explanation?.title) {
    badge.dataset.reason = 'true';
    const marker = document.createElement('span');
    marker.className = 'terminal-result-marker';
    marker.append(icon, labelNode);
    const reason = document.createElement('span');
    reason.className = 'terminal-result-reason';
    reason.textContent = explanation.title;
    badge.append(marker, reason);
  } else {
    badge.append(icon, labelNode);
  }
  return badge;
}

function listSummaryAnchor(rows) {
  const heading = [...document.querySelectorAll('h1')].find(node => node.offsetWidth > 1 && node.offsetHeight > 1);
  const input = [...document.querySelectorAll('input[role="combobox"]')].find(node => node.offsetWidth > 1 && node.offsetHeight > 1);
  if (heading && input) {
    for (let child = input; child.parentElement; child = child.parentElement) {
      if (child.parentElement.contains(heading)) return child;
    }
  }
  return listToolbarAnchor(rows) || rows[0]?.element.closest('[role="list"], [role="table"], ul, ol, table') ||
    rows[0]?.element.parentElement || document.querySelector(`.${LIST_BUTTON_ROW_CLASS}`) || input || heading;
}

function listSummaryText(run) {
  const summary = listResultSummary(run.items, run.refusal, run.repaired);
  const headline = summary.counts && Object.keys(LIST_RESULT_COUNTS)
    .filter(glyph => summary.counts[glyph])
    .map(glyph => LIST_RESULT_COUNTS[glyph](summary.counts[glyph]))
    .reduce((left, right) => left ? tr('ext.list.result.joined', left, right) : right, '');
  const copy = summary.copy && listResultCopy(summary.copy);
  switch (summary.kind) {
    case 'opened': return { title: headline, glyph: 'success', opened: true };
    case 'refusal': return {
      ...copy, glyph: summary.copy.glyph, settings: summary.copy.settings,
      raw: rawFailureText(summary.copy, run.refusal),
    };
    case 'unknown': return { title: headline, action: copy.action, glyph: 'warning', showRowReason: true };
    case 'deadline': return { title: headline, action: tr('ext.list.result.deadlineSelected', summary.counts.error), glyph: 'error' };
    case 'shared': {
      const selection = run.repaired ? tr('ext.list.result.failedSelected', summary.counts.error)
        : summary.counts.success ? tr('ext.list.result.selectFailed') : '';
      return {
        title: headline, glyph: 'error', settings: summary.copy.settings,
        causeTitle: copy.title,
        action: selection && summary.copy.settings ? selection : [selection, copy.action].filter(Boolean).join(' '),
        cause: summary.cause,
      };
    }
    case 'multiple': return { title: headline, action: tr('ext.list.result.checkRows'), glyph: 'error', showRowReason: true };
  }
}

function createListSummary(run, copy) {
  const root = document.createElement('div');
  applyElementLanguage(root);
  root.className = 'terminal-list-result-summary';
  const heading = document.createElement('b');
  heading.textContent = copy.title;
  heading.className = 'terminal-list-summary-heading';
  const detail = document.createElement('span');
  detail.textContent = copy.action;
  detail.className = 'terminal-list-summary-detail';
  const close = document.createElement('button');
  close.type = 'button';
  close.textContent = '×';
  close.setAttribute('aria-label', failureControls.close());
  close.className = 'terminal-list-summary-close';
  onUserClick(close, () => clearListBatchResult(run.search));
  const content = document.createElement('div');
  content.className = 'terminal-list-summary-content';
  const line = document.createElement('div');
  line.className = 'terminal-list-summary-line';
  line.append(heading);
  if (copy.causeTitle) {
    const cause = document.createElement('span');
    cause.textContent = copy.causeTitle;
    line.append(cause);
  }
  line.append(detail);
  if (copy.settings) {
    const settings = createFailureSettingsButton(copy.cause || run.refusal);
    settings.className += ' terminal-list-summary-settings';
    line.append(settings);
  }
  content.append(line);
  appendRawFailure(content, copy.raw);
  const icon = createFailureGlyph(copy.glyph);
  icon.dataset.offset = 'true';
  root.append(icon, content, close);
  return root;
}

function pageURLIdentity(href) {
  const url = new URL(href);
  return url.pathname + url.search;
}

function currentListRun() {
  return listRuns.get(pageURLIdentity(location.href));
}

function paintListResults(rows) {
  const run = currentListRun();
  if (!run?.copy) return;
  const firstPaint = !Object.hasOwn(run, 'summary');
  const attachedKeys = new Set();
  for (const row of rows) {
    const result = run.byKey.get(row.key);
    const existing = row.element.querySelector(`.${LIST_RESULT_BADGE_CLASS}`);
    if (existing && existing.dataset.listRowKey !== row.key) existing.remove();
    if (!result) continue;
    let badge = existing;
    if (!badge?.isConnected || badge.dataset.listRowKey !== row.key) {
      badge = createListBatchResultBadge(result, run.copy.showRowReason);
      listResultAnchor(row).insertAdjacentElement('afterend', badge);
    }
    if (badge.isConnected) attachedKeys.add(row.key);
  }
  const allBadges = attachedKeys.size > 0 && attachedKeys.size === run.byKey.size;
  if ((!run.copy.opened || run.summary || (firstPaint && !allBadges)) && !run.summary?.isConnected) {
    const anchor = listSummaryAnchor(rows);
    if (anchor) {
      const summary = createListSummary(run, run.copy);
      anchor.before(summary);
      if (summary.isConnected) {
        run.summary = summary;
        if (unseenList(run)) watchOutcome(summary, () => { run.seen = true; });
      }
    }
  }
  if (firstPaint && (allBadges || run.summary?.isConnected)) {
    if (run.copy.glyph !== 'warning') run.seen = true;
    run.summary ??= null; // An all-opened run paints rows and speaks without a summary.
    announceFailure([run.copy.title, run.copy.causeTitle, run.copy.action]);
  }
}

const unseenList = run => run?.copy?.glyph === 'warning' && !run.seen;
const blocksListPress = run => run?.copy && !run.seen;

function installListResult(run, items, refusal, repaired) {
  Object.assign(run, { items, refusal, repaired, byKey: new Map(items.map(item => [item.key, item])) });
  run.copy = listSummaryText(run);
}

async function finishListRun(run, kind, selected, items, refusal) {
  if (listRuns.get(run.search) !== run) return;
  run.kind = kind;
  Object.assign(run, { items, refusal });
  const expectedKind = kind === 'pr-list' ? 'pr' : 'issue';
  const onSendingSearch = () => currentListRun() === run;
  const current = onSendingSearch() ? readListSelection(document, expectedKind) : null;
  const repair = current && listSelectionRepair(selected, current.selected, items);
  let repaired = false;
  if (repair) {
    for (const key of repair.opened) {
      if (current.mode === 'native') {
        if (!onSendingSearch()) break;
        const latest = readListSelection(document, expectedKind);
        const row = latest.rows.find(candidate => candidate.key === key);
        if (!row || latest.mode !== 'native') continue;
        const control = listCheckboxForRow(row, 'native');
        if (control?.isConnected && readCheckboxChecked(control)) control.click();
      } else {
        const row = current.rows.find(candidate => candidate.key === key);
        setCheckboxChecked(listCheckboxForRow(row, current.mode), false);
      }
    }
    if (current.mode === 'native') await new Promise(resolve => requestAnimationFrame(resolve));
    if (contentLifetime.signal.aborted) return;
    repaired = onSendingSearch() && sameListSelectionKeys(repair.remaining.map(key => ({ key })), readSelectedListRows(document, expectedKind));
  }
  installListResult(run, items, refusal, repaired);
  onUrlChange();
  if (onSendingSearch()) {
    paintListResults(readListSelection(document, expectedKind).rows);
    refreshListSelectionCount(kind);
  }
}

// The body tooltip names the selection refusal while its error marker is visible.
function listSelectionNoticeText(notice) {
  if (notice.messageKey === 'ext.list.batch.selection.tooMany') {
    return tr('ext.list.batch.selection.tooMany', notice.args[0], notice.args[1]);
  }
  return tr('ext.list.batch.selection.empty');
}

const listSelectionCounts = new WeakMap();

function refreshListSelectionCount(kind, group = findButtonGroup(kind), selected) {
  const status = listSelectionCounts.get(group);
  if (!status) return;
  const rowKind = kind === 'pr-list' ? 'pr' : 'issue';
  const count = (selected ?? readSelectedListRows(document, rowKind)).length;
  const text = count ? tr('ext.list.selectedCount', count) : '';
  if (status.textContent !== text) status.textContent = text;
}

function scheduleListSelectionCount(event) {
  if (!event.target?.matches?.('input[type="checkbox"], [role="checkbox"]')) return;
  const kind = pageTargetOfUrl(location.href)?.kind;
  if (kind !== 'pr-list' && kind !== 'issue-list') return;
  const href = location.href;
  // GitHub's select-all click can change other controls later in the same event.
  contentTimeout(() => {
    if (location.href === href) refreshListSelectionCount(kind);
  }, 0);
}

// Capture also sees the extension checkboxes, whose click does not bubble to the row.
listenOnPage(document, 'click', scheduleListSelectionCount, true);

const buttonRevisions = new Map();
const buttonDrawings = new WeakMap();
const commandViews = new WeakMap();


function buttonRevision(kind) {
  return buttonRevisions.get(kind) ?? 0;
}

function invalidateButtons(kind) {
  buttonRevisions.set(kind, buttonRevision(kind) + 1);
}

function onStorageChanged(changes, areaName) {
  if (contentLifetime.signal.aborted || areaName !== 'sync') return;
  const kinds = Object.keys(BUTTON_KINDS).filter(kind => Object.hasOwn(changes, BUTTON_KINDS[kind].storageKey));
  if (!kinds.length) return;
  for (const kind of kinds) invalidateButtons(kind);
  return tryInsertButton();
}
chrome.storage.onChanged.addListener(onStorageChanged);

function visibleButtonEntries(kind, buttons) {
  const entries = buttons.map((config, index) => ({ config, index }));
  return kind.endsWith('-list')
    ? entries.filter(({ config }) => buttonUsesAllowedVariables(kind, config))
    : entries;
}

function matchingButton(view, candidates) {
  const matches = candidates.filter(candidate => candidate.shown === view.shown
    && candidate.face === view.face && candidate.label === view.label);
  return matches.find(candidate => candidate.index === view.index) ?? matches[0];
}

function focusReplacement(view, caret, views) {
  const matching = matchingButton(view, views);
  const control = caret ? matching?.caret : matching?.body;
  (control && !control.disabled ? control : optionsCanAnchors.get(`options:${view.kind}`))?.focus();
}

function drawCommandButtons(group, entries, revision) {
  const kind = group.dataset.kind;
  const previous = buttonDrawings.get(group);
  const signature = JSON.stringify(entries.map(({ config, index }) =>
    [index, buttonFields(config)]));
  if (previous?.signature === signature) {
    previous.revision = revision;
    return;
  }

  const active = document.activeElement;
  const focused = previous?.views.find(view => view.body === active || view.caret === active);
  const views = [];
  for (const { config, index } of entries) {
    const node = createCommandButton(config, index, kind);
    views.push(commandViews.get(node));
    group.insertBefore(node, listSelectionCounts.get(group) ?? null);
  }
  const drawing = { revision, signature, views };
  buttonDrawings.set(group, drawing);
  if (!previous) return;
  for (const view of previous.views) {
    view.node.remove();
    drawnSplitButtons.delete(view);
  }
  if (focused) focusReplacement(focused, active === focused.caret, views);
}

let pointerPress;
let redrawDeferred = false;

function finishPointerPress(press) {
  // The browser delivers click after pointerup. Keep the original control in place for both.
  contentTimeout(() => {
    if (pointerPress !== press) return;
    pointerPress = undefined;
    flushPendingFailureNotice();
    if (!redrawDeferred) return;
    redrawDeferred = false;
    return tryInsertButton();
  }, 0);
}

listenOnPage(document, 'pointerdown', event => {
  for (const notice of waitingNotices.values()) notice.keyboard = false;
  if (!event.isPrimary) return;
  pointerPress = { pointerId: event.pointerId };
}, true);

for (const type of ['pointerup', 'pointercancel', 'pointermove']) {
  listenOnPage(document, type, event => {
    if (pointerPress && pointerPress.pointerId === event.pointerId
      && (type === 'pointercancel' || !event.buttons)) finishPointerPress(pointerPress);
  }, true);
}

listenOnPage(document, 'contextmenu', () => {
  if (pointerPress) finishPointerPress(pointerPress);
}, true);

function buttonRedrawBlocked(kind) {
  if (notePopover?.view.kind === kind) return true;
  if (!pointerPress) return false;
  redrawDeferred = true;
  return true;
}

async function refreshButtonGroup(kind, group, generation) {
  const revision = buttonRevision(kind);
  if (buttonDrawings.get(group)?.revision === revision || buttonRedrawBlocked(kind)) return true;
  const buttons = await loadButtonConfigs(kind);
  if (!buttons || pageChangedSince(generation) || revision !== buttonRevision(kind)
    || findButtonGroup(kind) !== group || buttonRedrawBlocked(kind)) return false;
  drawCommandButtons(group, visibleButtonEntries(kind, buttons), revision);
  return true;
}

async function tryInsertListButtons(kind, generation) {
  const existing = findButtonGroup(kind);
  if (existing) {
    refreshListSelectionCount(kind, existing);
    return refreshButtonGroup(kind, existing, generation);
  }

  const target = pageTargetOfUrl(location.href);
  const expectedKind = kind === 'pr-list' ? 'pr' : 'issue';
  const rows = readListRows(document, expectedKind, target);
  const mount = listButtonMount(rows);
  if (!mount) return false;

  const revision = buttonRevision(kind);
  const buttons = await loadButtonConfigs(kind);
  if (!buttons || revision !== buttonRevision(kind)) return false;
  // The rows and the mount above were read from a page that may be gone by now
  if (pageChangedSince(generation) || mount.parent.isConnected === false) return false;

  if (findButtonGroup(kind)) return true;

  const host = createButtonGroup(kind, visibleButtonEntries(kind, buttons));
  host.className += ` ${LIST_BUTTON_ROW_CLASS}${mount.inline ? ' terminal-list-inline' : ''}`;
  mount.parent.insertBefore(host, mount.before);
  return true;
}

// List actions send the rows selected at press time and report their verdicts on those rows.
const BUTTON_PLACEMENTS = {
  pr: ['execute_command', 'terminal-cmd-btn', 1500],
  issue: ['execute_issue_command', 'terminal-issue-btn', 1500],
  repo: ['execute_repo_command', 'terminal-open-btn', 2000],
  'pr-list': [LIST_BATCH_ACTION, LIST_BUTTON_CLASS, 2000],
  'issue-list': [LIST_BATCH_ACTION, LIST_BUTTON_CLASS, 2000],
};
const BUTTON_PHASE_GLYPHS = { busy: '⏳', done: '✅', error: '❌', unknown: '⚠️' };
const OPTIONS_CAN_LABELS = {
  pr: () => tr('ext.can.pr'),
  issue: () => tr('ext.can.issue'),
  repo: () => tr('ext.can.repo'),
  'pr-list': () => tr('ext.can.prList'),
  'issue-list': () => tr('ext.can.issueList'),
};

function findButtonGroup(kind) {
  return document.querySelector(`.terminal-button-group[data-kind="${kind}"]`);
}

const optionsCanAnchors = new Map();
const nameTip = { anchor: null, tip: null, requests: [] };

function hideNameTip() {
  nameTip.tip?.remove();
  nameTip.anchor = nameTip.tip = null;
}

function dismissNameTip() {
  nameTip.requests = [];
  hideNameTip();
}

function updateNameTip() {
  nameTip.requests = nameTip.requests.filter(request => request.anchor.isConnected);
  let anchor, name;
  for (const request of nameTip.requests) {
    name = request.readName();
    if (name) {
      anchor = request.anchor;
      break;
    }
  }
  if (!name) {
    hideNameTip();
    return;
  }
  if (nameTip.anchor === anchor && nameTip.tip.textContent === name) {
    positionNameTip(nameTip);
    return;
  }
  hideNameTip();
  const tip = document.createElement('span');
  if (anchor.lang) tip.lang = anchor.lang;
  tip.className = 'terminal-name-tip';
  tip.setAttribute('aria-hidden', 'true');
  tip.textContent = name;
  document.body.append(tip);
  Object.assign(nameTip, { anchor, tip });
  positionNameTip(nameTip);
}

function registerNameTip(anchor, readName, hoverName) {
  function request(reason, read) {
    nameTip.requests = nameTip.requests.filter(item => item.anchor !== anchor || item.reason !== reason);
    if (read) nameTip.requests.unshift({ anchor, reason, readName: read });
    updateNameTip();
  }
  anchor.addEventListener('focus', () => request('focus', readName));
  anchor.addEventListener('blur', () => request('focus'));
  if (hoverName) {
    anchor.addEventListener('mouseenter', () => request('hover', hoverName));
    anchor.addEventListener('mouseleave', () => request('hover'));
  }
}

function positionNameTip({ anchor, tip }) {
  const bounds = anchor.getBoundingClientRect();
  const { width, height } = tip.getBoundingClientRect();
  tip.style.left = `${Math.max(0, Math.min(bounds.left, document.documentElement.clientWidth - width))}px`;
  tip.style.top = `${height + 6 <= bounds.top ? bounds.top - height - 6 : bounds.bottom + 6}px`;
}

function createOptionsCan(kind) {
  const can = document.createElement('button');
  const canName = OPTIONS_CAN_LABELS[kind]();
  const identity = `options:${kind}`;
  can.type = 'button';
  can.className = 'terminal-options-can';
  applyElementLanguage(can);
  can.setAttribute('aria-label', canName);
  const icon = createCanIcon(document);
  icon.setAttribute('aria-hidden', 'true');
  can.append(icon);
  optionsCanAnchors.set(identity, can);
  registerNameTip(can, () => can.matches(':focus') ? canName : null, () => canName);
  onUserClick(can, async event => {
    dismissNameTip();
    closeNotePopover({ restoreFocus: false, showPending: false });
    dismissFailureNotice();
    const generation = pageGeneration;
    try {
      const result = await chrome.runtime.sendMessage({ action: 'open_options', kind });
      if (result?.success === true) return;
    } catch {
      // A reloaded extension can throw before a request reaches its worker.
    }
    if (!pageChangedSince(generation) && can.isConnected && optionsCanAnchors.get(identity) === can) {
      publishFailureNotice({ identity, failure: { failure_code: 'options_unavailable' }, keyboard: event.detail === 0 });
    }
  });
  return can;
}

function createButtonGroup(kind, buttons) {
  const group = document.createElement('span');
  group.className = 'terminal-button-group';
  group.dataset.kind = kind;
  group.setAttribute('role', 'group');
  group.setAttribute('aria-label', 'Pull Tab');
  group.append(createOptionsCan(kind));
  drawCommandButtons(group, buttons, buttonRevision(kind));
  if (kind === 'pr-list' || kind === 'issue-list') {
    const count = document.createElement('span');
    count.className = 'terminal-list-selection-count';
    applyElementLanguage(count);
    count.setAttribute('role', 'status');
    count.setAttribute('aria-live', 'polite');
    group.append(count);
    listSelectionCounts.set(group, count);
    refreshListSelectionCount(kind, group);
  }
  return group;
}

function createCommandButton(config, index, kind) {
  const [action, className, done] = BUTTON_PLACEMENTS[kind];
  const face = buttonFace(config);
  const button = document.createElement('button');
  button.type = 'button';
  button.className = `${className} terminal-command-button`;
  button.dataset.btnIndex = index;
  if (action === LIST_BATCH_ACTION) button.dataset.listKind = kind;
  const buttonName = isTextFace(face) ? face : config.label || face;
  button.setAttribute('aria-label', buttonName);
  if (BUTTON_KINDS[kind].presets.some(preset => [preset.name, preset.face, preset.description].includes(buttonName))) applyElementLanguage(button);

  const faceNode = document.createElement('span');
  faceNode.className = 'terminal-command-face';
  faceNode.textContent = face;
  registerNameTip(button, () =>
    button.matches(':focus-visible') && faceNode.scrollWidth > faceNode.clientWidth ? face : null);
  const phaseNode = document.createElement('span');
  phaseNode.className = 'terminal-command-phase';
  phaseNode.setAttribute('aria-hidden', 'true');
  button.append(faceNode, phaseNode);
  return splitButton(button, config, index, {
    action, kind, face, phaseNode, delays: { done, error: 2000, unknown: 2000 },
  });
}

// --- Split buttons: one run per button, and the note a claude button can carry ---
//
// A header button or a list batch button is its body and, when it starts claude with at most
// `MAX_CLAUDE_INPUTS` stored inputs (`buttonTakesClaudeNote`, defaults.js), a caret beside it that
// opens a one-line note for Claude. The body and caret stay together on one line.
// Every run goes through `runSplitButton`: the body's click, and
// the popover's send button and Enter. The run is held by the button's identity (defaults.js), not by
// the node that was pressed, so the same button drawn again while its request is in flight comes back
// busy. A pending list run also holds the other buttons in its repository and list kind.
//
// The popover lives in <body>, not in the header: the PR header's rows clip (layout.js). It is placed
// absolutely rather than as an HTML `popover` in the top layer, which needs Chrome 114 while the
// manifest supports Chrome 111. There is no shadow root: a key event from inside one reaches the
// page retargeted to its host, which is no longer an editable field to GitHub's shortcut handling,
// while our own input stays the target of its events — and the popover stops key events besides.
// The page stylesheet follows GitHub’s theme.
const SPLIT_BUTTON_CLASS = 'terminal-split-btn';
const NOTE_CARET_CLASS = 'terminal-note-caret';
const NOTE_POPOVER_CLASS = 'terminal-note-popover';
const SVG_NS = 'http://www.w3.org/2000/svg';

// The inputs a note follows: one popover is open at a time, so one id names their label
const NOTE_BEFORE_LABEL_ID = 'terminal-note-before-label';

const splitButtonRuns = createSplitButtonRuns();
// Every drawing of a split button, so a run can repaint the ones on screen; detached ones are dropped
// as they are met
const drawnSplitButtons = new Set();
// What a closed or failed popover leaves typed, by the identity of the page it was opened for, for the
// next time it opens
const noteDrafts = new Map();
let notePopover = null;

function earlierNote(drafts, view) {
  const drawn = buttonDrawings.get(findButtonGroup(view.kind))?.views ?? [view];
  return drafts.findLast(entry => !entry.sending && !drawn.some(candidate => candidate.shown === entry.shown));
}

function removeOfferedNote(popover) {
  const index = popover.drafts.indexOf(popover.offered);
  if (index !== -1) popover.drafts.splice(index, 1);
  popover.offered = undefined;
}

// A header or list button around its body. Returns the node to insert: the body, or the split button.
//
// A drawing holds no identity of its own. It names its kind, index and fingerprint, and the page is
// supplied when it matters (`drawingIdentityOn`, defaults.js): a run holds the page its message goes
// to, and a drawing is painted, and its caret and send button obey, the run of the page on screen now.
// GitHub can move to another page without anything removing the buttons drawn for the last one, and a
// button that held the page it was drawn on while sending the page on screen let a rebuilt button send
// the same request again (measured). The body's face, tooltip and availability come from the paint
// (`paintSplitButton`); a drawing keeps only what the paint works from, including the user's label.
function splitButton(body, config, index, { action, kind, face, phaseNode, delays }) {
  const list = action === LIST_BATCH_ACTION;
  const view = {
    action, kind, index, body, face, label: config.label, phaseNode, delays,
    caret: null, list,
    // From the one stored button at the one moment: the inputs its popover lists before a note are the
    // inputs its fingerprint names
    shown: buttonFingerprint(config), before: claudeInputsBeforeNote(config),
  };
  // onUserClick refuses anything the browser did not mark as a real click, before the body runs. The
  // page is read when the body is pressed, not when it was drawn: the page moves under a button. From
  // the full href rather than the pathname, so it goes through the same origin check the service worker
  // uses — one validator, one answer to "is this a page of ours".
  onUserClick(body, event => {
    const target = pageTargetOfUrl(location.href);
    return runSplitButton(view, { target, keyboard: event.detail === 0, bodyPress: true });
  });
  drawnSplitButtons.add(view);
  view.node = body;
  if (buttonTakesClaudeNote(config)) {
    view.caret = createNoteCaret(view);
    view.node = document.createElement('span');
    view.node.className = SPLIT_BUTTON_CLASS;
    view.node.append(body, view.caret);
  }
  commandViews.set(view.node, view);
  paintSplitButton(view);
  return view.node;
}

function listRunKey(target) {
  return JSON.stringify([target?.owner, target?.repo, target?.kind]);
}

function listRunPending(view, target = pageTargetOfUrl(location.href)) {
  if (!view.list) return false;
  const key = listRunKey(target);
  return [...listRuns.values()].some(run => run.pending && run.listKey === key);
}

function shownPhase(view, target = pageTargetOfUrl(location.href)) {
  const identity = drawingIdentityOn(view, target);
  const phase = splitButtonRuns.phaseOf(identity);
  if (view.list && phase !== 'busy' && currentListRun()?.token !== splitButtonRuns.tokenOf(identity)) return null;
  return phase;
}

// A drawing shows the run of the page on screen, whichever node it is and whichever page it was drawn
// for. The body stays off through the outcome marker as it always has; the caret is off only while the
// request is in flight.
function paintSplitButton(view) {
  const target = pageTargetOfUrl(location.href);
  const onScreen = drawingIdentityOn(view, target);
  const phase = shownPhase(view, target);
  if (view.phaseNode) {
    view.body.dataset.phase = phase || '';
    view.phaseNode.textContent = phase ? BUTTON_PHASE_GLYPHS[phase] : '';
  }
  view.body.title = splitButtonTooltip(view, phase && splitButtonRuns.reasonOf(onScreen));
  const unresolved = phase === 'error' || phase === 'unknown';
  view.body.disabled = listRunPending(view) || phase !== null && (view.list || !unresolved);
  if (unresolved && !view.list) view.body.setAttribute('aria-disabled', 'true');
  else view.body.removeAttribute('aria-disabled');
  if (view.caret) {
    view.caret.disabled = listRunPending(view) || phase === 'busy';
  }
}

// The user's own label, or — while the marker of a run refused before it sent is up — why it was refused.
// The only refusal a run keeps today is a list selection the batch cannot take.
function splitButtonTooltip(view, reason) {
  if (reason) return listSelectionNoticeText(reason);
  const { kind, face, label } = view;
  if (kind === 'repo' && isTextFace(face) && label && label !== face) return `${face}\n${label}`;
  return label || face;
}

// Every drawing on screen, and the open popover's send button, take up whatever the runs hold now
function repaintSplitButtons() {
  for (const view of drawnSplitButtons) {
    if (!view.body.isConnected) drawnSplitButtons.delete(view);
    else paintSplitButton(view);
  }
  if (notePopover) syncNoteSend(notePopover);
}

function revealListOutcome(view, target, keyboard) {
  if (!view.list) return false;
  const current = currentListRun();
  if (blocksListPress(current)) {
    paintListResults(readListSelection(document, view.kind === 'pr-list' ? 'pr' : 'issue').rows);
    current.summary?.scrollIntoView?.({ block: 'nearest' });
    return true;
  }
  const previous = [...listRuns.values()].find(run => unseenList(run) && run.listKey === listRunKey(target));
  if (!previous) return false;
  closeNotePopover({ restoreFocus: false, showPending: false });
  showFailureNotice(previous, unknownOutcome, keyboard, view.kind, view, () => { previous.seen = true; });
  return true;
}

// Every split button run starts here — the body's click with the page read when it was pressed, a note
// with the page its popover opened on — and it is held before the first await, under the identity of
// the page it sends for, so the body, the caret, the send button and Enter all stop at that run.
//
// The list selection is captured before the run starts. The worker checks it again before sending.
async function runSplitButton(view, { target, note, popover, typed, keyboard, bodyPress }) {
  if (contentLifetime.signal.aborted || listRunPending(view, target) || revealListOutcome(view, target, keyboard)) return;
  const href = location.href;
  const page = pageGeneration;
  let failed;

  const selected = view.list ? readSelectedListRows(document, view.kind === 'pr-list' ? 'pr' : 'issue') : undefined;
  const notice = view.list ? listBatchSelectionNotice(listSelectionStatus(selected)) : null;
  const run = splitButtonRun(view, target, note, selected);
  const waiting = pendingFailureFor(view, run.identity);
  if (bodyPress && shownPhase(view, target)) {
    revealUnknownOutcome(waiting, view, keyboard);
    return;
  }
  if (revealUnknownOutcome(waiting, view, keyboard) || refuseReloadedPress(view, keyboard, popover)) return;
  dismissFailureNotice();
  const token = splitButtonRuns.start(run.identity);
  if (token === null) return;
  if (waiting) waitingNotices.delete(run.identity);
  dismissNameTip();
  const announcePhase = message => announceButtonPhase(token, message, view.body);
  let batchRun;
  let settled = false;
  try {
    if (notePopover && notePopover !== popover) {
      closeNotePopover({ restoreFocus: false, showPending: false });
    }
    let batch;
    if (view.list) {
      onUrlChange();
      const search = pageURLIdentity(href);
      clearListBatchResult(search);
      batchRun = { search, token, kind: view.kind, listKey: listRunKey(target), pending: true };
      listRuns.set(search, batchRun);
      refreshListSelectionCount(view.kind, findButtonGroup(view.kind), selected);
    }
    let phase = 'done';
    let reason = null;
    if (notice) {
      phase = 'error';
      reason = notice;
      const refusal = {
        failure_code: notice.args.length ? 'selection_limit' : 'selection_empty',
        command_not_sent: true, selection_count: selected.length,
      };
      batch = { items: [], refusal };
    } else {
      if (popover) startNoteSend(popover, typed);
      repaintSplitButtons();
      if (view.phaseNode) announcePhase(tr('ext.button.phase.busy'));
      try {
        if (view.list) {
          const outcome = await sendListBatchMessage(run.message);
          if (contentLifetime.signal.aborted) return;
          const result = listBatchResultView(selected, outcome);
          const items = result.badges.length ? result.badges : selected.map(row => ({ key: row.key, success: false }));
          batch = { items };
          phase = items.some(item => item.success !== true && failurePresentation(item).glyph === 'error')
            ? 'error' : items.every(item => item.success === true) ? 'done' : 'unknown';
        } else {
          await sendButtonMessage(run.message);
        }
      } catch (failure) {
        if (contentLifetime.signal.aborted) return;
        console.error('command error:', failure);
        failed = failure?.success === false ? failure : { error: failure?.message ?? String(failure) };
        phase = failurePresentation(failed).glyph === 'warning' ? 'unknown' : 'error';
        if (view.list) {
          batch = { items: [], refusal: failed };
          failed = null;
        }
      }
    }
    if (contentLifetime.signal.aborted) return;
    const stale = (failed ?? batch?.refusal)?.failure_code === 'button_changed';
    let restoreNoteFocus = false;
    if (stale) {
      onUrlChange();
      if (page === pageGeneration && pageURLIdentity(href) === pageURLIdentity(location.href)) {
        invalidateButtons(view.kind);
        if (popover && notePopover === popover) {
          const focusInside = popover.root.contains(document.activeElement);
          restoreNoteFocus = keyboard && view.list && focusInside;
          await closeNotePopover({ restoreFocus: focusInside && !restoreNoteFocus });
        } else await tryInsertButton();
      }
    }
    if (contentLifetime.signal.aborted) return;
    if (batch) await finishListRun(batchRun, view.kind, selected, batch.items, batch.refusal);
    if (contentLifetime.signal.aborted) return;
    if (batchRun) batchRun.pending = false;
    if (stale || (batchRun && currentListRun() !== batchRun)) splitButtonRuns.clear(run.identity, token);
    else splitButtonRuns.finish(run.identity, token, phase, reason);
    repaintSplitButtons();
    onUrlChange();
    if (view.phaseNode && phase === 'done' && page === pageGeneration && !view.list) {
      announcePhase(tr('ext.button.phase.done'));
    } else if (phaseAnnouncementToken === token) announceButtonPhase(null, '');
    if (popover) settleNoteSend(popover, phase);
    if (restoreNoteFocus && page === pageGeneration && pageURLIdentity(href) === pageURLIdentity(location.href)
      && (!document.activeElement || document.activeElement === document.body || popover.root.contains(document.activeElement))) {
      focusReplacement(view, true, buttonDrawings.get(findButtonGroup(view.kind))?.views ?? []);
    }
    if (failed && popover && notePopover === popover) {
      showNoteFailure(popover, failed);
    } else if (failed && (isUnknown(failed) || pageURLIdentity(href) === pageURLIdentity(location.href) && page === pageGeneration)) {
      publishFailureNotice({ identity: run.identity, kind: view.kind, view, failure: failed, keyboard });
    }
    contentTimeout(() => {
      if (splitButtonRuns.clear(run.identity, token)) repaintSplitButtons();
      if (phaseAnnouncementToken === token) announceButtonPhase(null, '');
    }, view.delays[phase]);
    settled = true;
  } finally {
    if (!settled && !contentLifetime.signal.aborted) {
      if (batchRun) batchRun.pending = false;
      splitButtonRuns.clear(run.identity, token);
      if (phaseAnnouncementToken === token) announceButtonPhase(null, '');
      if (popover?.sending) settleNoteSend(popover, 'error');
      repaintSplitButtons();
    }
  }
}

function refuseReloadedPress(view, keyboard, popover) {
  if (chrome.runtime.id !== undefined) return false;
  const failure = { failure_code: 'extension_reloaded', command_not_sent: true };
  dismissFailureNotice();
  if (popover) {
    showNoteFailure(popover, failure);
  } else {
    closeNotePopover({ restoreFocus: false, showPending: false });
    publishFailureNotice({
      identity: drawingIdentityOn(view, pageTargetOfUrl(location.href)), kind: view.kind, view, failure, keyboard,
    });
  }
  return true;
}

function createNoteCaret(view) {
  const caret = document.createElement('button');
  caret.type = 'button';
  caret.className = NOTE_CARET_CLASS;
  applyElementLanguage(caret);
  caret.title = tr('ext.claudeNote.caret');
  caret.setAttribute('aria-label', tr('ext.claudeNote.caret'));
  caret.setAttribute('aria-haspopup', 'dialog');
  caret.setAttribute('aria-expanded', 'false');
  caret.appendChild(noteCaretIcon());
  onUserClick(caret, event => toggleNotePopover(view, event.detail === 0));
  return caret;
}

// ▾ in the caret's own colour: a triangle of our own, filled with currentColor
function noteCaretIcon() {
  const icon = document.createElementNS(SVG_NS, 'svg');
  icon.setAttribute('viewBox', '0 0 16 16');
  icon.setAttribute('width', '10');
  icon.setAttribute('height', '10');
  icon.setAttribute('aria-hidden', 'true');
  icon.setAttribute('focusable', 'false');
  icon.setAttribute('fill', 'currentColor');
  const path = document.createElementNS(SVG_NS, 'path');
  path.setAttribute('d', 'M3 6h10l-5 5z');
  icon.appendChild(path);
  return icon;
}

function toggleNotePopover(view, keyboard) {
  const target = pageTargetOfUrl(location.href);
  const identity = drawingIdentityOn(view, target);
  if (listRunPending(view) || splitButtonRuns.phaseOf(identity) === 'busy') return;
  const reopening = notePopover?.caret === view.caret;
  if (revealUnknownOutcome(pendingFailureFor(view, identity), view, keyboard) ||
      revealListOutcome(view, target, keyboard) || refuseReloadedPress(view, keyboard)) return;
  dismissFailureNotice();
  closeNotePopover({ showPending: reopening });
  if (!reopening) openNotePopover(view);
}

// The note for one button. The page it is for is read as it opens: the note goes with the page the
// person was looking at when they started writing it, and a page that moves on in the meantime is
// refused by the worker rather than sent to. Its draft is kept under that page's identity.
function openNotePopover(view) {
  const target = pageTargetOfUrl(location.href);
  const key = JSON.stringify([target?.kind ?? null, target?.owner ?? null, target?.repo ?? null, target?.number ?? null, view.kind, null]);
  if (!noteDrafts.has(key)) noteDrafts.set(key, []);
  const drafts = noteDrafts.get(key);
  const offered = drafts.findLast(entry => !entry.sending && entry.shown === view.shown);
  const root = document.createElement('div');
  applyElementLanguage(root);
  root.className = NOTE_POPOVER_CLASS;
  root.setAttribute('role', 'dialog');
  root.setAttribute('aria-label', tr('ext.claudeNote.caret'));
  const input = document.createElement('input');
  input.type = 'text';
  input.autocomplete = 'off';
  input.placeholder = tr('ext.claudeNote.placeholder');
  input.setAttribute('aria-label', tr('ext.claudeNote.input'));
  input.className = 'terminal-note-input';
  input.value = offered?.text ?? '';
  const send = document.createElement('button');
  send.type = 'button';
  send.textContent = tr('ext.claudeNote.send');
  send.className = 'terminal-note-send';
  const status = document.createElement('div');
  status.hidden = true;
  status.setAttribute('role', 'status');
  status.setAttribute('aria-live', 'polite');
  status.className = 'terminal-note-status';
  const row = document.createElement('div');
  row.className = 'terminal-note-row';
  row.append(input, send);
  // What claude gets before the note comes first, and only when there is any
  if (view.before.length) root.append(noteBeforeList(view.before));
  root.append(row, status);

  const popover = { view, caret: view.caret, target, drafts, offered, root, input, send, status, sending: false };
  // GitHub's shortcuts listen on the document; nothing typed in here is theirs
  for (const type of ['keydown', 'keyup', 'keypress']) root.addEventListener(type, event => event.stopPropagation());
  root.addEventListener('keydown', (event) => {
    if (event.key !== 'Escape' || event.repeat || event.isComposing) return;
    event.preventDefault();
    closeNotePopover();
  });
  // Enter sends only when a person pressed it — a fresh press, not the key's auto-repeat — and never
  // while it is ending an IME composition. A held key repeats its keydown, trusted like the first, and the
  // note and the focus stay after a failed send, so a repeat arriving after the answer would send the
  // same note again. A repeat still loses its default; it just sends nothing.
  input.addEventListener('keydown', (event) => {
    if (event.key !== 'Enter' || event.isComposing) return;
    event.preventDefault();
    if (event.repeat) return;
    if (isUserGesture(event)) submitNote(popover, true);
  });
  // Text a paste or a drop brings is judged as it arrives, from the original the event carries, before
  // the input changes it
  input.addEventListener('paste', event => refuseControlCharacterInsert(popover, event, event.clipboardData?.getData('text/plain')));
  input.addEventListener('drop', event => refuseControlCharacterInsert(popover, event, event.dataTransfer?.getData('text/plain')));
  input.addEventListener('input', () => {
    showNoteStatus(popover, '', false);
    syncNoteSend(popover);
  });
  onUserClick(send, event => submitNote(popover, event.detail === 0));
  popover.onPointerDown = (event) => {
    if (!root.contains(event.target) && !popover.caret.contains(event.target)) closeNotePopover({ restoreFocus: false });
  };
  popover.onResize = () => placeNotePopover(popover);
  // Anything that changes the popover's size — a status line shown or hidden, the send button's ⏳ —
  // places it again, rather than each such place remembering to
  popover.onSizeChange = new ResizeObserver(() => placeNotePopover(popover));
  listenOnPage(document, 'pointerdown', popover.onPointerDown, true);
  listenOnPage(window, 'resize', popover.onResize);

  document.body.appendChild(root);
  popover.onSizeChange.observe(root);
  notePopover = popover;
  view.caret.setAttribute('aria-expanded', 'true');
  syncNoteSend(popover);
  placeNotePopover(popover);
  input.focus();
}

function createEarlierNote(popover, entry) {
  if (!entry) return;
  const row = document.createElement('div');
  row.className = 'terminal-note-earlier';
  const label = document.createElement('span');
  label.id = 'terminal-note-earlier-label';
  label.textContent = tr('ext.claudeNote.fromEarlierButton');
  const text = document.createElement('span');
  text.id = 'terminal-note-earlier-text';
  text.lang = '';
  text.textContent = entry.text;
  const insert = document.createElement('button');
  insert.type = 'button';
  insert.textContent = tr('ext.claudeNote.insertEarlier');
  const description = `${label.id} ${text.id}`;
  insert.setAttribute('aria-describedby', description);
  row.append(label, text, insert);
  popover.root.insertBefore(row, popover.status);
  onUserClick(insert, () => {
    if (row.hidden || popover.input.value || popover.sending) return;
    row.remove();
    popover.earlier = undefined;
    removeOfferedNote(popover);
    entry.shown = popover.view.shown;
    popover.offered = entry;
    popover.input.value = entry.text;
    showNoteStatus(popover, '', false);
    syncNoteSend(popover);
    popover.input.focus();
    popover.input.setSelectionRange(entry.text.length, entry.text.length);
  });
  return { row, description };
}

// The stored claude inputs a note follows (`claudeInputsBeforeNote`, defaults.js), under a label that
// names them: an ordered list, because the order is the order they are sent in. They are the user's
// strings, shown as stored, so each is written as text and never as markup — something to read and
// copy, not a field to focus or edit.
function noteBeforeList(inputs) {
  const box = document.createElement('div');
  box.className = 'terminal-note-before';
  const label = document.createElement('div');
  label.id = NOTE_BEFORE_LABEL_ID;
  label.textContent = tr('ext.claudeNote.before');
  label.className = 'terminal-note-before-label';
  const list = document.createElement('ol');
  list.setAttribute('aria-labelledby', NOTE_BEFORE_LABEL_ID);
  list.className = 'terminal-note-before-list';
  list.lang = '';
  for (const input of inputs) {
    const item = document.createElement('li');
    item.textContent = input;
    list.appendChild(item);
  }
  box.append(label, list);
  return box;
}

// Placed from the measured size and capped at the viewport's height (layout.js), so the input and the
// send button stay reachable, scrolling inside the popover when the viewport is shorter than it
function placeNotePopover(popover) {
  const box = popover.root.getBoundingClientRect();
  const { left, top, maxHeight } = notePopoverPosition({
    anchor: (popover.caret.parentElement ?? popover.caret).getBoundingClientRect(),
    size: { width: box.width, height: box.height },
    viewport: { width: document.documentElement.clientWidth, height: document.documentElement.clientHeight },
    scroll: { x: window.scrollX, y: window.scrollY },
  });
  popover.root.style.maxHeight = `${maxHeight}px`;
  popover.root.style.left = `${left}px`;
  popover.root.style.top = `${top}px`;
}

// A paste or a drop brings text in before a verdict can see the value, and a single-line input changes
// the line breaks in it — to spaces, or to nothing. The events carry the original: the clipboard's plain
// text on `paste`, the drag's on `drop`. That original is judged by the verdict's own control-character
// rule; text it refuses is not let in and the refusal is shown, and anything else is left to the
// browser. Measured with synthetic events: a paste of `one` CRLF `two` came back `defaultPrevented`
// with the refusal on the status line, and a single-line paste was not prevented — a synthetic paste
// inserts no text, so what the browser then puts in was not observed. A script can insert text without
// either event: `execCommand('insertText')` with `x` LF `y` left `x y` in the input and ran no
// `beforeinput` listener (measured, in a background tab). That is script territory, like any other
// write to the page's DOM: the note is judged again when it is sent, and by the worker after that.
function refuseControlCharacterInsert(popover, event, original) {
  if (typeof original !== 'string' || !claudeNoteHasControlCharacter(original)) return;
  event.preventDefault();
  showNoteStatus(popover, noteRefusalText(claudeNoteRefusalNotice('control-character')), true);
}

// A note is read here, once, and judged by the one verdict (defaults.js) before anything is sent: a
// refusal is shown in this page's language and nothing leaves. What goes out is the verdict's note.
function submitNote(popover, keyboard) {
  const typed = popover.input.value;
  const verdict = claudeNoteVerdict(typed);
  if (!verdict.valid) {
    if (refuseReloadedPress(popover.view, keyboard, popover)) return;
    dismissFailureNotice();

    showNoteStatus(popover, noteRefusalText(claudeNoteRefusalNotice(verdict.error)), true);
    return;
  }
  return runSplitButton(popover.view, { target: popover.target, note: verdict.note, popover, typed, keyboard });
}

// A refused note's message in this page's language, by the message ids `claudeNoteRefusalNotice`
// (defaults.js) names. Each lookup is written out, so the catalogue audit sees every message drawn
// here; an id without one reads as the failure that names no cause.
const NOTE_REFUSAL_TEXT = {
  'ext.claudeNote.refused.notString': () => tr('ext.claudeNote.refused.notString'),
  'ext.claudeNote.refused.empty': () => tr('ext.claudeNote.refused.empty'),
  'ext.claudeNote.refused.unpairedSurrogate': () => tr('ext.claudeNote.refused.unpairedSurrogate'),
  'ext.claudeNote.refused.controlCharacter': () => tr('ext.claudeNote.refused.controlCharacter'),
  'ext.claudeNote.refused.leadingCharacter': () => tr('ext.claudeNote.refused.leadingCharacter'),
  'ext.claudeNote.refused.braces': () => tr('ext.claudeNote.refused.braces'),
  'ext.claudeNote.refused.tooLong': limit => tr('ext.claudeNote.refused.tooLong', limit),
};

function noteRefusalText(notice) {
  const text = notice && Object.hasOwn(NOTE_REFUSAL_TEXT, notice.messageKey) ? NOTE_REFUSAL_TEXT[notice.messageKey] : null;
  return text ? text(...notice.args) : tr('ext.claudeNote.failed');
}

function showNoteFailure(popover, failure) {
  showNoteStatus(popover, '', true);
  if (isUnknown(failure)) {
    const identity = drawingIdentityOn(popover.view, popover.target);
    queueFailureNotice({ identity, kind: popover.view.kind, view: popover.view, failure });
    watchOutcome(popover.status, () => forgetSeenNotice(identity, failure));
  }
  popover.status.hidden = false;
  const { announcement } = renderFailure(popover.status, failure, { inline: true });
  announceFailure(announcement);
  popover.failureAnnouncement = failureAnnouncement.children[0];
}

function clearNoteAnnouncement(popover) {
  if (popover.failureAnnouncement && popover.failureAnnouncement === failureAnnouncement.children[0]) {
    failureAnnouncement.replaceChildren();
  }
  popover.failureAnnouncement = undefined;
}

function showNoteStatus(popover, message, problem) {
  unwatchOutcome(popover.status);
  clearNoteAnnouncement(popover);
  popover.status.textContent = message;
  popover.status.hidden = !message;
  popover.status.dataset.problem = String(problem);
}

// The send button is off while the box is empty, while this button has a run in flight, and while
// this popover's own note is on its way
function syncNoteSend(popover) {
  const empty = !popover.sending && popover.input.value === '';
  const off = popover.sending || listRunPending(popover.view) || empty
    || splitButtonRuns.phaseOf(drawingIdentityOn(popover.view, pageTargetOfUrl(location.href))) === 'busy';
  popover.send.disabled = off;
  if (empty) popover.earlier ??= createEarlierNote(popover, earlierNote(popover.drafts, popover.view));
  if (popover.earlier) popover.earlier.row.hidden = !empty;
  if (popover.earlier && !popover.earlier.row.hidden) {
    popover.input.setAttribute('aria-describedby', popover.earlier.description);
  } else popover.input.removeAttribute('aria-describedby');
}

function startNoteSend(popover, typed) {
  if (popover.offered?.text !== typed) {
    removeOfferedNote(popover);
    popover.offered = { shown: popover.view.shown, text: typed };
    popover.drafts.push(popover.offered);
  }
  popover.offered.sending = true;
  popover.sending = true;
  popover.input.readOnly = true;
  if (document.activeElement === popover.send) popover.input.focus();
  popover.send.textContent = '⏳';
  showNoteStatus(popover, '', false);
  syncNoteSend(popover);
}

// A list note closes so the summary is visible. Only success clears the draft.
// Detail failures leave the original popover open for the inline notice.
function settleNoteSend(popover, phase) {
  if (notePopover === popover && (popover.view.list || phase === 'done')) closeNotePopover();
  if (popover.sending) {
    if (phase === 'done') removeOfferedNote(popover);
    else popover.offered.sending = false;
    popover.sending = false;
  }
  if (notePopover === popover) {
    popover.input.readOnly = false;
    popover.send.textContent = failureControls.send();
  }
  if (notePopover && notePopover.drafts === popover.drafts) syncNoteSend(notePopover);
}

function closeNotePopover({ restoreFocus = true, showPending = true } = {}) {
  const popover = notePopover;
  if (!popover) return;
  notePopover = null;
  clearNoteAnnouncement(popover);
  if (!popover.sending && popover.input.value !== (popover.offered?.text ?? '')) {
    removeOfferedNote(popover);
    if (popover.input.value) popover.drafts.push({ shown: popover.view.shown, text: popover.input.value });
  }
  unwatchOutcome(popover.status);
  popover.onSizeChange.disconnect();
  popover.root.remove();
  document.removeEventListener('pointerdown', popover.onPointerDown, true);
  window.removeEventListener('resize', popover.onResize);
  popover.caret.setAttribute('aria-expanded', 'false');
  if (restoreFocus && popover.caret.isConnected && !popover.caret.disabled) popover.caret.focus();
  if (showPending) flushPendingFailureNotice();
  const group = findButtonGroup(popover.view.kind);
  if (group && sameTarget(popover.target, pageTargetOfUrl(location.href))
    && buttonDrawings.get(group)?.revision !== buttonRevision(popover.view.kind)) return tryInsertButton();
}

// Drawings GitHub took away with a rebuilt header, or that a page change removed, are dropped — and a
// popover whose caret went with them has nothing to hang from or return focus to. Safe at the start
// of an insert pass: every insert creates and inserts its buttons in one synchronous stretch, so no
// drawing is ever waiting, created but not yet inserted, across an await.
function forgetDetachedSplitButtons() {
  for (const view of drawnSplitButtons) {
    if (!view.body.isConnected) drawnSplitButtons.delete(view);
  }
  if (notePopover && !notePopover.caret.isConnected) closeNotePopover({ restoreFocus: false });
}

// Inside a breadcrumb item of the new GitHub header (an li with display:block), leaving the button
// to the inline flow drops it about 12px below the baseline. Making the item a flex container puts
// it on the same line (cross-axis centered) as the repository name and the dropdown. Moving it
// outside the item (as a sibling of the ol) makes a new breadcrumb "/" separator appear in front of
// the button, so keeping it inside is the right call.
function attachToRepoCrumb(anchor, group) {
  const crumb = anchor.closest('li');
  if (!crumb) {
    anchor.insertAdjacentElement('afterend', group);
    return null;
  }
  const overrides = overrideInlineStyles();
  overrides.set(crumb, 'display', 'flex');
  overrides.set(crumb, 'align-items', 'center');
  crumb.append(group);
  return overrides.restore;
}

let restorePRHeaderLayout = null;
let restoreRepoCrumbLayout = null;

function configuredGroup(kind, buttons) {
  return createButtonGroup(kind, buttons.map((config, index) => ({ config, index })));
}

async function tryInsertPRButtons(generation) {
  const existing = findButtonGroup('pr');
  if (existing) return refreshButtonGroup('pr', existing, generation);
  const [, head] = [...document.querySelectorAll(PR_BRANCH_LINK_SELECTOR)].filter(link => {
    const rect = link.getBoundingClientRect();
    return rect.width > 0 && rect.height > 0;
  });
  if (!head) return false;
  const revision = buttonRevision('pr');
  const buttons = await loadButtonConfigs('pr');
  if (!buttons || pageChangedSince(generation) || !head.isConnected || revision !== buttonRevision('pr')) return false;
  if (findButtonGroup('pr')) return true;

  restorePRHeaderLayout?.();
  const headRef = head.closest('.head-ref');
  const group = configuredGroup('pr', buttons);
  if (headRef) {
    const next = headRef.nextElementSibling;
    const copy = next?.matches?.('clipboard-copy') || next?.querySelector('clipboard-copy');
    (copy ? next : headRef).insertAdjacentElement('afterend', group);
    restorePRHeaderLayout = unclipButtonRow(headRef.parentElement, getComputedStyle);
  } else {
    head.parentElement.append(group);
    restorePRHeaderLayout = unclipButtonRow(head.parentElement, getComputedStyle);
  }
  return true;
}

// A long issue title can wrap independently of the controls beside the status badge.
async function tryInsertIssueButtons(generation) {
  const existing = findButtonGroup('issue');
  if (existing) return refreshButtonGroup('issue', existing, generation);
  const state = document.querySelector('[data-testid="header-state"]');
  if (!state) return false;
  const revision = buttonRevision('issue');
  const buttons = await loadButtonConfigs('issue');
  if (!buttons || pageChangedSince(generation) || !state.isConnected || revision !== buttonRevision('issue')) return false;
  if (findButtonGroup('issue')) return true;
  state.insertAdjacentElement('afterend', configuredGroup('issue', buttons));
  return true;
}

async function tryInsertRepoButtons(target, generation) {
  const existing = findButtonGroup('repo');
  if (existing) return refreshButtonGroup('repo', existing, generation);
  const { banner, crumb } = repoCrumbSelectors(target.owner, target.repo);
  const header = document.querySelector(banner);
  const anchor = header && crumb.map(selector => header.querySelector(selector)).find(Boolean);
  if (!anchor) return false;
  const revision = buttonRevision('repo');
  const buttons = await loadButtonConfigs('repo');
  if (!buttons || pageChangedSince(generation) || !anchor.isConnected || revision !== buttonRevision('repo')) return false;
  if (findButtonGroup('repo')) return true;
  restoreRepoCrumbLayout?.();
  restoreRepoCrumbLayout = attachToRepoCrumb(anchor, configuredGroup('repo', buttons));
  return true;
}

// Insert the buttons according to the page type.
//
// The same reading the click and the service worker use, so a page we would refuse to run anything
// on is a page we do not draw a button on either — a button that can only fail is worse than none.
//
// Every pass first asks whether the page moved (`onUrlChange`, a no-op when it has not). The history
// wrappers below see only moves made from this script's side; GitHub's own navigation goes past them.
// A move made through a `pushState` they did not wrap left the previous PR's buttons on the next PR
// (measured), and an open popover with them, its caret being one of them (read from the code). The
// poll, the observer and GitHub's navigation events all run this pass, so such a move reaches the one
// place that clears the old page at the next insert pass. The poll asks for one about every second, and
// in a foreground tab that is roughly when it comes; it is an interval, not a deadline.
//
// The pass then holds the generation of the page it started on, and after every await it asks again
// (`pageChangedSince`) before it reads or draws anything more: what it read before the await belongs to
// that page. A pass that waited through a move and drew when it resumed put the old page's buttons on
// the new one, and the pass started on the new page found buttons there and drew nothing — reproduced by
// running this script in a DOM harness with the storage read held; the window is one storage read wide.
async function tryInsertButton() {
  if (insertionInvalidated || contentLifetime.signal.aborted || chrome.runtime?.id === undefined) return false;
  document.documentElement.dataset.pullTabHandover ??= '';
  try {
    return await insertButtons();
  } catch (error) {
    if (error.message !== 'Extension context invalidated.') throw error;
    insertionInvalidated = true;
    return false;
  }
}

let insertionInvalidated = false;

async function insertButtons() {
  onUrlChange();
  const generation = pageGeneration;
  if (failureAnnouncement.parentNode !== document.body) document.body.append(failureAnnouncement);
  if (phaseAnnouncement.parentNode !== document.body) document.body.append(phaseAnnouncement);
  forgetDetachedSplitButtons();
  if (nameTip.anchor && !nameTip.anchor.isConnected) updateNameTip();
  for (const [identity, can] of optionsCanAnchors) if (!can.isConnected) optionsCanAnchors.delete(identity);
  const target = pageTargetOfUrl(location.href);
  if (!target) return false;

  let result = false;

  // Repository, PR, and issue pages all get the repository buttons in the header
  result = await tryInsertRepoButtons(target, generation) || result;
  // `target` was read before that await, and chooses what is drawn next
  if (pageChangedSince(generation)) return result;

  // PR and issue pages also get their own custom command buttons (configured separately)
  if (target.kind === 'pr') {
    result = await tryInsertPRButtons(generation) || result;
  } else if (target.kind === 'issue') {
    result = await tryInsertIssueButtons(generation) || result;
  } else if (target.kind === 'pr-list' || target.kind === 'issue-list') {
    result = tryInsertListSelection(target.kind) || result;
    result = await tryInsertListButtons(target.kind, generation) || result;
  }

  if (!pageChangedSince(generation)) {
    placeFailureNotice({ discardMissing: true });
    flushPendingFailureNotice(true);
  }
  return result;
}

// The page the buttons on screen were drawn for, as `onUrlChange` last saw it
let lastUrl = location.href;
let lastTarget = pageTargetOfUrl(location.href);
// Moved on by every removal, so an insert pass can tell that the page it started on is gone. Not
// the list run identity, which is independent of row redraws.
let pageGeneration = 0;

// Our buttons belong to the page they were drawn on. GitHub navigates without a reload, and the
// insert functions bail out as soon as they see a button already there — so buttons drawn for PR #1
// could survive onto PR #2, where their position and the header around them mean something else.
// Removing them makes the next insert redraw for the page that is actually showing. A note popover
// belongs to its button's page too, and goes with it; its draft stays, under the page it was opened for.
// The page generation moves on first, so a pass that read the old page and is still waiting draws
// nothing when it resumes.
function removeInsertedButtons() {
  pageGeneration += 1;
  closeNotePopover({ restoreFocus: false });
  hideNameTip();
  optionsCanAnchors.clear();
  announceButtonPhase(null, '');
  document.querySelectorAll('.terminal-button-group').forEach(node => node.remove());
  restorePRHeaderLayout?.();
  restorePRHeaderLayout = null;
  restoreRepoCrumbLayout?.();
  restoreRepoCrumbLayout = null;
  resetListSelectionState();
}

// Reached from the history wrappers and `popstate`, and from every insert pass for the moves those miss.
// A no-op while the URL has not moved, so being asked often costs nothing.
function onUrlChange() {
  if (location.href === lastUrl) return;
  dismissNameTip();
  if (pageURLIdentity(lastUrl) !== pageURLIdentity(location.href)) {
    closeNotePopover({ restoreFocus: false, showPending: false });
    const departing = pageURLIdentity(lastUrl);
    const departedRun = listRuns.get(departing);
    if (departedRun?.summary !== undefined) clearListBatchResult(departing, unseenList(departedRun));
    dismissFailureNotice();
    for (const [identity, notice] of waitingNotices) if (!isUnknown(notice.failure)) waitingNotices.delete(identity);
  }
  lastUrl = location.href;

  const target = pageTargetOfUrl(location.href);
  // Only when the *target* changed. Reclassification makes moving between the two lists change the
  // target and redraw the buttons; query-only pagination or filtering within one list keeps it stable.
  if (!sameTarget(target, lastTarget)) removeInsertedButtons();
  lastTarget = target;
  if (target?.kind === 'pr-list' || target?.kind === 'issue-list') repaintSplitButtons();
  // On a URL change, wait a moment before trying to insert the buttons
  contentTimeout(tryInsertButton, 300);
}

// Whether the page an insert pass started on is gone — asked after each of the pass's awaits, before it
// reads or draws anything more. It asks `onUrlChange` first, so a move nothing has reported yet counts as
// well, while it is still in effect: the generation counts the removals that happened, and a move there
// and back that nothing saw leaves none. Only a new target moves the generation: a query change within
// one list keeps the buttons, and a pass drawing them there is still right.
function pageChangedSince(generation) {
  if (contentLifetime.signal.aborted) return true;
  onUrlChange();
  return generation !== pageGeneration;
}

// History API wrappers. They wrap this script's view of `history` only — GitHub's own navigation
// happens in the page's world and does not pass through them; the insert passes catch those moves.
const originalPushState = history.pushState;
history.pushState = function(...args) {
  originalPushState.apply(this, args);
  onUrlChange();
};

const originalReplaceState = history.replaceState;
history.replaceState = function(...args) {
  originalReplaceState.apply(this, args);
  onUrlChange();
};

listenOnPage(window, 'popstate', onUrlChange);

// MutationObserver: detect when the header area or a list row is added
const observer = new MutationObserver((mutations) => {
  const target = pageTargetOfUrl(location.href);
  const listKind = target?.kind === 'pr-list' ? 'pr' : target?.kind === 'issue-list' ? 'issue' : null;
  for (const mutation of mutations) {
    for (const node of mutation.addedNodes) {
      if (node.nodeType === Node.ELEMENT_NODE) {
        // Insert the buttons if the added node is, or contains, a relevant element. GitHub can replace
        // its whole banner after the page loads (seen once, 8s in), taking the repository buttons with it.
        if (node.classList?.contains('gh-header-actions') ||
            node.classList?.contains('AppHeader-context-full') ||
            node.querySelector?.('.gh-header-actions') ||
            node.querySelector?.('.AppHeader-context-full') ||
            node.matches?.(GITHUB_BANNER_SELECTOR) ||
            node.querySelector?.(GITHUB_BANNER_SELECTOR) ||
            (listKind && readListRows(node, listKind, target).length > 0)) {
          tryInsertButton();
          return;
        }
      }
    }
  }
});

observer.observe(document.body, {
  childList: true,
  subtree: true
});

const failureControls = {
  optionsUnavailable: () => tr('ext.failure.reloadAndPressAgain'),
  terminal: () => tr('ext.failure.terminal'),
  close: () => tr('ext.failure.close'),
  settings: () => tr('ext.failure.settings'),
  manual: () => tr('ext.failure.manual'),
  send: () => tr('ext.claudeNote.send'),
};

// Prime the messages a page can still need after the extension context is gone.
for (const read of Object.values(failureControls)) read();
for (const failure of [
  { failure_code: 'extension_reloaded', command_not_sent: true },
  { failure_code: 'app_reply_lost' },
]) listResultCopy(failurePresentation(failure));

let failureNotice = null;
const waitingNotices = new Map();
let failureAnnouncement = null;

function failureAnchor(identity, kind, pressed) {
  if (pressed?.body.isConnected) return pressed.body;
  const can = optionsCanAnchors.get(identity);
  if (can?.isConnected) return can;
  const target = pageTargetOfUrl(location.href);
  const matches = [...drawnSplitButtons].filter(view => view.body.isConnected &&
    drawingIdentityOn(view, target) === identity);
  const matching = pressed ? matchingButton(pressed, matches) : matches[0];
  const fallback = optionsCanAnchors.get(`options:${kind}`);
  return matching?.body ?? (fallback?.isConnected ? fallback : undefined);
}

function dismissFailureNotice(restoreFocus = false) {
  if (!failureNotice) return;
  const { root, identity, kind, view, keyboard, seen } = failureNotice;
  failureNotice = null;
  unwatchOutcome(root);
  root.remove();
  if (failureAnnouncement) failureAnnouncement.replaceChildren();
  if (restoreFocus) {
    seen();
    if (keyboard) failureAnchor(identity, kind, view)?.focus();
    flushPendingFailureNotice();
  }
}

function placeFailureNotice({ discardMissing = false, reconsiderSide = false } = {}) {
  if (!failureNotice) return;
  const anchor = failureAnchor(failureNotice.identity, failureNotice.kind, failureNotice.view);
  if (!anchor) {
    if (discardMissing) dismissFailureNotice();
    return;
  }
  const { root } = failureNotice;
  const rect = anchor.getBoundingClientRect();
  const { width, height } = root.getBoundingClientRect();
  const { left, top, above } = failureNoticePosition(rect, width, document.documentElement.clientWidth,
    window.scrollX, window.scrollY, height, document.documentElement.clientHeight, failureNotice.above, reconsiderSide);
  Object.assign(failureNotice, { anchor, above });
  root.style.left = `${left}px`;
  root.style.top = `${top}px`;
}

function createFailureGlyph(glyph) {
  const namespace = 'http://www.w3.org/2000/svg';
  const icon = document.createElementNS(namespace, 'svg');
  icon.setAttribute('viewBox', '0 0 16 16');
  icon.setAttribute('width', '16');
  icon.setAttribute('height', '16');
  icon.setAttribute('aria-hidden', 'true');
  icon.setAttribute('focusable', 'false');
  icon.setAttribute('class', 'terminal-result-glyph');
  icon.dataset.glyph = glyph;
  const path = document.createElementNS(namespace, 'path');
  path.setAttribute('d', STATUS_GLYPH_PATHS.get(glyph));
  path.setAttribute('fill-rule', 'evenodd');
  path.setAttribute('fill', 'currentColor');
  icon.append(path);
  return icon;
}

function rawFailureText(copy, failure) {
  return copy?.raw && typeof failure.error === 'string' ? failure.error : '';
}

function appendRawFailure(container, text) {
  if (!text) return;
  const detail = document.createElement('small');
  detail.className = 'terminal-failure-raw';
  detail.lang = '';
  detail.textContent = text;
  container.append(detail);
}

function renderFailure(container, failure, { inline = false } = {}) {
  const copy = failure.failure_code === 'options_unavailable'
    ? { glyph: 'warning', title: failureControls.optionsUnavailable }
    : failurePresentation(failure);
  const name = copy.terminal || failureControls.terminal();
  const heading = document.createElement('b');
  heading.textContent = copy.title(copy.variable || name);
  const icon = createFailureGlyph(copy.glyph);
  if (inline) {
    heading.className = 'terminal-failure-inline-heading';
    icon.dataset.inline = 'true';
    heading.prepend(icon);
  } else {
    icon.dataset.offset = 'true';
  }
  container.append(heading);
  const action = document.createElement('p');
  action.className = 'terminal-failure-action';
  if (copy.action) {
    action.textContent = copy.action(name);
    container.append(action);
  }
  appendRawFailure(container, rawFailureText(copy, failure));
  const settings = copy.settings ? createFailureSettingsButton(failure) : null;
  if (settings) container.append(settings);
  return { icon, settings, announcement: [heading.textContent, action.textContent] };
}

function createFailureSettingsButton(failure) {
  const settings = document.createElement('button');
  settings.type = 'button';
  settings.textContent = failureControls.settings();
  settings.className = 'terminal-failure-settings';
  const manual = failureControls.manual();
  onUserClick(settings, async event => {
    if (settings.disabled) return;
    settings.disabled = true;
    try {
      const answer = await chrome.runtime.sendMessage({
        action: 'open_settings', failure_code: failure.failure_code, isUserGesture: isUserGesture(event),
      });
      if (answer?.success === true) {
        settings.disabled = false;
        return;
      }
    } catch (error) {
      console.error('open settings error:', error);
    }
    if (contentLifetime.signal.aborted) return;
    const fallback = document.createElement('p');
    fallback.textContent = manual;
    settings.replaceWith(fallback);
  });
  return settings;
}

function pendingFailureFor(view, identity) {
  const waiting = waitingNotices.get(identity);
  if (waiting && (isUnknown(waiting.failure) || failureAnchor(identity, waiting.kind, waiting.view) === view.body)) return waiting;
}

function revealUnknownOutcome(waiting, view, keyboard) {
  if (!waiting || !isUnknown(waiting.failure)) return false;
  closeNotePopover({ restoreFocus: false, showPending: false });
  showFailureNotice(waiting.identity, waiting.failure, keyboard, waiting.kind, view);
  return true;
}

function flushPendingFailureNotice(discardMissing = false) {
  if (pointerPress || notePopover || failureNotice) return;
  for (const [identity, notice] of waitingNotices) {
    const unknown = isUnknown(notice.failure);
    const anchor = failureAnchor(identity, notice.kind, notice.view);
    if (unknown && !noticeMatchesPage(identity)) continue;
    if (!unknown && pageURLIdentity(notice.href) !== pageURLIdentity(location.href)) waitingNotices.delete(identity);
    else if (anchor) {
      showFailureNotice(identity, notice.failure, notice.keyboard, notice.kind, notice.view);
      return;
    } else if (!unknown && discardMissing && (notice.view || findButtonGroup(notice.kind))) waitingNotices.delete(identity);
  }
}

function queueFailureNotice(notice) {
  waitingNotices.set(notice.identity, { ...notice, keyboard: !pointerPress && notice.keyboard, href: location.href });
}

function publishFailureNotice(notice) {
  queueFailureNotice(notice);
  flushPendingFailureNotice();
}

function showFailureNotice(identity, failure, keyboard, kind, view, seen = () => forgetSeenNotice(identity, failure)) {
  const anchor = failureAnchor(identity, kind, view);
  if (anchor && failureNotice?.root.isConnected && failureNotice.anchor === anchor &&
      failureNotice.identity === identity && failureNotice.failure === failure) {
    placeFailureNotice({ reconsiderSide: true });
    if (keyboard) failureNotice.refocus();
    return;
  }
  dismissFailureNotice();
  const root = document.createElement('div');
  applyElementLanguage(root);
  root.className = 'terminal-failure-notice';
  const content = document.createElement('div');
  const { icon, settings, announcement } = renderFailure(content, failure);
  const close = document.createElement('button');
  close.type = 'button';
  close.textContent = '×';
  close.setAttribute('aria-label', failureControls.close());
  close.className = 'terminal-failure-close';
  onUserClick(close, () => dismissFailureNotice(true));
  for (const type of ['keydown', 'keyup', 'keypress']) root.addEventListener(type, event => {
    if (event.key !== 'Escape') event.stopPropagation();
    else if (type === 'keydown') dismissFailureOnEscape(event);
  });
  root.append(icon, content, close);
  document.body.append(root);
  const active = document.activeElement;
  const moveFocus = keyboard && (!active || active === document.body || active === anchor);
  const refocus = () => {
    failureNotice.keyboard = true;
    announceFailure(announcement);
    (settings || close).focus();
  };
  failureNotice = { root, identity, kind, view, failure, seen, refocus, keyboard: moveFocus };
  placeFailureNotice();
  if (isUnknown(failure)) watchOutcome(root, seen);
  else waitingNotices.delete(identity);
  // A preexisting alert announces text changes. Moving the visual notice only changes its coordinates.
  announceFailure(announcement);
  if (moveFocus) (settings || close).focus();
}

function announceFailure(parts) {
  const blocks = parts.filter(Boolean).map(text => {
    const block = document.createElement('div');
    block.textContent = text;
    return block;
  });
  failureAnnouncement.replaceChildren(...blocks);
}

function installFailureAnnouncement() {
  failureAnnouncement = document.createElement('div');
  applyElementLanguage(failureAnnouncement);
  failureAnnouncement.setAttribute('role', 'alert');
  failureAnnouncement.className = 'terminal-live-region';
}

const phaseAnnouncement = document.createElement('div');
phaseAnnouncement.className = 'terminal-live-region';
phaseAnnouncement.setAttribute('role', 'status');

let phaseAnnouncementToken = null;

function announceButtonPhase(token, message, button) {
  phaseAnnouncementToken = token;
  if (phaseAnnouncement.parentNode !== document.body) document.body.append(phaseAnnouncement);
  if (!message) {
    phaseAnnouncement.replaceChildren();
    return;
  }
  const name = document.createElement('span');
  name.textContent = `${button.getAttribute('aria-label')}: `;
  if (button.lang) name.lang = button.lang;
  const copy = document.createElement('span');
  copy.textContent = message;
  applyElementLanguage(copy);
  phaseAnnouncement.replaceChildren(name, copy);
}

listenOnPage(window, 'scroll', () => {
  nameTip.requests = nameTip.requests.filter(request => request.reason !== 'hover');
  updateNameTip();
}, true);
listenOnPage(window, 'blur', dismissNameTip);
listenOnPage(document, 'keydown', event => {
  if (event.key === 'Escape') dismissNameTip();
}, true);
listenOnPage(window, 'resize', () => {
  updateNameTip();
  placeFailureNotice();
});
function dismissFailureOnEscape(event) {
  if (!failureNotice || event.key !== 'Escape' || event.repeat || event.isComposing) return;
  updateOutcomeVisibility(outcomeObserver.takeRecords());
  const outcome = watchedOutcomes.get(failureNotice.root);
  if (outcome && (document.hidden || outcome.timer === undefined)) return;
  event.stopPropagation();
  event.preventDefault();
  dismissFailureNotice(true);
}
listenOnPage(document, 'keydown', event => {
  const active = document.activeElement;
  if (!active || active === document.body ||
      active.closest?.('.terminal-button-group, .terminal-note-popover, .terminal-failure-notice, .terminal-list-result-summary')) dismissFailureOnEscape(event);
}, true);

// Periodic polling (backup) - check every second
const insertInterval = setInterval(tryInsertButton, 1000);

// GitHub navigation events
listenOnPage(document, 'turbo:load', tryInsertButton);
listenOnPage(document, 'turbo:render', tryInsertButton);
listenOnPage(document, 'pjax:end', tryInsertButton);

const handoverEvent = 'pull-tab-content-handover';
const unknownOutcome = { failure_code: 'app_reply_lost' };
const isUnknown = failure => failure && failure.failure_code !== 'options_unavailable' &&
  failurePresentation(failure).glyph === 'warning';

function noticeMatchesPage(identity) {
  try {
    const [, , , , kind, shown] = JSON.parse(identity);
    return identity === splitButtonIdentity(pageTargetOfUrl(location.href), kind, shown);
  } catch { return false; }
}
const OUTCOME_SEEN_MS = 1000;
const watchedOutcomes = new Map();
const outcomeObserver = new IntersectionObserver(updateOutcomeVisibility, { threshold: 0.5 });

function cancelOutcomeTimer(outcome) {
  clearTimeout(outcome.timer);
  contentTimers.delete(outcome.timer);
  outcome.timer = undefined;
}

function unwatchOutcome(node) {
  const outcome = watchedOutcomes.get(node);
  if (outcome) cancelOutcomeTimer(outcome);
  watchedOutcomes.delete(node);
  outcomeObserver.unobserve(node);
}

function updateOutcomeVisibility(entries) {
  for (const { target, intersectionRatio } of entries) {
    const outcome = watchedOutcomes.get(target);
    if (!outcome) continue;
    if (!target.isConnected) unwatchOutcome(target);
    else if (document.hidden || intersectionRatio < 0.5) cancelOutcomeTimer(outcome);
    else if (outcome.timer === undefined) {
      const timer = contentTimeout(() => {
        updateOutcomeVisibility(outcomeObserver.takeRecords());
        if (outcome.timer !== timer) return;
        unwatchOutcome(target);
        if (!document.hidden && target.isConnected) outcome.seen();
      }, OUTCOME_SEEN_MS);
      outcome.timer = timer;
    }
  }
}

function forgetSeenNotice(identity, failure) {
  if (waitingNotices.get(identity)?.failure === failure) waitingNotices.delete(identity);
}
function watchOutcome(node, seen) {
  unwatchOutcome(node);
  watchedOutcomes.set(node, { seen });
  outcomeObserver.observe(node);
}
listenOnPage(document, 'visibilitychange', () => {
  outcomeObserver.takeRecords();
  for (const [node, outcome] of watchedOutcomes) {
    cancelOutcomeTimer(outcome);
    if (!node.isConnected) unwatchOutcome(node);
    else {
      outcomeObserver.unobserve(node);
      if (!document.hidden) outcomeObserver.observe(node);
    }
  }
});
let handedSelection = [];

listenOnPage(document, handoverEvent, () => {
  if (chrome.runtime?.id) return;
  contentLifetime.abort();
  observer.disconnect();
  try { chrome.storage?.onChanged.removeListener(onStorageChanged); } catch { /* Context is gone. */ }
  clearInterval(insertInterval);
  for (const timer of contentTimers) clearTimeout(timer);
  history.pushState = originalPushState;
  history.replaceState = originalReplaceState;
  outcomeObserver.disconnect();
  watchedOutcomes.clear();
  const notices = [...waitingNotices.values()].filter(notice => isUnknown(notice.failure));
  for (const identity of splitButtonRuns.busyIdentities()) {
    const [, , , , kind] = JSON.parse(identity);
    if (!kind.endsWith('-list')) notices.push({ identity, kind, failure: unknownOutcome });
  }
  const lists = [...listRuns.values()].filter(run => run.kind).map(({ search, listKey, kind, items, refusal, repaired, seen }) =>
    ({ search, listKey, kind, items: items ?? [], refusal: items ? refusal ?? null : unknownOutcome, repaired: !!repaired, seen: !!seen }));
  const selected = listSelectionState?.mode === 'owned' ? readSelectedListRows(document, listSelectionState.kind === 'pr-list' ? 'pr' : 'issue').map(row => row.key) : [];
  closeNotePopover({ restoreFocus: false, showPending: false });
  const drafts = [...noteDrafts].map(([key, entries]) => [key, entries.map(({ shown, text }) => ({ shown, text }))]);
  document.documentElement.dataset.pullTabHandover = JSON.stringify({
    drafts, notices: notices.map(({ identity, kind, failure }) => ({ identity, kind, failure })), lists, selected,
  });
  removeInsertedButtons();
  clearListBatchResult(pageURLIdentity(location.href));
  document.querySelectorAll(`.${LIST_BUTTON_ROW_CLASS}`).forEach(node => node.remove());
  dismissFailureNotice();
  failureAnnouncement.remove();
  phaseAnnouncement.remove();
});

function acceptHandover() {
  const root = document.documentElement;
  delete root.dataset.pullTabHandover;
  document.dispatchEvent(new Event(handoverEvent));
  const raw = root.dataset.pullTabHandover;
  root.dataset.pullTabHandover = '';
  if (!raw || raw.length > 1_000_000) return;
  let state;
  try { state = JSON.parse(raw); } catch { return; }
  const kinds = Object.keys(BUTTON_KINDS);
  const isString = value => typeof value === 'string';
  const object = value => value && typeof value === 'object' && !Array.isArray(value);
  const failureShape = value => object(value) && (value.selection_count == null || typeof value.selection_count === 'number');
  if (!Array.isArray(state?.drafts) || !state.drafts.every(pair =>
        Array.isArray(pair) && pair.length === 2 && isString(pair[0]) &&
        Array.isArray(pair[1]) && pair[1].every(draft => isString(draft?.shown) && isString(draft.text))) ||
      !Array.isArray(state.notices) || !state.notices.every(notice =>
        kinds.includes(notice?.kind) && isString(notice.identity) && failureShape(notice.failure)) ||
      !Array.isArray(state.lists) || !state.lists.every(run => ['pr-list', 'issue-list'].includes(run?.kind) &&
        isString(run.search) && isString(run.listKey) && Array.isArray(run.items) &&
        run.items.every(item => failureShape(item) && isString(item.key)) && (run.refusal === null || failureShape(run.refusal)) &&
        typeof run.repaired === 'boolean') || !Array.isArray(state.selected) || !state.selected.every(isString)) return;

  for (const [key, entries] of state.drafts) noteDrafts.set(key, entries.map(({ shown, text }) => ({ shown, text })));
  for (const notice of state.notices) if (!waitingNotices.has(notice.identity)) queueFailureNotice(notice);
  for (const run of state.lists) {
    installListResult(run, run.items, run.refusal, run.repaired);
    listRuns.set(run.search, run);
  }
  handedSelection = state.selected;
}

installFailureAnnouncement();
acceptHandover();
tryInsertButton();
