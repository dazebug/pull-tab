const assert = require('node:assert/strict');
const { test } = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { catalogueBackend } = require('./chrome-messages.js');

function page(sendMessage) {
  let focused;
  class Element {
    constructor(tag) {
      this.tag = tag;
      this.children = [];
      this.dataset = {};
      this.style = {};
      this.events = {};
      this.isConnected = true;
      this.textContent = '';
    }

    replaceChildren(...nodes) { this.children = nodes; }
    prepend(...nodes) { this.children.unshift(...nodes); }
    append(...nodes) { this.children.push(...nodes); }
    setAttribute(name, value) { (this.attributes ??= {})[name] = value; }
    removeAttribute() {}
    addEventListener(type, listener) { this.events[type] = listener; }
    getBoundingClientRect() { return { left: 50, bottom: 60, width: 348 }; }
    focus() { focused = this; }
    remove() { this.isConnected = false; }
    replaceWith(node) { this.replacement = node; }
  }
  const body = new Element('body');
  const context = vm.createContext({
    document: { body, documentElement: { clientWidth: 900 }, createElement: tag => new Element(tag), createElementNS: (namespace, tag) => new Element(tag), addEventListener() {} },
    window: { scrollX: 0, scrollY: 0, addEventListener() {} },
    location: { href: 'https://github.com/o/r/pull/7' },
    history: {}, MutationObserver: class { observe() {} },
    chrome: { runtime: { sendMessage }, i18n: { getMessage: catalogueBackend('en') } },
    console: { error() {} }, URL, TextEncoder, setInterval() {}, setTimeout() {},
    view: { body: new Element('button'), kind: 'pr', index: 0, shown: 'fingerprint', phases: { busy: '⏳', error: '❌' }, delays: { error: 2000 } },
  });
  for (const name of ['i18n.js', 'defaults.js', 'layout.js', 'content.js']) {
    vm.runInContext(fs.readFileSync(path.join(__dirname, '../extension', name), 'utf8'), context, { filename: name });
  }
  const run = source => vm.runInContext(source, context);
  run("drawnSplitButtons.add(view); view.action = 'execute_command';");
  return { run, context, body, Element, focused: () => focused };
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

test('a failure arriving after navigation leaves no notice', async () => {
  let reply;
  const { run, context } = page(() => new Promise(resolve => { reply = resolve; }));
  const result = press(run);
  context.location.href = 'https://github.com/o/r/pull/8';
  reply({ success: false, error: 'late' });
  await result;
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

test('failure presentation selects warning only for an unknown outcome', () => {
  const { run } = page(async () => undefined);
  assert.equal(run("failurePresentation({ failure_code: 'terminal_error', command_not_sent: true }).glyph"), 'error');
  assert.equal(run("failurePresentation({ failure_code: 'terminal_error' }).glyph"), 'warning');
  assert.equal(run("failurePresentation({ failure_code: 'app_reply_lost', command_not_sent: true }).glyph"), 'warning');
});

test('unsent and unknown notices draw different SVG paths', async () => {
  for (const [proof, glyph] of [[true, 'error'], [undefined, 'warning']]) {
    const { run } = page(async () => ({ success: false, error: 'failure', command_not_sent: proof }));
    await press(run);
    const icon = run('failureNotice.root').children[0];
    assert.equal(icon.tag, 'svg');
    assert.equal(icon.attributes.viewBox, '0 0 16 16');
    assert.equal(icon.children[0].attributes.d, run(`STATUS_GLYPH_PATHS.get('${glyph}')`));
    assert.equal(icon.children[0].attributes['fill-rule'], 'evenodd');
  }
});

function listPage({ native = true, acceptsClick = true } = {}) {
  const harness = page(async () => undefined);
  const { run, context, Element } = harness;
  const summaryAnchor = new Element('div');
  summaryAnchor.before = node => { summaryAnchor.summary = node; };
  function row(key, number) {
    const control = new Element('input');
    control.checked = true;
    control.clicks = 0;
    control.click = () => {
      control.clicks++;
      if (acceptsClick) control.checked = false;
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
  context.document.querySelectorAll = selector => selector.includes('result')
    ? [...context.rows.map(item => item.anchor.badge), summaryAnchor.summary].filter(Boolean) : [];
  context.requestAnimationFrame = callback => callback();
  context.location.href = 'https://github.com/o/r/pulls';
  run(`
    lastUrl = location.href;
    lastTarget = pageTargetOfUrl(location.href);
    readListSelection = () => ({ rows, mode: selectionMode, selected: rows.filter(row => row.control.checked) });
    listSummaryAnchor = () => summaryAnchor;
    listRun = { href: location.href };
  `);
  const items = [{ key: 'o/r/pr/7', success: true }, {
    key: 'o/r/pr/8', success: false, command_not_sent: true, failure_code: 'deadline_exceeded',
  }];
  context.snapshot = context.rows.map(({ key }) => ({ key }));
  context.items = items;
  return { ...harness, row, items, summaryAnchor, finish: () => run("finishListRun(listRun, 'pr-list', snapshot, items)") };
}

test('native selection is clicked once and a refused change never claims selection was repaired', async () => {
  const { finish, context } = listPage({ acceptsClick: false });
  const copy = await finish();
  assert.equal(context.rows[0].control.clicks, 1);
  assert.equal(context.rows[0].control.checked, true);
  assert.match(copy.action, /Press the button again/);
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
  assert.match((await restored.finish()).action, /Time ran out/);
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
  assert.equal(await run("finishListRun(previousRun, 'pr-list', snapshot, items)"), null);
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
  const copy = await refused.run("finishListRun(listRun, 'pr-list', snapshot, [], { failure_code: 'app_unreachable', command_not_sent: true })");
  assert.match(copy.title, /Could not open Pull Tab/);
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

test('the verified deadline action formats its count as a complete message', async () => {
  const { finish } = listPage();
  assert.equal((await finish()).action, 'Time ran out, so only the unsent rows stay selected (1).');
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

test('transition to native clicks only carried selections that are not already checked', () => {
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
  assert.deepEqual(context.rows.map(entry => entry.control.clicks), [1, 0, 0]);
});

test('the latest list button owns badges and summary while an older run settles its own face', async () => {
  const { run, context, Element, summaryAnchor } = listPage();
  const pending = [];
  context.chrome.runtime.sendMessage = () => new Promise(resolve => pending.push(resolve));
  context.secondBody = new Element('button');
  run(`
    Object.assign(view, { list: true, kind: 'pr-list', action: LIST_BATCH_ACTION,
      phases: { busy: 'working', done: 'done', error: 'error' } });
    const second = { ...view, index: 1, body: secondBody };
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
  assert.equal(context.secondBody.textContent, 'error');
  assert.equal(context.view.body.textContent, 'working');
  assert.equal(announcement[0].textContent.startsWith('2 failed'), true);

  pending[0]({ success: true, itemKeys, batch: { success: true, items: itemKeys.map(() => ({ success: true })) } });
  await first;
  assert.equal(context.view.body.textContent, 'done');
  assert.equal(context.secondBody.textContent, 'error');
  assert.equal(summaryAnchor.summary, summary);
  context.rows.forEach((row, index) => assert.equal(row.anchor.badge, badges[index]));
  assert.equal(run('failureAnnouncement.children'), announcement);
});

test('a reply before the next insertion pass cannot change a new query', async () => {
  const { context, finish, run, summaryAnchor } = listPage();
  context.location.href += '?q=changed';
  assert.equal(await finish(), null);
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
  assert.equal(await pending, null);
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
