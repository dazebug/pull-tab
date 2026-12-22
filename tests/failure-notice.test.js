const assert = require('node:assert/strict');
const { test } = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { inlineStyle } = require('./style-double.js');
const { catalogueBackend } = require('./chrome-messages.js');

function page(sendMessage) {
  let focused;
  class Element {
    constructor(tag) {
      this.tag = tag;
      this.children = [];
      this.dataset = {};
      this.style = inlineStyle();
      this.events = {};
      this.isConnected = true;
      this.ownText = '';
    }

    get textContent() { return this.ownText + this.children.map(node => node.textContent ?? '').join(''); }
    set textContent(value) { this.ownText = String(value ?? ''); this.children = []; }
    replaceChildren(...nodes) { this.ownText = ''; this.children = nodes; }
    prepend(...nodes) { this.children.unshift(...nodes); }
    append(...nodes) { this.children.push(...nodes); }
    appendChild(node) { this.append(node); return node; }
    setAttribute(name, value) { (this.attributes ??= {})[name] = value; }
    removeAttribute() {}
    addEventListener(type, listener) {
      const previous = this.events[type];
      this.events[type] = previous ? event => { previous(event); return listener(event); } : listener;
    }
    getBoundingClientRect() { return { left: 50, top: 32, bottom: 60, width: 348, height: 28 }; }
    focus() { focused = this; }
    remove() { this.isConnected = false; }
    replaceWith(node) { this.replacement = node; }
  }
  const body = new Element('body');
  const documentEvents = {};
  const windowEvents = {};
  const bind = events => (type, listener) => (events[type] ??= []).push(listener);
  const context = vm.createContext({
    document: { body, querySelector: () => null, querySelectorAll: () => [], documentElement: { clientWidth: 900, clientHeight: 700 }, createElement: tag => new Element(tag), createElementNS: (namespace, tag) => new Element(tag), addEventListener: bind(documentEvents), removeEventListener() {} },
    window: { scrollX: 0, scrollY: 0, addEventListener: bind(windowEvents), removeEventListener() {} },
    location: { href: 'https://github.com/o/r/pull/7' },
    history: {}, MutationObserver: class { observe() {} }, ResizeObserver: class { observe() {} disconnect() {} },
    chrome: { runtime: { sendMessage }, i18n: { getMessage: catalogueBackend('en') } },
    console: { error() {}, warn() {} }, URL, TextEncoder, setInterval() {}, setTimeout() {},
    view: { body: new Element('button'), kind: 'pr', index: 0, shown: 'fingerprint', phases: { busy: '⏳', error: '❌' }, delays: { error: 2000 } },
  });
  for (const name of ['i18n.js', 'defaults.js', 'layout.js', 'content.js']) {
    vm.runInContext(fs.readFileSync(path.join(__dirname, '../extension', name), 'utf8'), context, { filename: name });
  }
  const run = source => vm.runInContext(source, context);
  run("drawnSplitButtons.add(view); view.action = 'execute_command';");
  return { run, context, body, Element, documentEvents, windowEvents, focused: () => focused };
}

const press = (run, keyboard = false) => run(
  `runSplitButton(view, { target: pageTargetOfUrl(location.href), keyboard: ${keyboard} })`,
);

test('failure notice follows a matching redraw and restores keyboard focus to the replacement', async () => {
  const { run, context, Element, focused } = page(async () => ({ success: false, error: 'legacy' }));
  await press(run, true);
  const root = run('failureNotice.root');
  assert.equal(focused(), root.children[2]);
  context.replacement = new Element('button');
  context.replacement.getBoundingClientRect = () => ({ left: 90, bottom: 100 });
  run('view.body.remove(); drawnSplitButtons.add({ ...view, body: replacement }); placeFailureNotice();');
  assert.equal(root.style.top, '108px');
  run('dismissFailureNotice(true)');
  assert.equal(focused(), context.replacement);
});

test('mouse press leaves focus alone and raw native errors remain text', async () => {
  const raw = '<img onerror=alert(1)>';
  const { run, focused } = page(async () => ({ success: false, error: raw }));
  await press(run);
  assert.equal(focused(), undefined);
  const detail = run('failureNotice.root').children[1].children[2];
  assert.equal(detail.tag, 'small');
  assert.equal(detail.textContent, raw);
  assert.deepEqual(detail.children, []);
});

test('a note sends the validated text for the page where its box opened', async () => {
  const messages = [];
  let reads = 0;
  let readsAtSend;
  const { run, context, Element } = page(async message => {
    readsAtSend = reads;
    messages.push(message);
    return { success: false, error: 'page changed' };
  });
  context.view.caret = new Element('button');
  context.view.before = [];
  run('openNotePopover(view)');
  const note = run('notePopover');
  note.input.value = 'bad\nline';
  await run('submitNote(notePopover)');
  assert.deepEqual(messages, []);
  assert.ok(note.status.textContent);

  Object.defineProperty(note.input, 'value', { get() { reads++; return ' draft '; } });
  context.location.href = 'https://github.com/o/r/pull/8';
  await run('submitNote(notePopover)');
  assert.equal(messages.length, 1);
  assert.equal(messages[0].target.number, '7');
  assert.equal(messages[0].note, 'draft');
  assert.equal(readsAtSend, 1);
});

test('an insertion resumed after a page move does not draw into the old header', async () => {
  const { run, context, Element } = page(async () => undefined);
  const crumb = new Element('li');
  const anchor = new Element('a');
  anchor.closest = () => crumb;
  context.document.querySelector = selector => selector.includes('banner') ? { querySelector: () => anchor } : null;
  context.document.querySelectorAll = () => [context.view.body];
  context.document.removeEventListener = context.window.removeEventListener = () => {};
  context.view.caret = new Element('button');
  context.view.before = [];
  run('openNotePopover(view)');
  let resolveRead;
  context.readConfig = () => new Promise(resolve => { resolveRead = resolve; });
  run('loadButtonConfigs = readConfig');
  const pending = run('insertButtons()');
  assert.equal(typeof resolveRead, 'function');
  context.location.href = 'https://github.com/';
  resolveRead([{ face: 'x', command: 'echo old', label: 'old' }]);
  await pending;
  assert.equal(crumb.children.length, 0);
  assert.equal(context.view.body.isConnected, false);
  assert.equal(run('notePopover'), null);
});

test('a failure arriving after navigation leaves no notice', async () => {
  let reply;
  const { run, context, Element } = page(() => new Promise(resolve => { reply = resolve; }));
  context.view.caret = new Element('button');
  context.view.before = [];
  context.document.removeEventListener = context.window.removeEventListener = () => {};
  run('openNotePopover(view); notePopover.input.value = "draft"; submitNote(notePopover)');
  const note = run('notePopover');
  context.location.href = 'https://github.com/o/r/pull/8';
  reply({ success: false, error: 'late' });
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual(note.status.children, []);
  assert.equal(run('failureNotice'), null);
});

test('an old app refusing settings leaves the execution reason and shows the manual action once', async () => {
  const messages = [];
  const { run } = page(async message => {
    messages.push(message);
    return message.action === 'open_settings' ? { success: false, error: 'command_template is required' }
      : { success: false, error: 'denied', failure_code: 'iterm_automation_denied', command_not_sent: true };
  });
  await press(run);
  const [heading, action, settings] = run('failureNotice.root').children[1].children;
  const click = { isTrusted: true, preventDefault() {}, stopPropagation() {} };
  await settings.events.click(click);
  await new Promise(resolve => setImmediate(resolve));
  assert.match(heading.textContent, /control iTerm2/);
  assert.match(action.textContent, /Grant permission/);
  assert.equal(settings.replacement.textContent, 'Open Pull Tab manually.');
  assert.equal(messages.length, 2);
});

for (const sync of [true, false]) {
  test(`invalidated context uses cached copy for ${sync ? 'synchronous refusal' : 'lost reply'}`, async () => {
    const fail = () => { throw new Error('Extension context invalidated.'); };
    const { run, context } = page(sync ? fail : async () => fail());
    context.chrome.i18n.getMessage = fail;
    await press(run);
    const root = run('failureNotice.root');
    assert.match(root.children[1].children[0].textContent, sync ? /was updated/ : /Could not confirm/);
    assert.equal(root.children[2].tag, 'button');
  });
}

test('an open note retains its draft and shows the same typed failure inline', async () => {
  const { run, context, Element } = page(async () => ({
    success: false, error: 'refusal', failure_code: 'terminal_missing',
    terminal_name: 'Rex', command_not_sent: true,
  }));
  context.note = {
    input: new Element('input'), send: new Element('button'), status: new Element('div'),
  };
  context.note.input.value = 'keep this note';
  await run(`
    note.view = view;
    note.target = pageTargetOfUrl(location.href);
    note.identity = drawingIdentityOn(view, note.target);
    notePopover = note;
    submitNote(note, true);
  `);
  assert.equal(context.note.input.value, 'keep this note');
  const heading = context.note.status.children[0];
  assert.match(heading.textContent, /find Rex/);
  assert.equal(heading.children[0].children[0].attributes.d, run("STATUS_GLYPH_PATHS.get('error')"));
  assert.equal(run('failureNotice'), null);
});

test('an earlier failure survives a second button press without stealing focus', async () => {
  let rejectFirst;
  const { run, context } = page(() => new Promise((_, reject) => { rejectFirst ??= reject; }));
  const first = press(run, true);
  run("const second = { ...view, index: 1 }; runSplitButton(second, { target: pageTargetOfUrl(location.href) });");
  context.document.activeElement = {};
  rejectFirst(new Error('reply lost'));
  await first;
  assert.ok(run('failureNotice'));
  assert.equal(run('failureNotice.keyboard'), false);
});

test('another button failure waits until the note closes', async () => {
  const { run, context, Element } = page(async () => ({ success: false, error: 'legacy' }));
  context.document.removeEventListener = context.window.removeEventListener = () => {};
  context.note = {
    input: new Element('input'), send: new Element('button'), caret: new Element('button'),
    root: new Element('div'), onSizeChange: { disconnect() {} },
  };
  run('note.view = view; notePopover = note;');
  await press(run);
  assert.equal(run('failureNotice'), null);
  run('closeNotePopover()');
  assert.ok(run('failureNotice'));
});

test('a missing variable name uses the generic reason and raw detail', async () => {
  const { run } = page(async () => ({
    success: false, error: 'missing', failure_code: 'variable_missing',
    terminal_name: 'cmux', command_not_sent: true,
  }));
  await press(run);
  const [heading, , raw] = run('failureNotice.root').children[1].children;
  assert.equal(heading.textContent, 'Start failed');
  assert.equal(raw.textContent, 'missing');
});

test('a replaced body receives the existing alert on insertion', async () => {
  const { run, context, Element } = page(async () => ({ success: true }));
  run('failureAnnouncement.remove()');
  context.document.body = new Element('body');
  context.document.querySelector = () => null;
  context.location.pathname = '/';
  await run('insertButtons()');
  assert.ok(context.document.body.children.includes(run('failureAnnouncement')));
});

for (const [shape, reply] of [['missing envelope', () => ({})], ['null rejection', () => { throw null; }]]) {
  test(`${shape} reaches the button as an unknown outcome`, async () => {
    const { loadWorker } = require('./worker-harness.js');
    const button = { face: 'x', label: 'Test', command: 'echo ok', claudeInputs: [] };
    const worker = loadWorker({ store: { [loadWorker().get('BUTTON_KINDS.pr.storageKey')]: [button] }, reply });
    const { run, context } = page(message => worker.dispatch(message));
    context.button = button;
    run('view.shown = buttonFingerprint(button)');
    await press(run);
    assert.equal(worker.native().length, 1);
    const [heading, action] = run('failureNotice.root').children[1].children;
    assert.equal(heading.textContent, 'Could not confirm whether the command ran');
    assert.equal(action.textContent, 'Check the terminal first.');
  });
}

test('unsent and unknown notices draw different SVG paths', async () => {
  const paths = [];
  for (const proof of [true, undefined]) {
    const { run } = page(async () => ({ success: false, error: 'failure', command_not_sent: proof }));
    await press(run);
    const icon = run('failureNotice.root').children[0];
    assert.equal(icon.tag, 'svg');
    assert.equal(icon.attributes.viewBox, '0 0 16 16');
    paths.push(icon.children[0].attributes.d);
    assert.equal(icon.children[0].attributes['fill-rule'], 'evenodd');
  }
  assert.ok(paths.every(Boolean));
  assert.notEqual(...paths);
});

function listPage({ native = true, acceptsClick = true } = {}) {
  const harness = page(async () => undefined);
  const { run, context, Element } = harness;
  // GitHub puts its visible h1 and filter in separate children of a shared container.
  const heading = Object.assign(new Element('h1'), { offsetWidth: 100, offsetHeight: 24 });
  const summaryAnchor = new Element('div');
  const filter = Object.assign(new Element('input'), {
    offsetWidth: 140, offsetHeight: 24, parentElement: summaryAnchor,
  });
  const header = { contains: node => node === heading };
  summaryAnchor.parentElement = header;
  summaryAnchor.contains = node => node === filter;
  summaryAnchor.before = node => { summaryAnchor.summary = node; };
  function row(key, number) {
    const control = new Element('input');
    control.checked = true;
    control.clicks = 0;
    control.click = () => {
      control.clicks++;
      if (acceptsClick) control.checked = !control.checked;
    };
    const title = new Element('a');
    title.insertAdjacentElement = (_, badge) => { title.badge = badge; };
    const element = new Element('li');
    element.querySelectorAll = () => [];
    element.querySelector = () => title.badge;
    return { key, number, element, anchor: title, nativeCheckboxes: [control], ownedCheckbox: control, control };
  }
  context.rows = [row('o/r/pr/7', '7'), row('o/r/pr/8', '8')];
  context.selectionMode = native ? 'native' : 'owned';
  context.summaryAnchor = summaryAnchor;
  context.document.createTextNode = text => ({ textContent: text });
  context.document.querySelectorAll = selector => {
    if (selector === 'h1') return [heading];
    if (selector === 'input[role="combobox"]') return [filter];
    return selector.includes('result')
      ? [...context.rows.map(item => item.anchor.badge), summaryAnchor.summary].filter(Boolean)
      : [];
  };
  context.requestAnimationFrame = callback => callback();
  context.location.href = 'https://github.com/o/r/pulls';
  run(`
    lastUrl = location.href;
    lastTarget = pageTargetOfUrl(location.href);
    readListSelection = () => ({ rows, mode: selectionMode, selected: rows.filter(row => row.control.checked) });
    listRun = { href: location.href };
  `);
  const items = [{ key: 'o/r/pr/7', success: true }, {
    key: 'o/r/pr/8', success: false, command_not_sent: true, failure_code: 'deadline_exceeded',
  }];
  context.snapshot = context.rows.map(({ key }) => ({ key }));
  context.items = items;
  return { ...harness, row, items, summaryAnchor, finish: async () => { await run("finishListRun(listRun, 'pr-list', snapshot, items)"); return run("listRun?.copy"); } };
}

test('note Enter sends once and ignores composition, untrusted events, and key repeat', async () => {
  let sent = 0;
  const { run, context, Element } = page(async () => {
    sent++;
    return { success: false, error: 'refusal' };
  });
  context.view.caret = new Element('button');
  context.view.before = [];
  run('openNotePopover(view); notePopover.input.value = "draft"');
  const { input, send, root } = run('notePopover');
  for (const type of ['keydown', 'keyup', 'keypress']) {
    let stopped = false;
    root.events[type]({ key: 'a', stopPropagation() { stopped = true; } });
    assert.equal(stopped, true, type);
  }
  const key = (overrides = {}) => ({
    key: 'Enter', isTrusted: true, prevented: false,
    preventDefault() { this.prevented = true; }, ...overrides,
  });
  const composing = key({ isComposing: true });
  input.events.keydown(composing);
  assert.equal(composing.prevented, false);
  input.events.keydown(key({ isTrusted: false }));
  assert.equal(sent, 0);
  input.events.keydown(key());
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(sent, 1);
  const repeat = key({ repeat: true });
  input.events.keydown(repeat);
  assert.equal(repeat.prevented, true);
  const focusedRepeat = key({ repeat: true });
  send.events.keydown(focusedRepeat);
  assert.equal(focusedRepeat.prevented, true);
  assert.equal(sent, 1);
});

test('one busy button sends only one request and invalid selections send none', async () => {
  let resolve;
  let sent = 0;
  const detail = page(() => {
    sent++;
    return sent === 1 ? new Promise(done => { resolve = done; }) : Promise.resolve({ success: true });
  });
  const first = press(detail.run);
  await press(detail.run);
  assert.equal(sent, 1);
  resolve({ success: true });
  await first;

  const list = listPage();
  list.context.chrome.runtime.sendMessage = async () => { sent++; return { success: true }; };
  list.context.rows.forEach(row => { row.control.checked = false; });
  list.run("Object.assign(view, { kind: 'pr-list', list: true, action: LIST_BATCH_ACTION })");
  await press(list.run);
  assert.equal(sent, 1);
  assert.match(list.summaryAnchor.summary.children[1].children[0].children[0].textContent, /Select/);
  list.context.rows = Array.from({ length: 26 }, (_, index) => list.row(`o/r/pr/${index + 1}`, String(index + 1)));
  await press(list.run);
  assert.equal(sent, 1);
  assert.match(list.summaryAnchor.summary.textContent, /25/);

});

test('native selection is clicked once and a refused change never claims selection was repaired', async () => {
  const { finish, context } = listPage({ acceptsClick: false });
  const copy = await finish();
  assert.equal(context.rows[0].control.clicks, 1);
  assert.equal(context.rows[0].control.checked, true);
  assert.equal(copy.action, 'Select only the failed rows first. Press the button again.');
  assert.doesNotMatch(copy.action, /Time ran out/);
});

test('a changed selection is untouched, and a selection restored before completion can be repaired', async () => {
  const changed = listPage();
  changed.context.rows[1].control.checked = false;
  await changed.finish();
  assert.equal(changed.context.rows[0].control.clicks, 0);

  const restored = listPage({ native: false });
  restored.context.rows[1].control.checked = false;
  restored.context.rows[1].control.checked = true;
  assert.equal((await restored.finish()).action, 'Time ran out. Narrowed the selection to the unsent rows (1).');
  assert.equal(restored.context.rows[0].control.checked, false);
  assert.equal(restored.context.rows[0].control.clicks, 0);
});

test('redrawn rows keep their results without another announcement or selection repair', async () => {
  const { run, context, row, finish } = listPage();
  await finish();
  const announcement = run('failureAnnouncement');
  assert.match(announcement.children[0].textContent, /1 opened/);
  announcement.replaceChildren();
  context.rows = [...context.rows].reverse().map(item => row(item.key, item.number));
  run('paintListResults(rows)');
  assert.equal(context.rows[0].anchor.badge.children[1].textContent, 'Failed');
  assert.equal(context.rows[1].anchor.badge.children[1].textContent, 'Opened');
  assert.equal(context.rows[1].control.clicks, 0);
  assert.equal(announcement.children.length, 0);
});

test('changing list filters clears results and a late answer does not recreate them', async () => {
  const { run, context, finish, summaryAnchor } = listPage();
  await finish();
  const summary = summaryAnchor.summary;
  run('previousRun = listRun');
  context.location.href += '?page=2';
  run('onUrlChange()');
  assert.equal(summary.isConnected, false);
  await run("finishListRun(previousRun, 'pr-list', snapshot, items)");
  assert.equal(run('listRun'), null);
});

test('row badges use the innermost exact row number and render app-provided names as text', async () => {
  const { run, context, items, finish, Element } = listPage();
  const row = context.rows[1];
  const inner = new Element('span');
  inner.textContent = '#8';
  inner.contains = () => false;
  inner.insertAdjacentElement = (_, badge) => { row.numberBadge = badge; };
  const outer = new Element('div');
  outer.textContent = '#8';
  outer.contains = node => node === inner;
  row.element.querySelectorAll = () => [outer, inner];
  items[1] = { key: row.key, failure_code: 'terminal_missing', command_not_sent: true, terminal_name: '<img onerror=alert(1)>' };
  await finish();
  assert.equal(row.anchor.badge, undefined);
  assert.match(row.numberBadge.title, /<img onerror=alert\(1\)>/);
  assert.deepEqual(row.numberBadge.children.map(child => child.tag || 'text'), ['svg', 'text']);
  assert.equal(run('listResultAnchor(rows[0])'), context.rows[0].anchor);
});

test('a request-wide refusal has only a summary, and all opened has only a live count and badges', async () => {
  const refused = listPage();
  await refused.run("finishListRun(listRun, 'pr-list', snapshot, [], { failure_code: 'app_unreachable', command_not_sent: true })");
  assert.match(refused.summaryAnchor.summary.textContent, /Could not open Pull Tab/);
  assert.ok(refused.summaryAnchor.summary);
  assert.ok(refused.context.rows.every(row => !row.anchor.badge));

  const opened = listPage();
  opened.items[1].success = true;
  await opened.finish();
  assert.equal(opened.summaryAnchor.summary, undefined);
  assert.equal(opened.run('failureAnnouncement.children[0].textContent'), '2 opened');
  assert.ok(opened.context.rows.every(row => row.anchor.badge));
});

test('an unknown item takes precedence and leaves selection intact', async () => {
  const { finish, context, items } = listPage();
  items[1] = { key: items[1].key, terminal_name: 'Rex', failure_code: 'app_reply_lost' };
  const copy = await finish();
  assert.equal(copy.title, '1 opened, 1 unconfirmed');
  assert.equal(copy.action, 'Check Rex first.');
  assert.equal(copy.settings, undefined);
  assert.ok(context.rows.every(row => row.control.checked && !row.control.clicks));
});

test('raw app errors go last in row tooltips and appear in request-wide summaries', async () => {
  const raw = '<img onerror=alert(1)>';
  const { items, finish, context, run, summaryAnchor } = listPage();
  items[1] = { key: items[1].key, error: raw, failure_code: 'terminal_error', command_not_sent: true };
  await finish();
  const badge = context.rows[1].anchor.badge;
  assert.ok(badge.title.endsWith('\n' + raw));
  assert.ok(!badge.attributes['aria-label'].includes(raw));
  await run(`listRun = { href: location.href };
    finishListRun(listRun, 'pr-list', snapshot, [], { error: ${JSON.stringify(raw)} })`);
  const descendants = node => [node, ...node.children.flatMap(descendants)];
  assert.ok(descendants(summaryAnchor.summary).some(node => node.tag === 'small' && node.textContent === raw));
});

test('a fragment change keeps the list run and a query change leaves its note and selection alone', async () => {
  const { context, run, finish } = listPage();
  context.location.href += '#anchor';
  assert.ok(await finish());
  run('onUrlChange()');
  assert.ok(run('listRun'));
  run('notePopover = {}; listSelectionState = { rows: [] };');
  context.location.href = 'https://github.com/o/r/pulls?page=2';
  run('onUrlChange()');
  assert.ok(run('notePopover'));
  assert.ok(run('listSelectionState'));
  assert.equal(run('listRun'), null);
});

test('transition to native clicks only controls that differ from the carried selection', () => {
  const { run, context, row, Element } = listPage();
  context.rows.push(row('o/r/pr/9', '9'));
  context.rows.forEach((entry, index) => {
    entry.ownedCheckbox = new Element('input');
    entry.ownedCheckbox.checked = index !== 2;
    entry.element.contains = node => node === entry.ownedCheckbox;
    entry.control.checked = index !== 0;
    entry.control.getAttribute = () => null;
  });
  run("listSelectionState = { kind: 'pr-list', mode: 'owned', rows }; syncListSelectionControls('pr-list', rows, 'native');");
  assert.deepEqual(context.rows.map(entry => entry.control.clicks), [1, 0, 1]);
  assert.deepEqual(context.rows.map(entry => entry.control.checked), [true, true, false]);
});

test('the latest list button owns badges and summary while an older run settles its own face', async () => {
  const { run, context, Element, summaryAnchor } = listPage();
  const pending = [];
  context.chrome.runtime.sendMessage = () => new Promise(resolve => pending.push(resolve));
  context.secondBody = new Element('button');
  run(`
    Object.assign(view, { list: true, kind: 'pr-list', action: LIST_BATCH_ACTION,
      phaseNode: document.createElement('span') });
    const second = { ...view, index: 1, body: secondBody, phaseNode: document.createElement('span') };
    drawnSplitButtons.add(second);
  `);
  const first = press(run);
  const second = run('runSplitButton(second, { target: pageTargetOfUrl(location.href) })');
  const itemKeys = context.snapshot.map(row => row.key);
  pending[1]({
    success: true, itemKeys,
    batch: { success: false, items: itemKeys.map(() => ({
      success: false, command_not_sent: true, failure_code: 'deadline_exceeded',
    })) },
  });
  await second;
  const summary = summaryAnchor.summary;
  const badges = context.rows.map(row => row.anchor.badge);
  const announcement = run('failureAnnouncement.children');
  assert.equal(context.secondBody.dataset.phase, 'error');
  assert.equal(context.view.body.dataset.phase, 'busy');
  assert.equal(announcement[0].textContent.startsWith('2 failed'), true);

  pending[0]({ success: true, itemKeys, batch: { success: true, items: itemKeys.map(() => ({ success: true })) } });
  await first;
  assert.equal(context.view.body.dataset.phase, 'done');
  assert.equal(context.secondBody.dataset.phase, 'error');
  assert.equal(summaryAnchor.summary, summary);
  context.rows.forEach((row, index) => assert.equal(row.anchor.badge, badges[index]));
  assert.equal(run('failureAnnouncement.children'), announcement);
});

test('a reply before the next insertion pass cannot change a new query', async () => {
  const { context, finish, run, summaryAnchor } = listPage();
  context.location.href += '?q=changed';
  await finish();
  assert.equal(context.rows[0].control.clicks, 0);
  assert.ok(context.rows.every(row => !row.anchor.badge));
  assert.equal(summaryAnchor.summary, undefined);
  assert.equal(run('failureAnnouncement.children.length'), 0);
});

test('a query change after a native click prevents publication after the frame', async () => {
  const { context, finish, run, summaryAnchor } = listPage();
  let frame;
  context.requestAnimationFrame = callback => { frame = callback; };
  const pending = finish();
  assert.equal(context.rows[0].control.clicks, 1);
  context.location.href += '?q=changed';
  frame();
  await pending;
  assert.ok(context.rows.every(row => !row.anchor.badge));
  assert.equal(summaryAnchor.summary, undefined);
  assert.equal(run('failureAnnouncement.children.length'), 0);
});

test('painting saved results cannot decorate another query before navigation is reconciled', async () => {
  const { context, finish, row, run, summaryAnchor } = listPage();
  await finish();
  const summary = summaryAnchor.summary;
  summary.remove();
  context.rows = context.rows.map(entry => row(entry.key, entry.number));
  context.location.href += '?q=changed';
  run('paintListResults(rows)');
  assert.ok(context.rows.every(entry => !entry.anchor.badge));
  assert.equal(summaryAnchor.summary, summary);
});

test('a reused row loses its old badge and receives the new item verdict', async () => {
  const { context, finish, run } = listPage();
  await finish();
  const [opened, failed] = context.rows;
  const old = opened.anchor.badge;
  opened.key = failed.key;
  opened.number = failed.number;
  context.rows = [opened];
  run('paintListResults(rows)');
  assert.equal(old.isConnected, false);
  assert.equal(opened.anchor.badge.children[1].textContent, 'Failed');
});

test('single and batch alerts put each spoken part in its own block', async () => {
  const single = page(async () => ({ success: false, error: 'lost' }));
  await press(single.run);
  const blocks = harness => Array.from(harness.run('failureAnnouncement.children'), node => [node.tag, node.textContent]);
  assert.deepEqual(blocks(single), [
    ['div', 'Could not confirm whether the command ran'], ['div', 'Check the terminal first.'],
  ]);

  const batch = listPage();
  batch.items[1].failure_code = 'repo_directory_unusable';
  const copy = await batch.finish();
  assert.deepEqual(blocks(batch), [
    ['div', copy.title], ['div', copy.causeTitle], ['div', copy.action],
  ]);
});

for (const { label, second, kind, showsTitles } of [
  { label: 'different causes', second: { failure_code: 'repo_directory_unusable', command_not_sent: true }, kind: 'multiple', showsTitles: true },
  { label: 'an unknown row', second: { failure_code: 'app_reply_lost' }, kind: 'unknown', showsTitles: true },
  { label: 'one shared cause', second: { failure_code: 'terminal_missing', command_not_sent: true, terminal_name: 'Rex' }, kind: 'shared', showsTitles: false },
]) {
  test(`failed row shows its reason only when the summary does not cover it: ${label}`, async () => {
    const { context, run, items, finish, row } = listPage();
    Object.assign(items[0], {
      success: false, failure_code: 'terminal_missing', command_not_sent: true, terminal_name: 'Rex',
    });
    items[1] = { ...second, key: items[1].key, success: false };
    await finish();
    assert.equal(run('listResultSummary(listRun.items, listRun.refusal, listRun.repaired).kind'), kind);

    const title = 'Could not find Rex on this Mac';
    const verify = () => {
      const badge = context.rows[0].anchor.badge;
      assert.equal(badge.textContent.startsWith('Failed'), true);
      assert.equal(badge.textContent.includes(title), showsTitles);
      const action = badge.title.split('\n')[2];
      assert.ok(action);
      assert.ok(!badge.textContent.includes(action));
      assert.equal(badge.attributes.role, 'img');
      assert.equal(badge.attributes['aria-label'], `Failed. ${title}. ${action}`);
      const sibling = context.rows[1].anchor.badge;
      assert.equal(sibling.textContent.includes('The configured repository folder is unusable'), kind === 'multiple');
      if (kind === 'unknown') assert.equal(sibling.textContent, 'Unconfirmed');
      return badge;
    };

    const initial = verify();
    run('paintListResults(rows)');
    assert.equal(verify(), initial);
    context.rows = context.rows.map(entry => row(entry.key, entry.number));
    run('paintListResults(rows)');
    assert.notEqual(verify(), initial);
  });
}

test('a shared list cause follows selection guidance with its remedy', async () => {
  const remedy = 'Open a cmux window, then press the button again.';
  for (const [changed, selection] of [
    [false, 'Narrowed the selection to the failed rows (1).'],
    [true, 'Select only the failed rows first.'],
  ]) {
    const { context, finish, items } = listPage();
    Object.assign(items[1], { failure_code: 'terminal_unreachable', terminal_name: 'cmux' });
    if (changed) context.rows[1].control.checked = false;
    assert.equal((await finish()).action, selection + ' ' + remedy);
    items[0] = { ...items[1], key: items[0].key };
    assert.equal((await finish()).action, remedy);
  }
});

test('a settings remedy keeps the selection guidance and shows the settings button', async () => {
  const { context, finish, items, summaryAnchor } = listPage();
  context.rows[1].control.checked = false;
  Object.assign(items[1], { failure_code: 'terminal_missing', terminal_name: 'Rex' });
  const copy = await finish();
  assert.equal(copy.action, 'Select only the failed rows first.');
  assert.equal(copy.causeTitle, 'Could not find Rex on this Mac');
  assert.equal(copy.settings, true);
  const descendants = node => [node, ...node.children.flatMap(descendants)];
  assert.ok(descendants(summaryAnchor.summary).some(node => node.tag === 'button' && /settings/i.test(node.textContent)));
});

test('a note whose reply is lost still shows uncertainty after a fragment change', async () => {
  let reply;
  const { run, context, Element } = page(() => new Promise(resolve => { reply = resolve; }));
  context.view.caret = new Element('button');
  context.view.before = [];
  const sent = run('openNotePopover(view); notePopover.input.value = "draft"; submitNote(notePopover)');
  context.location.href += '#issuecomment-20';
  reply({ success: false, failure_code: 'app_reply_lost' });
  await sent;
  assert.match(run('notePopover.status.textContent'), /Could not confirm whether the command ran/);
});

test('a list note shows its summary even when a changed search suppresses row results', async () => {
  const { run, context, Element, summaryAnchor } = listPage();
  let reply;
  context.chrome.runtime.sendMessage = () => new Promise(resolve => { reply = resolve; });
  context.view.caret = new Element('button');
  context.view.before = [];
  const sent = run('Object.assign(view, { list: true, kind: "pr-list", action: LIST_BATCH_ACTION }); openNotePopover(view); notePopover.input.value = "draft"; submitNote(notePopover)');
  context.location.href += '?q=changed';
  reply({ success: true, itemKeys: context.snapshot.map(row => row.key), batch: {
    success: false, items: [{ success: true }, { success: false, failure_code: 'app_reply_lost' }],
  } });
  await sent;
  assert.deepEqual(run('notePopover.status.children').map(child => child.textContent), [
    '1 opened, 1 unconfirmed', 'Check the terminal first.',
  ]);
  assert.equal(summaryAnchor.summary, undefined);
});

test('native repair rereads the row key before every click', async () => {
  const { context, items, finish, row, run } = listPage();
  const third = row('o/r/pr/9', '9');
  context.rows.push(third);
  context.snapshot.push({ key: third.key });
  items[2] = { ...items[1], key: third.key };
  items[1] = { key: items[1].key, success: true };
  const [first, recycled] = context.rows;
  first.control.click = () => {
    first.control.checked = false;
    recycled.key = 'o/r/pr/10';
    recycled.number = '10';
  };
  await finish();
  assert.equal(recycled.control.checked, true);
  assert.equal(recycled.control.clicks, 0);
  assert.equal(run('listRun.repaired'), false);
});

test('fragment navigation keeps an existing notice and one deferred by a note', async () => {
  const { run, context, Element } = page(async () => ({ success: false, error: 'legacy' }));
  await press(run);
  const notice = run('failureNotice.root');
  context.location.href += '#first';
  run('onUrlChange()');
  assert.equal(run('failureNotice?.root'), notice);
  context.view.caret = new Element('button');
  context.view.before = [];
  context.document.removeEventListener = context.window.removeEventListener = () => {};
  run('openNotePopover(view)');
  await press(run);
  context.location.href += '-second';
  run('onUrlChange(); closeNotePopover()');
  assert.match(run('failureNotice.root.textContent'), /Could not confirm/);
});

const trustedClick = { isTrusted: true, detail: 0, preventDefault() {}, stopPropagation() {} };

test('held Enter does not dismiss the lost-reply notice and send the command again', async () => {
  let sent = 0;
  const { run, context, focused } = page(async () => {
    sent++;
    return { success: false, error: 'lost reply', failure_code: 'app_reply_lost' };
  });
  context.timers = [];
  run(`
    setTimeout = callback => timers.push(callback);
    splitButton(view.body, { command: 'echo test' }, 0, view);
  `);
  await context.view.body.events.click(trustedClick);
  await new Promise(resolve => setImmediate(resolve));
  const close = focused();
  assert.ok(close);
  const repeatEnter = async button => {
    let prevented = false;
    button.events.keydown?.({
      key: 'Enter', repeat: true, stopPropagation() {},
      preventDefault() { prevented = true; },
    });
    if (!prevented) await button.events.click(trustedClick);
  };
  await repeatEnter(close);
  context.timers.forEach(callback => callback());
  await repeatEnter(focused());
  assert.equal(sent, 1);
  assert.equal(focused(), close);
  assert.equal(run('failureNotice.root').children[2], close);
});

test('returning to native selection keeps opened rows unchecked after a list run', async () => {
  const { run, context, Element } = listPage({ native: false });
  for (const row of context.rows) {
    const native = Object.assign(new Element('input'), { checked: true, clicks: 0 });
    native.getAttribute = () => null;
    native.click = () => { native.clicks++; native.checked = !native.checked; };
    row.nativeCheckboxes = [native];
    row.element.contains = node => node === row.control || node === native;
  }
  context.chrome.runtime.sendMessage = async () => ({
    success: true, itemKeys: context.snapshot.map(row => row.key), batch: {
      success: false, items: [{ success: true }, { success: false, failure_code: 'deadline_exceeded', command_not_sent: true }],
    },
  });
  run("Object.assign(view, { kind: 'pr-list', list: true, action: LIST_BATCH_ACTION })");
  await press(run);
  assert.equal(context.rows[0].control.checked, false);
  run("listSelectionState = { kind: 'pr', mode: 'owned', rows }; syncListSelectionControls('pr', rows, 'native')");
  assert.deepEqual(context.rows.map(row => row.nativeCheckboxes[0].checked), [false, true]);
  assert.deepEqual(context.rows.map(row => row.nativeCheckboxes[0].clicks), [1, 0]);
});

test('clicking a second button caret dismisses the first notice before note Escape', async () => {
  const { run, context, Element, focused } = page(async () => ({ success: false, error: 'lost reply' }));
  await press(run, true);
  context.other = { ...context.view, index: 1, before: [], body: new Element('button') };
  run("other.caret = createNoteCaret(other, 'filled')");
  context.other.caret.events.click(trustedClick);
  assert.equal(run('failureNotice'), null);
  run('notePopover.root').events.keydown({
    key: 'Escape', isComposing: false, preventDefault() {}, stopPropagation() {},
  });
  assert.equal(run('notePopover'), null);
  assert.equal(focused(), context.other.caret);
});

const opened = { success: true };
const unsent = { success: false, command_not_sent: true, failure_code: 'deadline_exceeded' };

for (const [name, outcome, expected] of [
  ['one cause', { items: [opened, unsent] }, ['1 opened, 1 failed', 'Time ran out before the command was sent']],
  ['multiple causes', { items: [unsent, { ...unsent, failure_code: 'terminal_missing', terminal_name: 'Rex' }] }, ['2 failed']],
  ['unknown', { items: [opened, { success: false, failure_code: 'app_reply_lost' }] }, ['1 opened, 1 unconfirmed', 'Check the terminal first.']],
  ['whole refusal', { success: false, command_not_sent: true, failure_code: 'app_unreachable' }, ['Could not open Pull Tab', 'Open Pull Tab manually, then press the button again.']],
]) {
  for (const change of ['painted rows', 'a newer run', 'a changed search']) {
    test(`a list note shows the same result for ${name} with ${change}`, async () => {
      const { run, context, Element, summaryAnchor } = listPage();
      const pending = [];
      context.chrome.runtime.sendMessage = () => new Promise(resolve => pending.push(resolve));
      context.view.caret = new Element('button');
      context.view.before = [];
      context.secondBody = new Element('button');
      const first = run(`
        Object.assign(view, { list: true, kind: 'pr-list', action: LIST_BATCH_ACTION });
        const second = { ...view, body: secondBody, index: 1 };
        openNotePopover(view);
        notePopover.input.value = 'draft';
        submitNote(notePopover);
      `);
      const reply = (index, items) => pending[index]({
        success: true, itemKeys: context.snapshot.map(row => row.key), batch: { success: false, items },
      });
      if (change === 'a newer run') {
        const newer = run('runSplitButton(second, { target: pageTargetOfUrl(location.href) })');
        reply(1, [unsent, opened]);
        await newer;
      } else if (change === 'a changed search') {
        context.location.href += '?q=changed';
      }
      if (outcome.items) reply(0, outcome.items);
      else pending[0](outcome);
      await first;
      if (change === 'a newer run') {
        assert.deepEqual(context.rows.map(row => row.anchor.badge.textContent), ['Failed', 'Opened']);
      } else if (change === 'a changed search') {
        assert.ok(context.rows.every(row => !row.anchor.badge));
        assert.equal(summaryAnchor.summary, undefined);
      } else if (outcome.items) {
        assert.ok(context.rows.every(row => row.anchor.badge));
      }
      assert.deepEqual(run('notePopover.status.children').map(child => child.textContent), expected);
    });
  }
}

test('all page kinds put an options can before their configured buttons', () => {
  const { run } = page(async () => ({ success: true }));
  for (const kind of ['pr', 'issue', 'pr-list', 'issue-list', 'repo']) {
    const group = run(`createButtonGroup('${kind}', [{ config: { face: 'Open', label: 'Description' }, index: 0 }])`);
    assert.equal(group.attributes.role, 'group');
    assert.equal(group.attributes['aria-label'], 'Pull Tab');
    assert.equal(group.children[0].className, 'terminal-options-can');
    assert.equal(group.children[1].attributes['aria-label'], 'Open');
  }
});

test('the can sends only trusted clicks and anchors failures on itself', async () => {
  const messages = [];
  const { run } = page(async message => {
    messages.push(message.action);
    return { success: false };
  });
  const can = run("createButtonGroup('pr', []).children[0]");
  await can.events.click({ isTrusted: false });
  assert.deepEqual(messages, []);
  await can.events.click({ isTrusted: true, detail: 1, preventDefault() {}, stopPropagation() {} });
  assert.deepEqual(messages, ['open_options']);
  assert.equal(run('failureAnchor(failureNotice.identity)'), can);
});

test('the page and replica can geometry matches the canonical asset', () => {
  const { run } = page(async () => undefined);
  const expected = fs.readFileSync(path.join(__dirname, '../docs/assets/extension-icon.svg'), 'utf8').trim();
  const serialize = node => {
    const attributes = Object.entries(node.attributes).map(([key, value]) => ` ${key}="${value}"`).join('');
    return node.children.length
      ? `<${node.tag}${attributes}>${node.children.map(serialize).join('')}</${node.tag}>`
      : `<${node.tag}${attributes}/>`;
  };
  assert.equal(serialize(run('createCanIcon(document)')), expected);
});

test('phase overlays preserve the face and accessible name on text and emoji buttons', async () => {
  for (const [face, description, name] of [['Checkout', 'Switch branch', 'Checkout'], ['📂', '', '📂'], ['📂', 'Open folder', 'Open folder']]) {
    let finish;
    const { run, context } = page(() => new Promise(resolve => { finish = resolve; }));
    context.config = { face, label: description, command: 'echo test' };
    const button = run("createCommandButton(config, 0, 'pr')");
    const [faceNode, phaseNode] = button.children;
    const click = button.events.click({ isTrusted: true, detail: 1, preventDefault() {}, stopPropagation() {} });
    assert.equal(button.dataset.phase, 'busy');
    assert.equal(faceNode.textContent, face);
    assert.equal(button.attributes['aria-label'], name);
    assert.equal(phaseNode.attributes['aria-hidden'], 'true');
    assert.equal(phaseNode.textContent, '⏳');
    finish({ success: true });
    await click;
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(button.dataset.phase, 'done');
    assert.equal(phaseNode.textContent, '✅');
    assert.equal(faceNode.textContent, face);
    assert.equal(button.attributes['aria-label'], name);
  }
});

test('modern and legacy PRs, issues, both lists and the repository mount one group at their anchor', async () => {
  for (const kind of ['pr', 'legacy-pr', 'issue', 'pr-list', 'issue-list', 'repo']) {
    const { run, context, Element } = page(async () => ({ success: true }));
    const parent = new Element('div');
    const anchor = new Element('a');
    const copy = new Element('button');
    const tooltip = new Element('span');
    const legacy = kind === 'legacy-pr';
    const actual = legacy ? 'pr' : kind;
    const route = { pr: '/pull/7', issue: '/issues/7', 'pr-list': '/pulls', 'issue-list': '/issues', repo: '' }[actual];
    context.location.href = 'https://github.com/o/r' + route;
    run('onUrlChange()');
    anchor.parentElement = parent;
    anchor.closest = name => name === '.head-ref' && legacy ? anchor : null;
    copy.matches = () => legacy;
    anchor.nextElementSibling = copy;
    anchor.nextSibling = copy;
    parent.append(anchor, copy, tooltip);
    parent.insertBefore = (node, before) => parent.children.splice(before ? parent.children.indexOf(before) : parent.children.length, 0, node);
    for (const node of [anchor, copy]) node.insertAdjacentElement = (_, group) => parent.children.splice(parent.children.indexOf(node) + 1, 0, group);
    context.document.querySelector = selector => {
      if (selector.includes('terminal-button-group')) return parent.children.find(node => node.isConnected && node.dataset.kind === actual);
      if (selector.includes('header-state')) return anchor;
      if (selector.includes('banner')) return { querySelector: () => anchor };
      return null;
    };
    context.document.querySelectorAll = selector => {
      if (selector === '.terminal-button-group') return parent.children.filter(node => node.dataset.kind);
      if (selector === 'h1') return [anchor];
      if (selector.includes('BranchName')) return [anchor, anchor];
      return [];
    };
    anchor.offsetWidth = anchor.offsetHeight = 10;
    anchor.compareDocumentPosition = () => 4;
    context.Node = { DOCUMENT_POSITION_FOLLOWING: 4 };
    context.getComputedStyle = () => ({ overflowX: 'hidden' });
    context.row = { element: new Element('div'), ownedCheckbox: Object.assign(new Element('input'), { checked: false }) };
    run("loadButtonConfigs = async () => [{ face: 'Open', label: 'Description', command: 'echo hi' }]; readListRows = () => [row];");
    const insertion = {
      pr: 'tryInsertPRButtons(pageGeneration)',
      issue: 'tryInsertIssueButtons(pageGeneration)',
      repo: 'tryInsertRepoButtons(pageTargetOfUrl(location.href), pageGeneration)',
      'pr-list': "tryInsertListButtons('pr-list', pageGeneration)",
      'issue-list': "tryInsertListButtons('issue-list', pageGeneration)",
    }[actual];
    let completeOldRead;
    context.waitForOldConfig = () => new Promise(resolve => { completeOldRead = resolve; });
    run('const freshConfig = loadButtonConfigs; loadButtonConfigs = waitForOldConfig');
    const oldInsertion = run(insertion);
    assert.equal(typeof completeOldRead, 'function', kind);
    context.location.href = 'https://github.com/o/other' + route;
    run('onUrlChange(); loadButtonConfigs = freshConfig');
    completeOldRead([{ face: 'Old', label: 'Old page', command: 'echo old' }]);
    await oldInsertion;
    assert.equal(parent.children.some(node => node.dataset.kind === actual), false, kind);
    await Promise.all([run(insertion), run(insertion)]);
    const groups = parent.children.filter(node => node.dataset.kind === actual);
    assert.equal(groups.length, 1, kind);
    assert.equal(parent.children.indexOf(groups[0]), actual === 'pr' ? (legacy ? 2 : 3) : 1, kind);
    const [can] = groups[0].children;
    can.events.focus();
    const tip = run('canTooltip.tip');
    assert.equal(tip.attributes['aria-hidden'], 'true');
    can.events.blur();
    assert.equal(tip.isConnected, false);
    can.events.mouseenter();
    const navigationTip = run('canTooltip.tip');
    context.location.href = 'https://github.com/';
    run('onUrlChange()');
    assert.equal(groups[0].isConnected, false);
    assert.equal(navigationTip.isConnected, false);
  }
});


test('the can tooltip dismisses on Escape, scrolling and anchor removal', async () => {
  const { run, documentEvents, windowEvents } = page(async () => ({ success: true }));
  const can = run("createOptionsCan('repo')");
  for (const dismiss of [
    () => documentEvents.keydown.forEach(listener => listener({ key: 'Escape' })),
    () => windowEvents.scroll.forEach(listener => listener({})),
    async () => { can.remove(); await run("location.href = 'https://github.com/'; insertButtons()"); },
  ]) {
    can.events.mouseenter();
    const tip = run('canTooltip.tip');
    await dismiss();
    assert.equal(tip.isConnected, false);
    assert.equal(run('canTooltip'), null);
  }
});

test('synchronous invalidation and rejected opening both show a notice under the can', async () => {
  for (const send of [
    () => { throw new Error('Extension context invalidated.'); },
    async () => { throw new Error('opening failed'); },
  ]) {
    const { run } = page(send);
    const can = run("createOptionsCan('repo')");
    await can.events.click({ isTrusted: true, detail: 1, preventDefault() {}, stopPropagation() {} });
    assert.equal(run('failureAnchor(failureNotice.identity)'), can);
    assert.match(run('failureNotice.root.textContent'), /Reload the page/);
  }
});

test('the note shows its stored inputs as an ordered text list before the editor', () => {
  const { run, context, Element } = page(async () => ({ success: true }));
  context.view.caret = new Element('button');
  context.view.before = ['!one <b>', '!two'];
  run('openNotePopover(view)');
  const popover = run('notePopover');
  const [before, row] = popover.root.children;
  const [heading, list] = before.children;
  assert.equal(list.tag, 'ol');
  assert.equal(list.attributes['aria-labelledby'], heading.id);
  assert.deepEqual(list.children.map(item => item.textContent), context.view.before);
  assert.equal(row.children[0], popover.input);
  assert.equal(popover.send.disabled, true);
  assert.match(popover.root.style.maxHeight, /^\d+px$/);
});

const trustedPress = { isTrusted: true, detail: 1, preventDefault() {}, stopPropagation() {} };

test('list dispatch captures the rows selected at press time', async () => {
  const { run, context } = listPage();
  const sent = [];
  let complete;
  context.chrome.runtime.sendMessage = message => {
    assert.equal(run('pressReads'), 1);
    sent.push(message);
    return new Promise(resolve => { complete = resolve; });
  };
  run("Object.assign(view, { kind: 'pr-list', list: true, action: LIST_BATCH_ACTION })");
  run('let pressReads = 0; const readAtPress = readSelectedListRows; readSelectedListRows = (...args) => { pressReads++; return readAtPress(...args); };');
  const pending = press(run);
  context.rows[0].control.checked = false;
  assert.equal(sent.length, 1);
  assert.deepEqual(Array.from(sent[0].selected, row => row.key), ['o/r/pr/7', 'o/r/pr/8']);
  complete({ success: true, itemKeys: ['o/r/pr/7', 'o/r/pr/8'], batch: { success: true, items: [{ success: true }, { success: true }] } });
  await pending;
  assert.equal(sent.length, 1);
});

test('a running drawing, its caret and its send control follow the current PR', async () => {
  let complete;
  const { run, context } = page(() => new Promise(resolve => { complete = resolve; }));
  const group = run("createCommandButton({face:'Review', label:'Review', command:'claude'}, 0, 'pr')");
  const [button, caret] = group.children;
  button.events.click(trustedPress);
  assert.equal(button.disabled, true);
  assert.equal(caret.disabled, true);
  context.location.href = 'https://github.com/o/r/pull/8';
  run('repaintSplitButtons()');
  assert.equal(button.disabled, false);
  assert.equal(caret.disabled, false);
  caret.events.click(trustedPress);
  run("notePopover.input.value = 'note'; syncNoteSend(notePopover)");
  assert.equal(run('notePopover.send.disabled'), false);
  context.location.href = 'https://github.com/o/r/pull/7';
  run('repaintSplitButtons()');
  assert.equal(button.dataset.phase, 'busy');
  assert.equal(caret.disabled, true);
  assert.equal(run('notePopover.send.disabled'), true);
  complete({ success: true });
  await new Promise(resolve => setImmediate(resolve));
});

test('only note-capable buttons have a caret and only stored inputs have a list', () => {
  const { run } = page(async () => ({ success: true }));
  assert.equal(run("createCommandButton({face:'Open',command:'echo test'},0,'pr').tag"), 'button');
  const split = run("createCommandButton({face:'Open',command:'claude'},0,'pr')");
  split.children[1].events.click(trustedPress);
  assert.equal(run('notePopover.root.children.length'), 2);
  assert.equal(run("notePopover.root.children.some(node => node.className === 'terminal-note-before')"), false);
});

test('the open note repositions on resize and disconnects when its buttons are removed', () => {
  const { run, context } = page(async () => ({ success: true }));
  let observation;
  context.ResizeObserver = class {
    constructor(callback) { this.callback = callback; observation = this; }
    observe(node) { this.node = node; }
    disconnect() { this.disconnected = true; }
  };
  const group = run("createButtonGroup('pr', [{config:{face:'Open',command:'claude'},index:0}])");
  const caret = group.children[1].children[1];
  caret.events.click(trustedPress);
  const root = run('notePopover.root');
  assert.equal(observation.node, root);
  root.style.left = 'unplaced';
  observation.callback();
  assert.notEqual(root.style.left, 'unplaced');
  context.document.querySelectorAll = selector => selector === '.terminal-button-group' ? [group] : [];
  run('removeInsertedButtons()');
  assert.equal(run('notePopover'), null);
  assert.equal(root.isConnected, false);
  assert.equal(observation.disconnected, true);
});

test('failed and unconfirmed detail runs clear the announcement and show distinct markers', async () => {
  for (const [failure, expected, glyph] of [
    [{ success: false, command_not_sent: true, failure_code: 'deadline_exceeded' }, 'error', '❌'],
    [{ success: false, failure_code: 'app_reply_lost' }, 'unknown', '⚠️'],
  ]) {
    const { run } = page(async () => failure);
    const button = run("createCommandButton({face:'Open',command:'echo test'},0,'pr')");
    button.events.click(trustedPress);
    assert.notEqual(run('phaseAnnouncement.textContent'), '');
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(button.dataset.phase, expected);
    assert.equal(button.children[1].textContent, glyph);
    assert.equal(run('phaseAnnouncement.textContent'), '');
  }
});

test('list markers prioritize a known failure, then an unconfirmed row, then success', async () => {
  const opened = { success: true };
  const unknown = { success: false };
  const failed = { success: false, command_not_sent: true, failure_code: 'deadline_exceeded' };
  for (const [items, expected] of [[[unknown, failed], 'error'], [[opened, unknown], 'unknown'], [[opened, opened], 'done']]) {
    const { run, context } = listPage();
    context.chrome.runtime.sendMessage = async () => ({
      success: true,
      itemKeys: context.snapshot.map(row => row.key),
      batch: { success: items.every(item => item.success), items },
    });
    const button = run("createCommandButton({face:'Open',command:'echo test'},0,'pr-list')");
    button.events.click(trustedPress);
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(button.dataset.phase, expected);
    assert.equal(run('phaseAnnouncement.textContent'), '');
  }
});

test('a successful marker clears its status announcement when it expires', async () => {
  const { run, context } = page(async () => ({ success: true }));
  const timers = [];
  context.setTimeout = (callback, delay) => timers.push({ callback, delay });
  const button = run("createCommandButton({face:'Open',command:'echo test'},0,'pr')");
  button.events.click(trustedPress);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(button.dataset.phase, 'done');
  assert.notEqual(run('phaseAnnouncement.textContent'), '');
  timers.find(timer => timer.delay === 1500).callback();
  assert.equal(button.dataset.phase, '');
  assert.equal(run('phaseAnnouncement.textContent'), '');
});

test('repository crumb flex alignment is restored when its group is removed', async () => {
  const { run, context, Element } = page(async () => ({ success: true }));
  const crumb = new Element('li');
  crumb.style.setProperty('display', 'block');
  crumb.style.setProperty('align-items', 'start', 'important');
  const link = new Element('a');
  link.closest = selector => selector === 'li' ? crumb : null;
  context.document.querySelector = selector => selector.includes('banner') ? { querySelector: () => link } : null;
  context.document.querySelectorAll = selector => selector === '.terminal-button-group' ? crumb.children : [];
  run("loadButtonConfigs = async () => [{face:'Open',command:'echo ok'}]");
  await run('tryInsertRepoButtons(pageTargetOfUrl(location.href), pageGeneration)');
  assert.equal(crumb.style.getPropertyValue('display'), 'flex');
  assert.equal(crumb.style.getPropertyValue('align-items'), 'center');
  run('removeInsertedButtons()');
  assert.equal(crumb.children[0].isConnected, false);
  assert.equal(crumb.style.getPropertyValue('display'), 'block');
  assert.equal(crumb.style.getPropertyValue('align-items'), 'start');
  assert.equal(crumb.style.getPropertyPriority('align-items'), 'important');
});

test('list selection count follows delegated clicks, redraw, and the execution snapshot', async () => {
  for (const native of [false, true]) {
    const { run, context, documentEvents, row } = listPage({ native });
    const tasks = [];
    context.setTimeout = callback => { tasks.push(callback); };
    context.rows.forEach(entry => { entry.control.checked = false; });
    let group = run("createButtonGroup('pr-list', [{config:{face:'Open',command:'echo ok'},index:0}])");
    context.document.querySelector = selector => selector.includes('terminal-button-group') ? group : null;
    const count = () => group.children.at(-1);
    assert.equal(count().attributes.role, 'status');
    assert.equal(count().attributes['aria-live'], 'polite');
    assert.equal(count().textContent, '');
    const click = update => {
      const control = context.rows[0].control;
      control.matches = () => true;
      for (const listener of documentEvents.click) listener({ target: control });
      update();
      while (tasks.length) tasks.shift()();
    };
    click(() => { context.rows[0].control.checked = true; });
    assert.equal(count().textContent, '1 selected');
    context.rows[1].control.checked = true;
    await run("tryInsertListButtons('pr-list', pageGeneration)");
    assert.equal(count().textContent, '2 selected');
    click(() => { context.rows.forEach(entry => { entry.control.checked = false; }); });
    assert.equal(count().textContent, '');
    context.rows = Array.from({ length: 26 }, (_, index) => row(`o/r/pr/${index + 1}`, String(index + 1)));
    click(() => {});
    assert.equal(count().textContent, '26 selected');
    const unchangedNode = count();
    let writes = 0;
    Object.defineProperty(unchangedNode, 'textContent', { get: () => '26 selected', set: () => { writes++; } });
    await run("tryInsertListButtons('pr-list', pageGeneration)");
    assert.equal(writes, 0);
    context.rows.slice(1).forEach(entry => { entry.control.checked = false; });
    group.remove();
    group = run("createButtonGroup('pr-list', [{config:{face:'Open',command:'echo ok'},index:0}])");
    assert.equal(count().textContent, '1 selected');
    click(() => { context.rows[1].control.checked = true; });
    assert.equal(count().textContent, '2 selected');
    let dispatch;
    context.chrome.runtime.sendMessage = async message => {
      dispatch = [count().textContent, message.selected.length];
      return {
        success: true,
        itemKeys: Array.from(message.selected, entry => entry.key),
        batch: { success: false, items: [
          { success: true },
          { success: false, command_not_sent: true, failure_code: 'deadline_exceeded' },
        ] },
      };
    };
    group.children[1].events.click(trustedPress);
    await new Promise(resolve => setImmediate(resolve));
    assert.deepEqual(dispatch, ['2 selected', 2]);
    assert.equal(count().textContent, '1 selected');
    context.document.querySelectorAll = selector => selector === '.terminal-button-group' ? [group] : [];
    context.location.href = 'https://github.com/o/r/issues';
    run('onUrlChange()');
    assert.equal(group.isConnected, false);
  }
});
