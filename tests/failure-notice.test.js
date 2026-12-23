const assert = require('node:assert/strict');
const { test } = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { inlineStyle } = require('./style-double.js');
const { catalogueBackend } = require('./chrome-messages.js');

function page(sendMessage, sharedDocument, href = 'https://github.com/o/r/pull/7') {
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
    append(...nodes) { for (const node of nodes) this.insertBefore(node, null); }
    insertBefore(node, before) {
      node.parentNode = this;
      this.children.splice(before ? this.children.indexOf(before) : this.children.length, 0, node);
    }
    appendChild(node) { this.append(node); return node; }
    setAttribute(name, value) { (this.attributes ??= {})[name] = value; }
    getAttribute(name) { return this.attributes?.[name] ?? null; }
    removeAttribute(name) { if (this.attributes) delete this.attributes[name]; }
    addEventListener(type, listener) {
      const previous = this.events[type];
      this.events[type] = previous ? event => { previous(event); return listener(event); } : listener;
    }
    getBoundingClientRect() { return { left: 50, top: 32, bottom: 60, width: 348, height: 28 }; }
    focus() { focused = this; }
    setSelectionRange(start, end) { this.selection = [start, end]; }
    contains(node) { return node === this || this.children.some(child => child.contains?.(node)); }
    remove() {
      this.isConnected = false;
      if (this.parentNode) this.parentNode.children = this.parentNode.children.filter(child => child !== this);
    }
    replaceWith(node) { this.replacement = node; }
  }
  const storageListeners = [];
  const body = sharedDocument?.body ?? new Element('body');
  const documentEvents = {};
  const windowEvents = {};
  const intervals = new Set(), timers = new Set(), observers = new Set();
  let nextTimer = 0, now = 0;
  const deadlines = new Map();
  function advance(ms = 1000) {
    now += ms;
    for (const [id, { callback, due }] of deadlines) if (due <= now) {
      deadlines.delete(id);
      timers.delete(id);
      callback();
    }
  }
  const schedule = set => () => { set.add(++nextTimer); return nextTimer; };
  const unbind = events => (type, listener) => {
    events[type] = (events[type] ?? []).filter(candidate => candidate !== listener);
  };
  const bind = events => (type, listener, options) => {
    (events[type] ??= []).push(listener);
    options?.signal?.addEventListener('abort', () => {
      unbind(events)(type, listener);
    }, { once: true });
  };
  const context = vm.createContext({
    document: sharedDocument ?? { body, dispatchEvent(event) { for (const listener of documentEvents[event.type] ?? []) listener(event); }, get activeElement() { return focused; }, set activeElement(node) { focused = node; }, querySelector: () => null, querySelectorAll: () => [], documentElement: Object.assign(new Element('html'), { clientWidth: 900, clientHeight: 700 }), createElement: tag => new Element(tag), createElementNS: (namespace, tag) => new Element(tag), addEventListener: bind(documentEvents), removeEventListener: unbind(documentEvents) },
    window: { scrollX: 0, scrollY: 0, addEventListener: bind(windowEvents), removeEventListener: unbind(windowEvents) },
    location: { href },
    history: {}, MutationObserver: class { observe() { observers.add(this); } disconnect() { observers.delete(this); } },
    IntersectionObserver: class { constructor(callback) { this.callback = callback; }
      observe(target) { this.callback([{ target, intersectionRatio: context.outsideViewport ? 0 : 1 }]); }
      unobserve() {} disconnect() {} takeRecords() { return []; } },
    ResizeObserver: class { observe() { observers.add(this); } disconnect() { observers.delete(this); } },
    chrome: { storage: { onChanged: { addListener: fn => storageListeners.push(fn) } }, runtime: { id: 'test-extension', sendMessage }, i18n: { getMessage: catalogueBackend('en') } },
    console: { error() {}, warn() {} }, URL, TextEncoder, AbortController, Event, setInterval: schedule(intervals), setTimeout(callback, delay) {
      const id = schedule(timers)();
      deadlines.set(id, { callback, due: now + delay });
      return id;
    },
    clearInterval: id => intervals.delete(id), clearTimeout: id => { timers.delete(id); deadlines.delete(id); },
    view: { body: new Element('button'), kind: 'pr', index: 0, shown: 'fingerprint', phases: { busy: '⏳', error: '❌' }, delays: { error: 2000 } },
  });
  for (const name of ['i18n.js', 'defaults.js', 'layout.js', 'content.js']) {
    vm.runInContext(fs.readFileSync(path.join(__dirname, '../extension', name), 'utf8'), context, { filename: name });
  }
  const run = source => vm.runInContext(source, context);
  run.advance = advance;
  run("drawnSplitButtons.add(view); view.action = 'execute_command';");
  return { run, advance, context, body, Element, storageListeners, documentEvents, windowEvents, intervals, timers, observers, focused: () => focused };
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

test('a same-URL button redraw closes a note whose caret was removed', async () => {
  const { run, context } = page(async () => undefined);
  const old = run("createCommandButton({face:'Review', command:'claude'}, 0, 'pr')");
  old.children[1].events.click(trustedClick);
  const root = run('notePopover.root');
  run("notePopover.input.value = 'draft'");
  old.children.forEach(node => node.remove());
  const replacement = run("createCommandButton({face:'Review', command:'claude'}, 0, 'pr')");
  context.document.querySelector = () => null;
  await run('insertButtons()');
  assert.equal(context.location.href, 'https://github.com/o/r/pull/7');
  assert.equal(root.isConnected, false);
  assert.equal(run('notePopover'), null);
  replacement.children[1].events.click(trustedClick);
  assert.equal(run('notePopover.input.value'), 'draft');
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

test('invalidated context settles real buttons and refuses to open a note', async () => {
  const fail = () => { throw new Error('Extension context invalidated.'); };
  for (const scenario of ['detail', 'list', 'caret', 'pending list']) {
    const list = scenario.includes('list');
    const { run, context, summaryAnchor } = list ? listPage() : page(fail);
    let reject;
    context.chrome.runtime.sendMessage = scenario === 'pending list'
      ? () => new Promise((_, rejectReply) => { reject = rejectReply; }) : fail;
    const group = run(`createButtonGroup('${list ? 'pr-list' : 'pr'}', [{config:{face:'Review',command:'claude'},index:0}])`);
    context.document.querySelector = () => group;
    if (list) context.rows[1].control.checked = false;
    const [button, caret] = group.children[1].children;
    if (scenario === 'pending list') button.events.click(trustedClick);
    context.chrome.i18n.getMessage = fail;
    context.chrome.runtime.id = undefined;
    if (scenario === 'caret') caret.events.click(trustedClick);
    else if (scenario === 'pending list') reject(new Error('Extension context invalidated.'));
    else button.events.click(trustedClick);
    await new Promise(resolve => setImmediate(resolve));
    assert.notEqual(button.dataset.phase, 'busy', scenario);
    assert.equal(run('notePopover'), null, scenario);
    const notice = scenario === 'pending list' ? summaryAnchor.summary : run('failureNotice?.root');
    assert.match(notice?.textContent ?? '', scenario === 'pending list' ? /Check the terminal first/ : /was updated/, scenario);
  }
});

test('an open note retains its draft and shows the same typed failure inline', async () => {
  let announcementAtSend;
  const { run } = page(async () => {
    announcementAtSend = run('failureAnnouncement.textContent');
    return {
      success: false, error: 'refusal', failure_code: 'terminal_missing',
      terminal_name: 'Rex', command_not_sent: true,
    };
  });
  const [, caret] = run("createCommandButton({face:'A',command:'claude'},0,'pr')").children;
  caret.events.click(trustedClick);
  const note = run('notePopover');
  note.input.value = 'keep this note';
  await run('submitNote(notePopover, true)');
  assert.equal(note.input.value, 'keep this note');
  const heading = note.status.children[0];
  assert.match(heading.textContent, /find Rex/);
  assert.match(run('failureAnnouncement.textContent'), /find Rex/);
  assert.equal(heading.children[0].children[0].attributes.d, run("STATUS_GLYPH_PATHS.get('error')"));
  assert.equal(run('failureNotice'), null);

  await run('submitNote(notePopover, true)');
  assert.equal(announcementAtSend, '');
  assert.match(run('failureAnnouncement.textContent'), /find Rex/);
  caret.events.click(trustedClick);
  assert.equal(run('failureAnnouncement.textContent'), '');
});

test('an earlier failure survives a second button press without stealing focus', async () => {
  let rejectFirst;
  const { run, context } = page(() => new Promise((_, reject) => { rejectFirst ??= reject; }));
  const first = press(run, true);
  run("const second = { ...view, index: 1, shown: 'another fingerprint' }; runSplitButton(second, { target: pageTargetOfUrl(location.href) });");
  context.document.activeElement = {};
  rejectFirst(new Error('reply lost'));
  await first;
  assert.ok(run('failureNotice'));
  assert.equal(run('failureNotice.keyboard'), false);
});

for (const dismissWith of ['pointer', 'right', 'control', 'middle', 'Escape', 'send', 'rerun', 'unknown rerun', 'pointer caret', 'keyboard caret', 'known caret', 'other']) {
  test(`a deferred keyboard failure respects note dismissal by ${dismissWith}`, async () => {
    let reply;
    let requests = 0;
    const { run, context, body, Element, documentEvents, focused } =
      page(() => {
        requests++;
        return reply ? Promise.resolve({ success: true }) : new Promise(resolve => { reply = resolve; });
      });
    const tasks = [];
    const schedule = context.setTimeout;
    context.setTimeout = (fn, delay) => { if (!delay) tasks.push(fn); else return schedule(fn, delay); };
    const same = run("const sameNode = createCommandButton({face:'A',command:'claude'},0,'pr'); view = commandViews.get(sameNode); sameNode");
    const pending = press(run, true);
    const [other, caret] = run("createCommandButton({face:'Review',command:'claude --review'},1,'pr')").children;
    caret.events.click(trustedClick);
    const note = run('notePopover');
    reply(['rerun', 'known caret'].includes(dismissWith)
      ? { success: false, failure_code: 'variable_missing', command_not_sent: true }
      : { success: false, failure_code: 'app_reply_lost' });
    await pending;
    assert.equal(run('failureNotice'), null);

    if (['pointer', 'right', 'control', 'middle'].includes(dismissWith)) {
      const target = body.appendChild(new Element('a'));
      const button = dismissWith === 'right' ? 2 : dismissWith === 'middle' ? 1 : 0;
      const pointer = { target, pointerId: 1, button, buttons: [1, 4, 2][button],
        ctrlKey: dismissWith === 'control', isPrimary: true };
      documentEvents.pointerdown.forEach(listener => listener(pointer));
      assert.equal(run('notePopover'), null);
      assert.ok(!body.children.some(node => node.className === 'terminal-failure-notice'));
      assert.ok(focused() === note.input);
      body.focus();
      const end = ['right', 'control'].includes(dismissWith) ? 'contextmenu' : 'pointerup';
      documentEvents[end]?.forEach(listener => listener({ ...pointer, buttons: end === 'pointerup' ? 0 : pointer.buttons }));
      assert.equal(run('failureNotice'), null);
      for (const task of tasks) await task();
      assert.ok(focused() === body);
    } else if (dismissWith.endsWith('caret')) {
      const ownCaret = same.children[1];
      const keyboard = dismissWith === 'keyboard caret';
      ownCaret.focus();
      const click = { ...trustedClick, detail: keyboard ? 0 : 1 };
      if (dismissWith === 'pointer caret') {
        const pointer = { target: ownCaret, pointerId: 1, isPrimary: true, buttons: 1 };
        documentEvents.pointerdown.forEach(listener => listener(pointer));
        documentEvents.pointerup.forEach(listener => listener({ ...pointer, buttons: 0 }));
      }
      ownCaret.events.click(click);
      assert.equal(requests, 1);
      if (dismissWith !== 'known caret') {
        assert.equal(run('notePopover'), null);
        for (const task of tasks) await task();
        assert.ok(run('failureNotice.view') === run('view'));
        assert.match(run('failureAnnouncement.textContent'), /confirm/i);
        run.advance();
        ownCaret.events.click(click);
      }
      assert.ok(run('notePopover.caret') === ownCaret);
      run("notePopover.input.value = 'send this note'");
      await run('submitNote(notePopover)');
      assert.equal(requests, 2);
      return;
    } else if (dismissWith === 'unknown rerun') {
      await press(run, true);
      assert.equal(requests, 1);
      assert.ok(body.contains(run('failureNotice.root')));
      run.advance();
      await press(run, true);
      assert.equal(requests, 2);
      return;
    } else if (dismissWith === 'rerun' || dismissWith === 'other') {
      if (dismissWith === 'rerun') await press(run);
      else await other.events.click(trustedClick);
      await run('tryInsertButton()');
      if (dismissWith === 'rerun') {
        assert.equal(requests, 2);
        assert.equal(run('failureNotice'), null);
        return;
      }
    } else {
      if (dismissWith === 'send') {
        note.input.value = 'note';
        await run('submitNote(notePopover)');
      } else note.root.events.keydown({ ...realClick, key: 'Escape' });
      assert.ok(focused() === caret);
    }
    assert.ok(body.contains(run('failureNotice.root')));
    assert.ok(run('failureAnnouncement.textContent'));
  });
}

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
    const sendingSearch = pageURLIdentity(location.href);
    listRuns.set(sendingSearch, { search: sendingSearch, listKey: listRunKey(lastTarget), kind: lastTarget.kind });
  `);
  const items = [{ key: 'o/r/pr/7', success: true }, {
    key: 'o/r/pr/8', success: false, command_not_sent: true, failure_code: 'deadline_exceeded',
  }];
  context.snapshot = context.rows.map(({ key }) => ({ key }));
  context.items = items;
  return { ...harness, row, items, summaryAnchor, finish: async () => { await run("finishListRun(listRuns.get(sendingSearch), 'pr-list', snapshot, items)"); return run("listRuns.get(sendingSearch)?.copy"); } };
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

test('leaving a search with painted results discards them even on return', async () => {
  const { run, context, finish, summaryAnchor } = listPage();
  await finish();
  const summary = summaryAnchor.summary;
  run('previousRun = listRuns.get(sendingSearch)');
  context.location.href += '?page=2';
  run('onUrlChange()');
  assert.equal(summary.isConnected, false);
  await run("finishListRun(previousRun, 'pr-list', snapshot, items)");
  context.location.href = 'https://github.com/o/r/pulls';
  run('onUrlChange(); paintListResults(rows)');
  assert.equal(run('listRuns.has(sendingSearch)'), false);
  assert.equal(summary.isConnected, false);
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
  await refused.run("finishListRun(listRuns.get(sendingSearch), 'pr-list', snapshot, [], { failure_code: 'app_unreachable', command_not_sent: true })");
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
  await run(`listRuns.set(sendingSearch, { search: sendingSearch });
    finishListRun(listRuns.get(sendingSearch), 'pr-list', snapshot, [], { error: ${JSON.stringify(raw)} })`);
  const descendants = node => [node, ...node.children.flatMap(descendants)];
  assert.ok(descendants(summaryAnchor.summary).some(node => node.tag === 'small' && node.textContent === raw));
});

test('a fragment keeps the list run and a query change closes the note without changing selection', async () => {
  const { context, run, finish } = listPage();
  context.location.href += '#anchor';
  assert.ok(await finish());
  run('onUrlChange()');
  assert.ok(run('listRuns.get(sendingSearch)'));
  run("view.action = LIST_BATCH_ACTION; view.list = true; view.kind = 'pr-list'; view.before = []; view.caret = document.createElement('button'); openNotePopover(view); listSelectionState = { rows: [] };");
  context.location.href = 'https://github.com/o/r/pulls?page=2';
  run('onUrlChange()');
  assert.equal(run('notePopover'), null);
  assert.ok(run('listSelectionState'));
  assert.equal(run('listRuns.has(sendingSearch)'), false);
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

test('a pending list run blocks other bodies, carets and sends until its result is shown', async () => {
  for (const clearSelection of [true, false]) {
    const { run, context, summaryAnchor } = listPage();
    let finish;
    let requests = 0;
    context.chrome.runtime.sendMessage = () => {
      requests++;
      return new Promise(resolve => { finish = resolve; });
    };
    const group = run("createButtonGroup('pr-list', [0,1].map(index => ({config:{face:'Run',command:'claude '+index},index})))");
    const [a] = group.children[1].children;
    const [b, caret] = group.children[2].children;
    caret.events.click(trustedClick);
    run("notePopover.input.value = 'draft'; syncNoteSend(notePopover)");
    a.events.click(trustedClick);
    run("openNotePopover([...drawnSplitButtons].at(-1)); notePopover.input.value = 'draft'; syncNoteSend(notePopover)");
    if (clearSelection) context.rows.forEach(row => { row.control.checked = false; });
    assert.equal(b.disabled, true);
    assert.equal(caret.disabled, true);
    assert.equal(run('notePopover.send.disabled'), true);
    b.events.click(trustedClick);
    await run('submitNote(notePopover)');
    assert.equal(requests, 1);
    finish({ success: false, failure_code: 'app_reply_lost' });
    await new Promise(resolve => setImmediate(resolve));
    assert.match(summaryAnchor.summary.textContent, /Check the terminal first/);
    assert.equal(b.disabled, false);
    assert.equal(caret.disabled, false);
    assert.equal(run('notePopover.send.disabled'), false);
  }
});

test('a reply before reconciliation waits for the sending search without changing selection', async () => {
  const { context, finish, run, summaryAnchor } = listPage();
  context.location.href += '?q=changed';
  await finish();
  assert.equal(context.rows[0].control.clicks, 0);
  assert.ok(context.rows.every(row => !row.anchor.badge));
  assert.equal(summaryAnchor.summary, undefined);
  assert.equal(run('failureAnnouncement.children.length'), 0);
  assert.ok(run('listRuns.get(sendingSearch).copy'));
  run('onUrlChange()');
  context.location.href = 'https://github.com/o/r/pulls';
  run('onUrlChange(); paintListResults(rows)');
  assert.ok(summaryAnchor.summary?.isConnected);
});

test('a query change during native repair defers publication until the sending search returns', async () => {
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
  assert.ok(run('listRuns.get(sendingSearch).copy'));
  run('onUrlChange()');
  context.location.href = 'https://github.com/o/r/pulls';
  run('onUrlChange(); paintListResults(rows)');
  assert.ok(summaryAnchor.summary?.isConnected);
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
    assert.equal(run('listResultSummary(listRuns.get(sendingSearch).items, listRuns.get(sendingSearch).refusal, listRuns.get(sendingSearch).repaired).kind'), kind);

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

test('a changed search suppresses the list note summary and the draft stays available', async () => {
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
  assert.equal(run('notePopover'), null);
  assert.equal(summaryAnchor.summary, undefined);
  assert.equal(run('failureAnnouncement.textContent'), '');
  run('openNotePopover(view)');
  assert.equal(run('notePopover.input.value'), 'draft');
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
  assert.equal(run('listRuns.get(sendingSearch).repaired'), false);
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
  run.advance();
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
    const { run, context, Element, storageListeners } = page(async () => ({ success: true }));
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
    context.row = { element: new Element('div'), nativeCheckboxes: [], ownedCheckbox: Object.assign(new Element('input'), { checked: false }) };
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
    const original = groups[0].children[1];
    const count = groups[0].children[2];
    run("loadButtonConfigs = async () => [{ face: 'Updated', label: 'Updated description', command: 'echo newer' }]");
    const [changed] = storageListeners;
    assert.equal(typeof changed, 'function', kind);
    await changed({ [run(`BUTTON_KINDS['${actual}'].storageKey`)]: {} }, 'sync');
    assert.equal(groups[0].children[0], can, kind);
    assert.notEqual(groups[0].children[1], original, kind);
    assert.equal(groups[0].children[1].textContent, 'Updated', kind);
    assert.equal(groups[0].children[2], count, kind);
    can.matches = selector => selector === ':focus' && context.document.activeElement === can;
    context.document.activeElement = can;
    can.events.focus();
    const tip = run('nameTip.tip');
    assert.equal(tip.attributes['aria-hidden'], 'true');
    context.document.activeElement = context.document.body;
    can.events.blur();
    assert.equal(tip.isConnected, false);
    can.events.mouseenter();
    const navigationTip = run('nameTip.tip');
    context.location.href = 'https://github.com/';
    run('onUrlChange()');
    assert.equal(groups[0].isConnected, false);
    assert.equal(navigationTip.isConnected, false);
  }
});

test('scroll repositions the focused command name tip without dismissing it', () => {
  const { run, context, windowEvents } = page();
  const button = run("createCommandButton({face:'Full command name',command:'echo ok'},0,'pr')");
  button.matches = selector => selector === ':focus-visible';
  button.children[0].scrollWidth = 100;
  button.children[0].clientWidth = 50;
  context.document.activeElement = button;
  button.events.focus();
  const tip = run('nameTip.tip');
  assert.equal(tip.style.top, '66px');

  button.getBoundingClientRect = () => ({ left: 80, top: 120, bottom: 148 });
  windowEvents.scroll.forEach(listener => listener({}));
  assert.equal(tip.isConnected, true);
  assert.equal(run('nameTip.tip'), tip);
  assert.equal(tip.style.left, '80px');
  assert.equal(tip.style.top, '86px');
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
    const tip = run('nameTip.tip');
    await dismiss();
    assert.equal(tip.isConnected, false);
    assert.equal(run('nameTip.tip'), null);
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

test('repository buttons follow the private lock or fall back to the repository link', async () => {
  for (const isPrivate of [true, false]) {
    const { run, context, Element } = page();
    const banner = new Element('header');
    const linkCrumb = new Element('li');
    const link = new Element('a');
    link.setAttribute('href', '/o/r');
    link.closest = selector => selector === 'li' ? linkCrumb : null;
    linkCrumb.append(link);
    banner.append(linkCrumb);

    const lockCrumb = new Element('li');
    const lock = new Element('svg');
    lock.className = 'octicon-lock';
    lock.closest = selector => selector === 'li' ? lockCrumb : null;
    lockCrumb.append(lock);
    if (isPrivate) banner.append(lockCrumb);
    banner.querySelector = selector => banner.children.flatMap(crumb => crumb.children).find(node =>
      selector === `${node.tag}.${node.className}` || selector === `${node.tag}[href="${node.attributes?.href}"]`);
    context.document.querySelector = selector => selector.includes('banner') ? banner : null;
    run("loadButtonConfigs = async () => [{face:'Open',command:'echo ok'}]");

    await run('tryInsertRepoButtons(pageTargetOfUrl(location.href), pageGeneration)');

    const [expectedCrumb, anchor] = isPrivate ? [lockCrumb, lock] : [linkCrumb, link];
    const groups = banner.children.flatMap(crumb => crumb.children).filter(node => node.dataset.kind === 'repo');
    assert.equal(groups.length, 1);
    assert.equal(expectedCrumb.children[expectedCrumb.children.indexOf(anchor) + 1], groups[0],
      isPrivate ? 'the group directly follows the lock' : 'the group directly follows the link');
  }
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
  const [group] = crumb.children;
  run('removeInsertedButtons()');
  assert.equal(group.isConnected, false);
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

test('list note closes after partial, refused, unconfirmed and successful runs', async () => {
  const opened = { success: true };
  const failed = { success: false, command_not_sent: true, failure_code: 'terminal_missing', terminal_name: 'Rex' };
  for (const [scenario, items, marker, summary] of [
    ['partial', [opened, failed, failed], 'error', /1 opened, 2 failed.*Rex/s],
    ['empty', null, 'error', /Select/],
    ['over cap', null, 'error', /25/],
    ['rejected', null, 'error', /Could not open Pull Tab/],
    ['unknown', [opened, opened, { success: false }], 'unknown', /2 opened, 1 unconfirmed/],
    ['success', [opened, opened, opened], 'done', null],
  ]) {
    const { run, context, row, focused, summaryAnchor } = listPage();
    context.rows.push(row('o/r/pr/9', '9'));
    if (scenario === 'empty') context.rows.forEach(entry => { entry.control.checked = false; });
    if (scenario === 'over cap') {
      context.rows = Array.from({ length: 26 }, (_, i) => row(`o/r/pr/${i + 1}`, String(i + 1)));
    }
    let finish;
    let sent = 0;
    context.chrome.runtime.sendMessage = () => {
      sent++;
      return new Promise(resolve => { finish = resolve; });
    };
    const split = run("createCommandButton({face:'Run',command:'claude',claudeInputs:['!first','!second']},0,'pr-list')");
    const [button, caret] = split.children;
    caret.events.click(trustedClick);
    const popover = run('notePopover');
    assert.deepEqual(popover.root.children[0].children[1].children.map(item => item.textContent), ['!first', '!second']);
    popover.input.value = 'draft';
    const pending = run('submitNote(notePopover)');
    if (scenario === 'empty' || scenario === 'over cap') {
      assert.equal(sent, 0);
    } else {
      assert.equal(popover.input.readOnly, true);
      assert.equal(popover.send.textContent, '⏳');
      finish(items ? {
        success: true, itemKeys: context.rows.map(entry => entry.key),
        batch: { success: marker === 'done', items },
      } : { success: false, command_not_sent: true, failure_code: 'app_unreachable' });
    }
    await pending;
    assert.equal(run('notePopover'), null, scenario);
    assert.equal(focused(), caret, scenario);
    assert.equal(button.dataset.phase, marker);
    if (summary) assert.match(summaryAnchor.summary.textContent, summary);
    else assert.equal(summaryAnchor.summary, undefined);
    run.advance();
    caret.events.click(trustedClick);
    assert.equal(run('notePopover.input.value'), marker === 'done' ? '' : 'draft');
  }
});

test('a stable row whose contents changed gets one fresh unchecked box', () => {
  const { run, context, Element, row } = listPage({ native: false });
  for (const entry of context.rows) {
    entry.element.children = [entry.control];
    entry.element.contains = node => entry.element.children.includes(node);
    entry.element.insertBefore = node => entry.element.children.unshift(node);
  }
  run("listSelectionState = {kind:'pr-list', rows, mode:'owned'}");
  const group = run("createButtonGroup('pr-list', [])");
  context.document.querySelector = () => group;
  const [first, second] = context.rows;
  first.element.children = [];
  first.control.remove();
  first.ownedCheckbox = null;
  run("syncListSelectionControls('pr-list', rows, 'owned')");
  const replacement = first.element.children[0];
  assert.ok(replacement);
  assert.equal(replacement.checked, false);
  assert.equal(second.element.children[0], second.control);
  assert.equal(second.control.checked, true);
  first.control = replacement;
  run("refreshListSelectionCount('pr-list', document.querySelector())");
  assert.equal(group.children.at(-1).textContent, '1 selected');
  run("syncListSelectionControls('pr-list', rows, 'owned'); syncListSelectionControls('pr-list', rows, 'owned')");
  assert.deepEqual(first.element.children, [replacement]);
});

test('an unexpected exception after start releases the page and drawing locks', async () => {
  const { run } = listPage();
  const split = run("createCommandButton({face:'Run',command:'claude'},0,'pr-list')");
  run("announceButtonPhase = () => { throw new Error('unexpected'); };");
  await assert.rejects(split.children[0].events.click(trustedClick), /unexpected/);
  assert.equal(split.children[0].dataset.phase, '');
  assert.equal(split.children[0].disabled, false);
  assert.equal(split.children[1].disabled, false);
  assert.equal(run('[...listRuns.values()].filter(run => run.pending).length'), 0);
});

test('a list stays locked across X to Y to X and preserves a draft written after the reply', async () => {
  const { run, context, summaryAnchor } = listPage();
  const replies = [];
  context.chrome.runtime.sendMessage = () => new Promise(resolve => replies.push(resolve));
  const group = run("createButtonGroup('pr-list', [0,1].map(index => ({config:{face:'Run',command:'claude'},index})))");
  const [a, aCaret] = group.children[1].children;
  const [b, bCaret] = group.children[2].children;
  aCaret.events.click(trustedClick);
  run("notePopover.input.value = 'old draft'");
  const first = run('submitNote(notePopover)');
  run('closeNotePopover()');
  context.location.href += '?q=Y';
  run('onUrlChange()');
  assert.equal(a.dataset.phase, 'busy');
  assert.equal(aCaret.disabled, true);
  aCaret.events.click(trustedClick);
  assert.equal(run('notePopover'), null);
  context.location.href = 'https://github.com/o/r/pulls';
  run('onUrlChange()');
  assert.ok(b.disabled && bCaret.disabled && aCaret.disabled);
  await b.events.click(trustedClick);
  assert.equal(replies.length, 1);
  context.location.href = 'https://github.com/o/r/issues';
  run('onUrlChange()');
  const issue = run("createCommandButton({face:'Run',command:'echo ok'},0,'issue-list')");
  assert.equal(issue.disabled, false);
  context.location.href = 'https://github.com/o/r/pulls?q=Y';
  run('onUrlChange()');
  replies[0]({ success: false, failure_code: 'app_reply_lost' });
  await first;
  assert.equal(b.disabled, false);
  assert.equal(bCaret.disabled, false);
  assert.equal(aCaret.disabled, false);
  assert.equal(summaryAnchor.summary, undefined);
  aCaret.events.click(trustedClick);
  run.advance();
  aCaret.events.click(trustedClick);
  run("notePopover.input.value = 'new draft'; closeNotePopover()");
  aCaret.events.click(trustedClick);
  assert.equal(run('notePopover.input.value'), 'new draft');
});

test('all stale-page press paths show the same reload notice before validation', async () => {
  for (const scenario of [0, 26, 1, 'invalid note', 'valid note', 'detail']) {
    const detail = scenario === 'detail';
    const note = typeof scenario === 'string' && !detail;
    const { run, context, row, summaryAnchor } = detail ? page() : listPage();
    let sent = 0;
    context.chrome.runtime.sendMessage = () => { sent++; throw new Error('Extension context invalidated.'); };
    if (!detail && !note) context.rows = Array.from({ length: Math.max(scenario, 1) }, (_, i) => row(`o/r/pr/${i + 1}`, String(i + 1)));
    if (scenario === 0) context.rows[0].control.checked = false;
    const split = run(`createCommandButton({face:'Run',command:'claude'},0,'${detail ? 'pr' : 'pr-list'}')`);
    const [button, caret] = split.children;
    const draft = scenario === 'invalid note' ? 'review {repo}' : 'review this';
    if (note) {
      caret.events.click(trustedClick);
      run('notePopover').input.value = draft;
    }
    context.chrome.runtime.id = undefined;
    context.chrome.i18n.getMessage = () => { throw new Error('Extension context invalidated.'); };
    if (note) {
      await run('submitNote(notePopover)');
      assert.equal(run('notePopover.input.value'), draft);
    } else await button.events.click(trustedClick);
    assert.match(run(note ? 'notePopover.status.textContent' : 'failureNotice?.root.textContent') ?? '', /was updated/, String(scenario));
    assert.equal(button.dataset.phase, '');
    assert.equal(sent, 0);
    assert.equal(summaryAnchor?.summary, undefined);
  }
});

for (const [owner, slot] of [['another', 2], ['its own', 1]]) {
  test(`keyboard execution closes ${owner} button note and preserves its draft`, async () => {
    const { run, context, summaryAnchor } = listPage();
    context.chrome.runtime.sendMessage = async () => ({ success:false, failure_code:'app_reply_lost' });
    const group = run("createButtonGroup('pr-list', [0,1].map(index => ({config:{face:'Run',command:'claude'},index})))");
    const [a] = group.children[1].children;
    const [, caret] = group.children[slot].children;
    caret.events.click(trustedClick);
    run("notePopover.input.value = 'draft'");
    await a.events.click({ ...trustedClick, detail: 0 });
    assert.equal(run('notePopover'), null);
    assert.match(summaryAnchor.summary.textContent, /Check the terminal first/);
    run.advance();
    caret.events.click(trustedClick);
    assert.equal(run('notePopover.input.value'), 'draft');
  });
}

for (const [outcome, roundTrip] of [['opened', false], ['lost', true], ['mixed', true]]) {
  test(`list result ${outcome} paints and speaks only in the sending search`, async () => {
    const { run, context, summaryAnchor } = listPage();
    let reply;
    context.chrome.runtime.sendMessage = () => new Promise(resolve => { reply = resolve; });
    const button = run("createCommandButton({face:'Open',command:'echo ok'},0,'pr-list')");
    const from = context.location.href;
    const pending = button.events.click(trustedClick);
    context.location.href += '?q=other';
    run('onUrlChange()');
    if (roundTrip) {
      context.location.href = from;
      run('onUrlChange()');
    }
    const opened = { success: true };
    const unknown = { success: false, failure_code: 'app_reply_lost' };
    const unsent = { success: false, command_not_sent: true, failure_code: 'deadline_exceeded' };
    reply(outcome === 'lost' ? unknown : {
      success: true, itemKeys: context.rows.map(row => row.key),
      batch: { success: outcome === 'opened', items: outcome === 'opened' ? [opened, opened] : [unsent, unknown] },
    });
    await pending;
    if (!roundTrip) {
      assert.equal(button.dataset.phase, '');
      assert.equal(button.disabled, false);
      assert.ok(context.rows.every(row => !row.anchor.badge));
      assert.equal(run('failureAnnouncement.textContent'), '');
      context.location.href = from;
      run('onUrlChange(); paintListResults(rows)');
    }
    const spoken = run('failureAnnouncement.children');
    assert.match(run('failureAnnouncement.textContent'), outcome === 'opened' ? /2 opened/ : /Check the terminal first/);
    if (outcome !== 'lost') assert.ok(context.rows.every(row => row.anchor.badge?.isConnected));
    if (outcome !== 'opened') assert.ok(summaryAnchor.summary?.isConnected);
    run('paintListResults(rows)');
    assert.equal(run('failureAnnouncement.children'), spoken);
    run.advance();
    context.location.href += '?q=other';
    run('onUrlChange()');
    context.location.href = from;
    run('onUrlChange(); paintListResults(rows)');
    assert.ok(context.rows.every(row => !row.anchor.badge?.isConnected));
    assert.ok(!summaryAnchor.summary?.isConnected);
    assert.equal(button.dataset.phase, '');
    assert.equal(button.disabled, false);
    assert.equal(run('failureAnnouncement.textContent'), '');
  });
}

test('a list run starting before URL reconciliation keeps its summary', async () => {
  const { run, context, summaryAnchor } = listPage();
  context.location.href += '?q=new';
  context.chrome.runtime.sendMessage = async () => ({ success:false, failure_code:'app_reply_lost' });
  const button = run("createCommandButton({face:'Open',command:'echo ok'},0,'pr-list')");
  await button.events.click(trustedClick);
  assert.ok(summaryAnchor.summary?.isConnected);
  assert.match(run('failureAnnouncement.textContent'), /Check the terminal first/);
});

test('a stale can opened from the keyboard closes the note and shows its notice immediately', async () => {
  const { run, context } = page();
  const group = run("createButtonGroup('pr', [{config:{face:'Review',command:'claude'},index:0}])");
  const [can, split] = group.children;
  const caret = split.children[1];
  caret.events.click(trustedClick);
  run("notePopover.input.value = 'draft'");
  const view = run('notePopover.view');
  context.viewToReopen = view;
  context.chrome.runtime.sendMessage = () => { throw new Error('Extension context invalidated.'); };
  context.chrome.runtime.id = undefined;
  await can.events.click(trustedClick);
  assert.equal(run('notePopover'), null);
  assert.match(run('failureNotice?.root.textContent') ?? '', /Reload the page/);
  run('openNotePopover(viewToReopen)');
  assert.equal(run('notePopover.input.value'), 'draft');
});

test('the result marker blocks a repeat only in the search that sent it', async () => {
  const { run, context } = listPage();
  let requests = 0;
  context.chrome.runtime.sendMessage = async message => {
    requests++;
    return {
      success: true, itemKeys: Array.from(message.selected, row => row.key),
      batch: { success: true, items: [{ success: true }, { success: true }] },
    };
  };
  const button = run("createCommandButton({face:'Open',command:'echo ok'},0,'pr-list')");
  await button.events.click(trustedClick);
  assert.equal(button.dataset.phase, 'done');
  await button.events.click(trustedClick);
  assert.equal(requests, 1);
  context.location.href += '?q=other';
  assert.equal(button.dataset.phase, 'done', 'the drawing has not caught up with the URL');
  await button.events.click(trustedClick);
  assert.equal(requests, 2);
});

for (const scenario of ['PR reply after issue send', 'PR reply before issue send']) {
  test(`unseen list results survive ${scenario}`, async () => {
    const { run, context, row, summaryAnchor } = listPage();
    const requests = [];
    context.chrome.runtime.sendMessage = message => new Promise(resolve => requests.push({ message, resolve }));
    const from = context.location.href;
    const first = run("createCommandButton({face:'Open',command:'echo ok'},0,'pr-list')").events.click(trustedClick);
    const sameList = scenario === 'two PR searches';
    const other = sameList ? from + '?q=other' : 'https://github.com/o/r/issues';
    context.location.href = other;
    run('onUrlChange()');
    const originalRows = context.rows;
    context.rows = [row(sameList ? 'o/r/pr/9' : 'o/r/issue/9', '9')];
    const reply = (index, items) => requests[index].resolve({
      success: true, itemKeys: Array.from(requests[index].message.selected, item => item.key),
      batch: { success: items.every(item => item.success), items },
    });
    const unknown = { success: false, failure_code: 'app_reply_lost' };
    if (scenario !== 'PR reply after issue send') {
      reply(0, [unknown, unknown]);
      await first;
    }
    const second = run(`createCommandButton({face:'Open',command:'echo ok'},0,'${sameList ? 'pr-list' : 'issue-list'}')`).events.click(trustedClick);
    assert.equal(requests.length, 2);
    if (scenario === 'PR reply after issue send') {
      reply(0, [unknown, unknown]);
      await first;
    }
    const otherRows = context.rows;
    context.location.href = from;
    context.rows = originalRows;
    run('onUrlChange(); paintListResults(rows)');
    assert.match(run('failureAnnouncement.textContent'), /2 unconfirmed/);
    assert.match(summaryAnchor.summary.textContent, /Check the terminal first/);
    assert.ok(originalRows.every(item => item.anchor.badge?.isConnected));
    const spoken = run('failureAnnouncement.children');
    run('paintListResults(rows)');
    assert.equal(run('failureAnnouncement.children'), spoken);

    reply(1, [{ success: true }]);
    await second;
    context.location.href = other;
    context.rows = otherRows;
    run('onUrlChange(); paintListResults(rows)');
    assert.match(run('failureAnnouncement.textContent'), /1 opened/);
    assert.match(otherRows[0].anchor.badge.textContent, /Opened/);
    const nextSpoken = run('failureAnnouncement.children');
    run('paintListResults(rows)');
    assert.equal(run('failureAnnouncement.children'), nextSpoken);
  });
}

test('a refusal marker belongs to its own execution, not the previous search result', async () => {
  const { run, context, summaryAnchor } = listPage();
  const original = context.location.href;
  context.rows[1].control.checked = false;
  let reply;
  context.chrome.runtime.sendMessage = () => new Promise(resolve => { reply = resolve; });
  const button = run("createCommandButton({face:'Open',label:'Open the selection',command:'echo ok'},0,'pr-list')");
  const pending = button.events.click(trustedClick);
  const other = original + '?q=other';
  context.location.href = other;
  run('onUrlChange()');
  reply({ success: true, itemKeys: [context.rows[0].key], batch: { success: true, items: [{ success: true }] } });
  await pending;
  context.rows[0].control.checked = false;
  await button.events.click(trustedClick);
  assert.equal(button.dataset.phase, 'error');
  assert.match(summaryAnchor.summary.textContent, /Select at least one row/);
  context.location.href = original;
  run('onUrlChange(); paintListResults(rows)');
  assert.equal(button.dataset.phase, '');
  assert.equal(button.title, 'Open the selection');
  assert.equal(button.disabled, false);
  assert.match(context.rows[0].anchor.badge.textContent, /Opened/);
  assert.equal(summaryAnchor.summary.isConnected, false);
  context.location.href = other;
  run('onUrlChange(); paintListResults(rows)');
  assert.equal(button.dataset.phase, '');
  assert.ok(!summaryAnchor.summary?.isConnected);
  assert.equal(run("shownPhase({ list: true, kind: 'pr-list', index: 99 })"), null);
});

function mountSavedGroup(harness, kind, configs) {
  const { run, context, storageListeners } = harness;
  context.configs = configs;
  const group = run(`configuredGroup('${kind}', configs)`);
  context.document.querySelector = selector => selector.includes(`data-kind="${kind}"`) ? group : null;
  run('loadButtonConfigs = async () => configs');
  return {
    group,
    views() {
      return group.children.filter(node => node.className?.includes('terminal-command-button')
        || node.className === 'terminal-split-btn');
    },
    change: configs => {
      const oldValue = context.configs;
      context.configs = configs;
      return storageListeners[0]({ [run(`BUTTON_KINDS['${kind}'].storageKey`)]: { oldValue, newValue: configs } }, 'sync');
    },
  };
}

const savedButton = (name, command = `claude --${name}`) => ({ face: name, label: name, command });
const realClick = { isTrusted: true, detail: 1, preventDefault() {}, stopPropagation() {} };

test('a newer storage read wins, a failed read keeps the group, and identical values keep the controls', async () => {
  const pageHarness = page(async () => ({ success: true }));
  const { run, context, storageListeners } = pageHarness;
  const mount = mountSavedGroup(pageHarness, 'pr', [savedButton('a')]);
  let finishOld;
  context.oldRead = () => new Promise(resolve => { finishOld = resolve; });
  run('loadButtonConfigs = oldRead');
  const old = mount.change([savedButton('b')]);
  await Promise.resolve();
  run('loadButtonConfigs = async () => configs');
  await mount.change([savedButton('c')]);
  const [current] = mount.views();
  finishOld([savedButton('b')]);
  await old;
  assert.equal(mount.views()[0], current);
  await mount.change([savedButton('c')]);
  await storageListeners[0]({ [run('BUTTON_KINDS.repo.storageKey')]: {} }, 'sync');
  assert.equal(mount.views()[0], current);
  run('loadButtonConfigs = async () => null');
  await mount.change([savedButton('d')]);
  assert.equal(mount.views()[0], current);
  run('loadButtonConfigs = async () => configs');
  await run('insertButtons()');
  assert.match(mount.views()[0].textContent, /d/);
});

test('redraw preserves a run across reorder and anchors failures by fingerprint or the can', async () => {
  for (const mode of ['reorder', 'edit', 'delete']) {
    let reply;
    let requests = 0;
    const harness = page(() => { requests++; return new Promise(resolve => { reply = resolve; }); });
    const { run, context } = harness;
    const a = savedButton('a'), b = savedButton('b');
    const mount = mountSavedGroup(harness, 'pr', [a, b]);
    const [body] = mount.views()[0].children;
    const pending = body.events.click(realClick);
    await mount.change(mode === 'reorder' ? [b, a] : mode === 'edit' ? [savedButton('c'), b] : [b]);
    const expected = mode === 'reorder' ? mount.views()[1].children[0] : mount.group.children[0];
    if (mode === 'reorder') assert.equal(expected.dataset.phase, 'busy');
    reply({ success: false, error: 'rejected', failure_code: 'terminal_error', command_not_sent: true });
    await pending;
    assert.equal(requests, 1);
    context.expected = expected;
    assert.equal(run('failureAnchor(failureNotice.identity, failureNotice.kind) === expected'), true);
    if (mode === 'reorder') assert.equal(expected.dataset.phase, 'error');
  }
});

test('an open stale note closes on refusal, preserves its draft and anchors by the old fingerprint', async () => {
  for (const reorder of [false, true]) {
    const harness = page(async () => ({ success: false, error: 'stale', failure_code: 'button_changed', command_not_sent: true }));
    const { run } = harness;
    const a = savedButton('a'), b = savedButton('b');
    const mount = mountSavedGroup(harness, 'pr', [a, b]);
    const original = mount.views()[0];
    original.children[1].events.click(realClick);
    run("notePopover.input.value = 'draft'");
    await mount.change(reorder ? [b, a] : [savedButton('c'), b]);
    assert.equal(mount.views()[0], original);
    await run('submitNote(notePopover)');
    assert.equal(run('notePopover'), null);
    assert.equal(mount.views()[reorder ? 1 : 0].children[0].dataset.phase, '');
    assert.notEqual(mount.views()[0], original);
    const anchor = reorder ? mount.views()[1].children[0] : mount.group.children[0];
    assert.equal(run('failureAnchor(failureNotice.identity, failureNotice.kind)'), anchor);
    assert.match(run('failureNotice.root.textContent'), /buttons have been redrawn/i);
    mount.views()[reorder ? 1 : 0].children[1].events.click(realClick);
    assert.equal(run('notePopover.input.value'), reorder ? 'draft' : '');
    if (!reorder) assert.equal(earlierDraftRow(run('notePopover')).children[1].textContent, 'draft');
  }
});

test('redraw only restores command focus to the same fingerprint', async () => {
  for (const mode of ['reorder', 'changed', 'caret', 'external']) {
    const harness = page(async () => ({ success: true }));
    const a = savedButton('a'), b = savedButton('b'), c = savedButton('c');
    const mount = mountSavedGroup(harness, 'pr', [a, b]);
    const external = new harness.Element('input');
    (mode === 'external' ? external : mount.views()[1].children[mode === 'caret' ? 1 : 0]).focus();
    await mount.change(mode === 'reorder' ? [b, a] : [a, c]);
    assert.equal(harness.focused(), mode === 'external' ? external : mode === 'reorder'
      ? mount.views()[0].children[0] : mount.group.children[0]);
  }
});

test('a saved draft is found after an edit on another PR and a rebuilt header', async () => {
  const harness = page(async () => ({ success: true }));
  const { run, context } = harness;
  const a = savedButton('a'), b = savedButton('b');
  const original = mountSavedGroup(harness, 'pr', [a]);
  original.views()[0].children[1].events.click(realClick);
  run("notePopover.input.value = 'draft for PR 7'; closeNotePopover()");
  context.location.href = 'https://github.com/o/r/pull/8';
  run('onUrlChange()');
  const other = mountSavedGroup(harness, 'pr', [a]);
  await other.change([b]);
  context.location.href = 'https://github.com/o/r/pull/7';
  run('onUrlChange()');
  const rebuilt = mountSavedGroup(harness, 'pr', [b]);
  rebuilt.views()[0].children[1].events.click(realClick);
  assert.equal(run('notePopover.input.value'), '');
  assert.equal(earlierDraftRow(run('notePopover')).children[1].textContent, 'draft for PR 7');
});

test('list refresh keeps selection, count and summary while the replacement waits for the reply', async () => {
  const harness = listPage({ native: false });
  const { run, context, summaryAnchor } = harness;
  const mount = mountSavedGroup(harness, 'pr-list', [savedButton('a')]);
  let reply;
  context.chrome.runtime.sendMessage = () => new Promise(resolve => { reply = resolve; });
  const pending = mount.views()[0].children[0].events.click(realClick);
  const count = mount.group.children.at(-1);
  const summary = summaryAnchor.summary;
  const checks = context.rows.map(item => item.control);
  await mount.change([savedButton('b')]);
  const body = mount.views()[0].children[0];
  assert.equal(body.disabled, true);
  assert.equal(mount.group.children.at(-1), count);
  assert.equal(summaryAnchor.summary, summary);
  assert.ok(checks.every(control => control.checked));
  reply({ success: false, error: 'stale', failure_code: 'button_changed', command_not_sent: true });
  await pending;
  assert.equal(body.disabled, false);
  assert.match(summaryAnchor.summary.textContent, /buttons have been redrawn/i);
  assert.ok(checks.every(control => control.checked));
  assert.equal(run('[...listRuns.values()].filter(record => record.pending).length'), 0);
});

function earlierDraftRow(note) {
  return note.root.children.find(node => node.className === 'terminal-note-earlier' && !node.hidden);
}

async function readDraft(harness, mount, index, write) {
  mount.views()[index].children[1].events.click(realClick);
  const note = harness.run('notePopover');
  const earlier = earlierDraftRow(note);
  const text = note.input.value || earlier?.children[1].textContent || '';
  if (earlier) assert.equal(note.input.value, '');
  if (write !== undefined) {
    if (write === '') earlier?.children[2].events.click(realClick);
    harness.context.draftText = write;
    harness.run('notePopover.input.value = draftText');
  }
  await harness.run('closeNotePopover()');
  return text;
}

async function sendDraft(harness, mount, text) {
  mount.views()[0].children[1].events.click(realClick);
  if (text !== undefined) {
    harness.context.draftText = text;
    harness.run('notePopover.input.value = draftText');
  }
  if (text === undefined) earlierDraftRow(harness.run('notePopover'))?.children[2].events.click(realClick);
  const pending = harness.run('submitNote(notePopover)');
  await harness.run('closeNotePopover()');
  return { pending };
}

test('sending from the Send button keeps focus on the read-only note and ignores held Enter', async () => {
  let reply;
  let sent = 0;
  const harness = page(() => { sent++; return new Promise(resolve => { reply = resolve; }); });
  const { run } = harness;
  const mount = mountSavedGroup(harness, 'pr', [savedButton('a')]);
  mount.views()[0].children[1].events.click(realClick);
  run("notePopover.input.value = 'draft'; syncNoteSend(notePopover); notePopover.send.focus()");
  const note = run('notePopover');
  const pending = note.send.events.click(realClick);
  assert.equal(harness.focused(), note.input);
  assert.equal(note.input.readOnly, true);
  note.input.events.keydown({ key: 'Enter', repeat: true, isTrusted: true, preventDefault() {} });
  reply({ success: false, error: 'failed' });
  await pending;
  note.input.events.keydown({ key: 'Enter', repeat: true, isTrusted: true, preventDefault() {} });
  assert.equal(sent, 1);
  assert.equal(harness.focused(), note.input);
});

test('an unchanged orphan draft can be read from either replacement, but a drawn button keeps its own draft', async () => {
  for (const kind of ['pr', 'pr-list']) {
    const harness = kind === 'pr' ? page() : listPage();
    const [a, b, c] = ['a', 'b', 'c'].map(name => savedButton(name));
    const mount = mountSavedGroup(harness, kind, [a, b]);
    await readDraft(harness, mount, 0, 'A draft');
    await mount.change([b, c]);
    assert.equal(await readDraft(harness, mount, 0), 'A draft');
    assert.equal(await readDraft(harness, mount, 1), 'A draft');
    await mount.change([b, c, a]);
    assert.equal(await readDraft(harness, mount, 0), '');
    assert.equal(await readDraft(harness, mount, 1), '');
    assert.equal(await readDraft(harness, mount, 2), 'A draft');
  }
});

test('two failed sends retain both texts and consuming B reveals A', async () => {
  for (const consume of ['clear', 'send']) {
    const replies = [];
    const harness = page(() => new Promise(resolve => replies.push(resolve)));
    const { run } = harness;
    const mount = mountSavedGroup(harness, 'pr', [savedButton('a')]);
    const first = await sendDraft(harness, mount, 'older');
    await mount.change([savedButton('b')]);
    const second = await sendDraft(harness, mount, 'newer');
    for (const started of [first, second]) {
      replies.shift()({ success: false, error: 'rejected' });
      await started.pending;
    }
    mount.views()[0].children[1].events.click(realClick);
    assert.match(run('failureNotice.root.textContent'), /Could not confirm/i);
    run.advance();
    assert.equal(await readDraft(harness, mount, 0), 'newer');
    if (consume === 'clear') await readDraft(harness, mount, 0, '');
    else {
      const third = await sendDraft(harness, mount);
      replies.shift()({ success: true });
      await third.pending;
    }
    assert.equal(await readDraft(harness, mount, 0), 'older');
    assert.equal(run('notePopover'), null);
  }
});

test('a failure on a duplicate fingerprint stays under the pressed button', async () => {
  const harness = page(async () => ({ success: false, error: 'rejected' }));
  const a = savedButton('a');
  const mount = mountSavedGroup(harness, 'pr', [a, a]);
  const pressed = mount.views()[1].children[0];
  await pressed.events.click(realClick);
  assert.equal(harness.run('failureAnchor(failureNotice.identity, failureNotice.kind, failureNotice.view)'), pressed);
});

test('a note sent before redraw clears on success and moves after failure', async () => {
  for (const success of [false, true]) {
    let reply;
    const harness = page(() => new Promise(resolve => { reply = resolve; }));
    const { run } = harness;
    const mount = mountSavedGroup(harness, 'pr', [savedButton('a')]);
    mount.views()[0].children[1].events.click(realClick);
    run("notePopover.input.value = 'in flight'");
    const pending = run('submitNote(notePopover)');
    await mount.change([savedButton('b')]);
    await run('closeNotePopover()');
    mount.views()[0].children[1].events.click(realClick);
    assert.equal(run('notePopover.input.value'), '');
    reply(success ? { success: true } : { success: false, error: 'rejected' });
    await pending;
    assert.equal(run('notePopover.input.value'), '');
    await run('closeNotePopover()');
    assert.equal(await readDraft(harness, mount, 0), success ? '' : 'in flight');
  }
});

test('a stale list note keeps its draft and selection with the refusal in the summary', async () => {
  const harness = listPage();
  const { run, context, summaryAnchor } = harness;
  context.chrome.runtime.sendMessage = async () => ({
    success: false, error: 'stale', failure_code: 'button_changed', command_not_sent: true,
  });
  const mount = mountSavedGroup(harness, 'pr-list', [savedButton('a')]);
  const [original] = mount.views();
  original.children[1].events.click(realClick);
  run("notePopover.input.value = 'draft'");
  await mount.change([savedButton('b')]);
  await mount.change([savedButton('c')]);
  assert.equal(mount.views()[0], original);
  await run('submitNote(notePopover, true)');
  assert.equal(harness.focused(), mount.group.children[0]);
  assert.equal(run('notePopover'), null);
  assert.equal(run('failureNotice'), null);
  assert.match(summaryAnchor.summary.textContent, /buttons have been redrawn/i);
  assert.ok(context.rows.every(item => item.control.checked && item.control.clicks === 0));
  mount.views()[0].children[1].events.click(realClick);
  assert.equal(run('notePopover.input.value'), '');
  assert.equal(earlierDraftRow(run('notePopover')).children[1].textContent, 'draft');
});

test('saving on another search preserves the list lock and defers the result to the sending search', async () => {
  const harness = listPage({ native: false });
  const { context, run, summaryAnchor } = harness;
  const a = savedButton('a');
  const mount = mountSavedGroup(harness, 'pr-list', [a]);
  let reply;
  let requests = 0;
  context.chrome.runtime.sendMessage = () => {
    requests++;
    return new Promise(resolve => { reply = resolve; });
  };
  const sendingSearch = context.location.href;
  const pending = mount.views()[0].children[0].events.click(realClick);
  context.location.href += '?q=elsewhere';
  await mount.change([savedButton('b'), a]);
  const replacement = mount.views()[1].children[0];
  assert.equal(replacement.dataset.phase, 'busy');
  assert.ok(mount.views().every(node => node.children[0].disabled));
  await mount.views()[0].children[0].events.click(realClick);
  assert.equal(requests, 1);
  reply({ success: false, error: 'sheet unavailable', failure_code: 'app_reply_lost' });
  await pending;
  assert.equal(replacement.dataset.phase, '');
  assert.equal(summaryAnchor.summary, undefined);
  assert.equal(run('failureAnnouncement.children.length'), 0);
  context.location.href = sendingSearch;
  await run('insertButtons()');
  assert.match(summaryAnchor.summary.textContent, /Check the terminal first/);
  const announcement = run('failureAnnouncement');
  assert.ok(announcement.children.length > 0);
  announcement.replaceChildren();
  await run('insertButtons()');
  assert.equal(announcement.children.length, 0);
});

test('all-opened rows absent on return get a visible success summary', async () => {
  const { run, context, row, summaryAnchor } = listPage();
  const search = context.location.href;
  context.rows[1].control.checked = false;
  let reply;
  context.chrome.runtime.sendMessage = () => new Promise(resolve => { reply = resolve; });
  const button = run("createCommandButton({face:'Open',command:'echo ok'},0,'pr-list')");
  const pending = button.events.click(trustedClick);
  context.location.href += '?q=other';
  run('onUrlChange()');
  reply({ success: true, itemKeys: [context.rows[0].key], batch: { success: true, items: [{ success: true }] } });
  await pending;
  context.rows = [row('o/r/pr/9', '9')];
  context.location.href = search;
  run('onUrlChange(); paintListResults(rows)');
  assert.equal(summaryAnchor.summary?.textContent, '1 opened×');
  assert.equal(summaryAnchor.summary.children[0].dataset.glyph, 'success');
  assert.equal(run('failureAnnouncement.textContent'), '1 opened');
});

test('a result with no attached rows or summary is retained without announcing', async () => {
  const { run, context, summaryAnchor } = listPage();
  const search = context.location.href;
  const query = context.document.querySelectorAll;
  context.location.href += '?q=other';
  run('onUrlChange()');
  context.rows = [];
  context.document.querySelectorAll = () => [];
  await run("finishListRun(listRuns.get(sendingSearch), 'pr-list', snapshot, [], { failure_code: 'app_reply_lost' })");
  context.location.href = search;
  run('onUrlChange(); paintListResults(rows)');
  assert.equal(run('failureAnnouncement.textContent'), '');
  context.location.href += '?q=other';
  run('onUrlChange()');
  context.location.href = search;
  context.document.querySelectorAll = query;
  run('onUrlChange(); paintListResults(rows)');
  assert.match(summaryAnchor.summary?.textContent ?? '', /Check the terminal first/);
  assert.match(run('failureAnnouncement.textContent'), /Check the terminal first/);
});

test('catalogue language marks translated controls and leaves user and GitHub text unmarked', async () => {
  const { run, context, summaryAnchor, finish } = listPage();
  const group = run(`createButtonGroup('pr-list', [
    {config:{face:'User text', command:'claude', claudeInputs:['!stored input']},index:0},
    {config:BUTTON_KINDS['pr-list'].defaults[0],index:1},
  ])`);
  const [can, custom, preset, count] = group.children;
  const row = context.rows[0];
  let checkbox;
  row.title = 'GitHub title';
  row.element.insertBefore = node => { checkbox = node; };
  run('createOwnedListCheckbox(rows[0], false)');
  await finish();
  can.matches = selector => selector === ':focus' && context.document.activeElement === can;
  context.document.activeElement = can;
  can.events.focus();
  custom.children[1].events.click(trustedClick);
  const note = run('notePopover.root');
  run("showFailureNotice('options:pr-list', { error:'Raw message' }, false)");
  const notice = run('failureNotice.root');
  const translated = [can, count, custom.children[1], preset.children[0], run('nameTip.tip'), note,
    notice, summaryAnchor.summary, row.anchor.badge, run('failureAnnouncement')];
  for (const element of translated) assert.equal(element.lang, 'en', element.className);
  for (const element of [group, checkbox, custom.children[0]]) assert.equal(element.lang, undefined, element.className);
  assert.equal(checkbox.attributes['aria-label'], 'GitHub title');
  assert.equal(note.children[0].children[1].lang, '');
  assert.equal(notice.children[1].children.find(node => node.tag === 'small').lang, '');
});

test('an insertion resumed after a page move does not draw into the old header', async () => {
  const { run, context, Element } = page();
  const crumb = new Element('li');
  const anchor = new Element('a');
  anchor.closest = () => crumb;
  context.document.querySelector = selector => selector.includes('banner') ? { querySelector: () => anchor } : null;
  let resolveRead;
  context.readConfig = () => new Promise(resolve => { resolveRead = resolve; });
  run('loadButtonConfigs = readConfig');
  const pending = run('insertButtons()');
  assert.equal(typeof resolveRead, 'function');
  context.location.href = 'https://github.com/';
  resolveRead([{ face: 'Old page', label: 'Old page', command: 'echo old' }]);
  await pending;
  assert.equal(crumb.children.length, 0);
  assert.equal(run('findButtonGroup("repo")'), null);
});

test('an all-opened run already shown on rows does not gain a summary when they disappear', async () => {
  const { run, context, row, summaryAnchor } = listPage();
  const opened = context.rows.map(entry => ({ key: entry.key, success: true }));
  context.opened = opened;
  await run("finishListRun(listRuns.get(sendingSearch), 'pr-list', snapshot, opened)");
  assert.ok(context.rows.every(entry => entry.anchor.badge?.isConnected));
  assert.equal(summaryAnchor.summary, undefined);
  const spoken = run('failureAnnouncement.children');
  assert.match(run('failureAnnouncement.textContent'), /2 opened/);
  context.rows = [row('o/r/pr/9', '9')];
  run('paintListResults(rows)');
  assert.equal(summaryAnchor.summary, undefined);
  assert.equal(run('failureAnnouncement.children'), spoken);
});

test('an all-opened summary records missing rows at first paint and survives their return', async () => {
  for (const initial of [1, 0, 2]) {
    const { run, context, row, summaryAnchor } = listPage();
    const search = context.location.href;
    const original = context.rows.map(entry => entry.key);
    let reply;
    context.chrome.runtime.sendMessage = () => new Promise(resolve => { reply = resolve; });
    const button = run("createCommandButton({face:'Open',command:'echo ok'},0,'pr-list')");
    const pending = button.events.click(trustedClick);
    context.location.href += '?q=other';
    run('onUrlChange()');
    reply({ success: true, itemKeys: original, batch: { success: true, items: [{ success:true }, { success:true }] } });
    await pending;
    const returned = original.map((key, i) => row(key, String(i + 7)));
    context.rows = returned.slice(0, initial);
    context.location.href = search;
    run('onUrlChange(); paintListResults(rows)');
    const summary = summaryAnchor.summary;
    assert.equal(Boolean(summary?.isConnected), initial < 2, String(initial));
    if (summary) assert.match(summary.textContent, /2 opened/);
    const spoken = run('failureAnnouncement.children');
    assert.match(run('failureAnnouncement.textContent'), /2 opened/);
    for (let count = initial + 1; count <= 2; count++) {
      context.rows = returned.slice(0, count);
      run('paintListResults(rows)');
      assert.ok(summary.isConnected);
      assert.equal(summaryAnchor.summary, summary);
      assert.equal(run('failureAnnouncement.children'), spoken);
    }
    assert.ok(returned.every(entry => entry.anchor.badge?.isConnected));
    if (summary) {
      summary.remove();
      run('paintListResults(rows)');
      assert.notEqual(summaryAnchor.summary, summary);
      assert.ok(summaryAnchor.summary.isConnected);
      assert.equal(run('failureAnnouncement.children'), spoken);
    }
  }
});

test('command language follows the accessible name', () => {
  const { run, context } = page();
  const preset = run('BUTTON_KINDS.pr.presets[0]');
  for (const [face, label, lang] of [
    [preset.face, 'Custom description', 'en'],
    ['Custom face', preset.description, undefined],
    ['📂', preset.description, 'en'],
    ['📂', 'Custom description', undefined],
  ]) {
    context.config = { face, label, command: 'echo ok' };
    const body = run("createCommandButton(config, 0, 'pr')");
    assert.deepEqual([body.lang, body.children[0].lang], [lang, undefined], face);
  }
});

test('only clipped keyboard-focused command names show a tip, which closes on execution', async () => {
  for (const [keyboard, clipped] of [[true, true], [true, false], [false, true]]) {
    const { run, context } = page(async () => ({ success: true }));
    const button = run("createCommandButton({face:'Full command name',command:'echo ok'},0,'pr')");
    button.matches = selector => selector === ':focus-visible' && keyboard;
    button.children[0].scrollWidth = 100;
    button.children[0].clientWidth = clipped ? 50 : 100;
    context.document.activeElement = button;
    button.events.focus?.();
    const tip = run('nameTip?.tip');
    assert.equal(tip?.textContent, keyboard && clipped ? 'Full command name' : undefined);
    if (tip) {
      assert.equal(tip.lang, undefined);
      assert.equal(tip.attributes['aria-hidden'], 'true');
      await button.events.click(trustedPress);
      assert.equal(tip.isConnected, false);
    }
  }
});

test('overlapping detail runs announce each completion and retain the current status', async () => {
  for (const success of [true, false]) {
    const replies = [];
    const timers = [];
    const { run, context } = page(() => new Promise(resolve => replies.push(resolve)));
    context.setTimeout = callback => timers.push(callback);
    const first = run("createCommandButton({face:'First',command:'echo ok'},0,'pr')").events.click(trustedPress);
    const second = run("createCommandButton({face:'Second',command:'echo second'},1,'pr')").events.click(trustedPress);
    const busy = run('phaseAnnouncement.textContent');
    replies[0]({ success });
    await first;
    assert.equal(run('phaseAnnouncement.textContent'), success ? run("'First: ' + tr('ext.button.phase.done')") : busy);
    assert.equal(busy, run("'Second: ' + tr('ext.button.phase.busy')"));
    replies[1]({ success: true });
    await second;
    timers[0]();
    assert.equal(run('phaseAnnouncement.textContent'), run("'Second: ' + tr('ext.button.phase.done')"));
  }
});

test('repository text tooltips show the full face and other text tooltips fall back to it', () => {
  const { run, context } = page();
  for (const [kind, face, label, tooltip] of [
    ['repo', 'A long command name (1)', 'Run tests', 'A long command name (1)\nRun tests'],
    ['repo', 'Open', 'Open', 'Open'],
    ['repo', 'Open', '', 'Open'],
    ['issue', 'Open', '', 'Open'],
    ['pr', 'Open', 'Description', 'Description'],
    ['repo', '📂', 'Description', 'Description'],
    ['repo', '📂', '', '📂'],
  ]) {
    context.config = { face, label, command: 'echo ok' };
    assert.equal(run(`createCommandButton(config, 0, '${kind}').title`), tooltip);
  }
});

test('name tips follow resizing and hover priority without reviving after dismissal', async () => {
  const { run, context, windowEvents, documentEvents } = page(async () => ({ success: true }));
  const button = run("createCommandButton({face:'Long name',command:'echo ok'},0,'pr')");
  const can = run("createOptionsCan('pr')");
  const face = button.children[0];
  button.matches = () => true;
  face.scrollWidth = face.clientWidth = 100;
  context.document.activeElement = button;
  button.events.focus();
  const dispatch = event => windowEvents[event].forEach(listener => listener({}));
  const tip = () => run('nameTip?.tip ?? null');
  assert.equal(tip(), null);
  face.clientWidth = 50;
  dispatch('resize');
  const shown = tip();
  assert.equal(shown?.textContent, 'Long name');
  button.getBoundingClientRect = () => ({ left: 80, top: 120, bottom: 148 });
  dispatch('resize');
  assert.equal(tip(), shown);
  assert.equal(shown.style.left, '80px');
  assert.equal(shown.style.top, '86px');
  face.clientWidth = 100;
  dispatch('resize');
  assert.equal(tip(), null);
  face.clientWidth = 50;
  dispatch('resize');
  can.events.mouseenter();
  assert.equal(tip().textContent, can.getAttribute('aria-label'));
  can.events.mouseleave();
  assert.equal(tip().textContent, 'Long name');

  documentEvents.keydown.forEach(listener => listener({ key: 'Escape' }));
  for (const event of ['resize', 'scroll']) dispatch(event);
  assert.equal(tip(), null);
  context.document.activeElement = context.document.body;
  button.events.blur();
  context.document.activeElement = button;
  button.events.focus();
  assert.ok(tip());
  await button.events.click(trustedPress);
  for (const event of ['resize', 'scroll']) dispatch(event);
  assert.equal(tip(), null);
});

test('identical completions replace announcement nodes and language follows each part', async () => {
  const replies = [];
  const { run, context } = page(() => new Promise(resolve => replies.push(resolve)));
  for (const localized of [false, true]) {
    context.config = localized ? run('BUTTON_KINDS.pr.defaults[0]') : { face: 'Custom name', command: 'echo ok' };
    const first = run(`createCommandButton(config, ${localized ? 2 : 0}, 'pr')`).events.click(trustedPress);
    const second = run(`createCommandButton({...config, command: config.command + ' && true'}, ${localized ? 3 : 1}, 'pr')`).events.click(trustedPress);
    replies.shift()({ success: true });
    await first;
    const region = run('phaseAnnouncement');
    const text = region.textContent;
    const [name, message] = region.children;
    replies.shift()({ success: true });
    await second;
    assert.equal(region.textContent, text);
    assert.ok(name && message);
    assert.notEqual(region.children[0], name);
    assert.notEqual(region.children[1], message);
    assert.equal(region.lang, undefined);
    assert.equal(name.lang, localized ? 'en' : undefined);
    assert.equal(message.lang, 'en');
  }
});

test('a can name tip closes when the window loses focus and still works on hover', () => {
  const { run, context, windowEvents } = page();
  const can = run("createOptionsCan('pr')");
  let focused = true;
  can.matches = selector => selector === ':focus' && focused;
  context.document.activeElement = can;
  can.events.focus();
  assert.ok(run('nameTip.tip'));

  focused = false;
  can.events.blur();
  assert.equal(run('nameTip.tip'), null);
  windowEvents.resize.forEach(listener => listener({}));
  assert.equal(run('nameTip.tip'), null);

  can.events.mouseenter();
  assert.equal(run('nameTip.tip.textContent'), can.getAttribute('aria-label'));
});

for (const detached of [false, true]) {
  test(detached ? 'command focus skips a detached hovered can' : 'new command focus outranks an earlier can hover', () => {
    const { run, context } = page();
    const can = run("createOptionsCan('pr')");
    const button = run("createCommandButton({face:'Long name',command:'echo ok'},0,'pr')");
    button.matches = selector => selector === ':focus-visible';
    button.children[0].scrollWidth = 100;
    button.children[0].clientWidth = 50;
    can.events.mouseenter();
    if (detached) can.remove();
    context.document.activeElement = button;
    button.events.focus();
    assert.equal(run('nameTip.tip.textContent'), 'Long name');
    can.events.mouseleave();
    assert.equal(run('nameTip.tip.textContent'), 'Long name');
  });
}

test('window blur clears can hover with or without simultaneous focus', () => {
  for (const focused of [true, false]) {
    const { run, context, windowEvents } = page();
    const can = run("createOptionsCan('pr')");
    let hasFocus = focused;
    can.matches = selector => selector === ':focus' && hasFocus;
    if (focused) {
      context.document.activeElement = can;
      can.events.focus();
    }
    can.events.mouseenter();
    assert.ok(run('nameTip.tip'));
    hasFocus = false;
    if (focused) can.events.blur();
    windowEvents.blur?.forEach(listener => listener({}));
    assert.equal(run('nameTip.tip'), null);
  }
});

for (const viaNote of [false, true]) {
  test(`a list ${viaNote ? 'caret press' : 'body press'} reveals an unseen result before sending again`, async () => {
    const { run, context, summaryAnchor } = listPage();
    let reply;
    let requests = 0;
    context.chrome.runtime.sendMessage = () => {
      requests += 1;
      return requests === 1 ? new Promise(resolve => { reply = resolve; })
        : Promise.resolve({ success: false, failure_code: 'app_reply_lost' });
    };
    const [button, caret] = run("createCommandButton({face:'Open',command:'claude'},0,'pr-list')").children;
    const search = context.location.href;
    const pending = button.events.click(trustedClick);
    context.location.href += '?q=other';
    run('onUrlChange()');
    reply({ success: false, failure_code: 'app_reply_lost' });
    await pending;
    context.location.href = search;
    run('onUrlChange()');
    assert.equal(summaryAnchor.summary, undefined);

    const press = () => (viaNote ? caret : button).events.click(trustedClick);
    await press();
    assert.equal(requests, 1, 'the press must show the previous result before sending again');
    assert.match(summaryAnchor.summary.textContent, /Check the terminal first/);
    assert.match(run('failureAnnouncement.textContent'), /Check the terminal first/);
    const announcement = run('failureAnnouncement.children');
    run('paintListResults(rows)');
    assert.equal(run('failureAnnouncement.children'), announcement);

    run.advance();
    await press();
    if (viaNote) {
      assert.ok(run('notePopover'));
      run("notePopover.input.value = 'draft'");
      await run('submitNote(notePopover)');
    }
    assert.equal(requests, 2);
  });
}

test('saving after a list reply keeps its rows and summary and moves the mark only with the same command', async () => {
  const harness = listPage({ native: false });
  const { context, run, summaryAnchor } = harness;
  const original = savedButton('original');
  const mount = mountSavedGroup(harness, 'pr-list', [original]);
  context.chrome.runtime.sendMessage = async message => ({
    success: true,
    itemKeys: Array.from(message.selected, row => row.key),
    batch: { success: true, items: [
      { success: true }, { success: false, error: 'not opened', command_not_sent: true },
    ] },
  });
  const [first] = mount.views()[0].children;
  await first.events.click(realClick);
  assert.equal(first.dataset.phase, 'error');
  const summary = summaryAnchor.summary;
  const badges = context.rows.map(row => row.anchor.badge);
  assert.ok(summary?.isConnected && badges.every(badge => badge?.isConnected));

  // This harness leaves timers pending, so both saves happen before the result mark expires.
  await mount.change([{ ...original, face: 'Renamed' }]);
  const [renamed] = mount.views()[0].children;
  assert.notEqual(renamed, first);
  assert.equal(renamed.dataset.phase, 'error');
  assert.equal(summaryAnchor.summary, summary);

  await mount.change([savedButton('replacement')]);
  const [replacement] = mount.views()[0].children;
  assert.notEqual(replacement, renamed);
  assert.equal(replacement.dataset.phase, '');
  assert.equal(summaryAnchor.summary, summary);
  assert.deepEqual(context.rows.map(row => row.anchor.badge), badges);
});

test('an open box or in-flight send survives deleting its button and reusing its fingerprint', async () => {
  for (const send of [false, true]) {
    let reply;
    const harness = page(() => new Promise(resolve => { reply = resolve; }));
    const { run } = harness;
    const a = savedButton('a'), b = savedButton('b');
    const mount = mountSavedGroup(harness, 'pr', [a, b]);
    await readDraft(harness, mount, 0, 'A draft');
    mount.views()[1].children[1].events.click(realClick);
    let pending;
    if (send) {
      run("notePopover.input.value = 'B draft'");
      pending = run('submitNote(notePopover)');
    }
    await mount.change([a]);
    await mount.change([b]);
    if (!send) run("notePopover.input.value = 'B draft'");
    await run('closeNotePopover()');
    if (send) {
      reply({ success: false, error: 'rejected' });
      await pending;
    }
    run.advance();
    assert.equal(await readDraft(harness, mount, 0), 'B draft');
    assert.equal(await readDraft(harness, mount, 0, ''), 'B draft');
    assert.equal(await readDraft(harness, mount, 0), 'A draft');
  }
});

test('a draft offered after an edit is consumed by success or clearing', async () => {
  for (const kind of ['pr', 'pr-list']) {
    for (const consume of ['clear', 'send']) {
      const harness = kind === 'pr' ? page() : listPage();
      harness.context.chrome.runtime.sendMessage = async message => ({
        success: true,
        ...(kind === 'pr-list' ? { itemKeys: Array.from(message.selected, row => row.key),
          batch: { success: true, items: Array.from(message.selected, () => ({ success: true })) } } : {}),
      });
      const mount = mountSavedGroup(harness, kind, [savedButton('a')]);
      await readDraft(harness, mount, 0, 'draft');
      await mount.change([savedButton('b')]);
      assert.equal(await readDraft(harness, mount, 0), 'draft');
      if (consume === 'clear') await readDraft(harness, mount, 0, '');
      else {
        mount.views()[0].children[1].events.click(realClick);
        earlierDraftRow(harness.run('notePopover')).children[2].events.click(realClick);
        await harness.run('submitNote(notePopover)');
      }
      assert.equal(await readDraft(harness, mount, 0), '');
    }
  }
});

test('a detail run still announces completion after its command changes while another run waits', async () => {
  const replies = [];
  const harness = page(() => new Promise(resolve => replies.push(resolve)));
  const { run } = harness;
  const a = savedButton('a'), b = savedButton('b');
  const mount = mountSavedGroup(harness, 'pr', [a, b]);
  const first = mount.views()[0].children[0].events.click(realClick);
  const second = mount.views()[1].children[0].events.click(realClick);
  await mount.change([savedButton('edited'), b]);
  replies[0]({ success: true });
  await first;
  assert.equal(run('phaseAnnouncement.textContent'), run("'a: ' + tr('ext.button.phase.done')"));
  replies[1]({ success: true });
  await second;
});

test('a notice and body focus follow the same name and description through a redraw', async () => {
  let reply;
  const harness = page(() => new Promise(resolve => { reply = resolve; }));
  const { run } = harness;
  const a = savedButton('a', 'claude'), b = savedButton('b', 'claude');
  const mount = mountSavedGroup(harness, 'pr', [a, b]);
  const original = mount.views()[1];
  const send = original.children[0].events.click(realClick);
  await mount.change([b, a]);
  original.children[0].isConnected = false;
  reply({ success: false, error: 'rejected' });
  await send;
  const noticeAnchor = () => run('failureAnchor(failureNotice.identity, failureNotice.kind, failureNotice.view)');
  assert.equal(noticeAnchor(), mount.views()[0].children[0]);
  mount.views()[0].children[0].focus();
  await mount.change([a, b]);
  assert.equal(noticeAnchor(), mount.views()[1].children[0]);
  assert.equal(harness.focused(), mount.views()[1].children[0]);
  await mount.change([a]);
  assert.equal(noticeAnchor(), mount.group.children[0]);
  assert.equal(harness.focused(), mount.group.children[0]);
});

test('a stale keyboard note reply leaves focus on the field reached by Tab', async () => {
  let reply;
  const harness = listPage();
  const { run, context, Element } = harness;
  context.chrome.runtime.sendMessage = () => new Promise(resolve => { reply = resolve; });
  const mount = mountSavedGroup(harness, 'pr-list', [savedButton('a')]);
  mount.views()[0].children[1].events.click(realClick);
  run("notePopover.input.value = 'draft'");
  await mount.change([savedButton('b')]);
  const pending = run('submitNote(notePopover, true)');
  const external = new Element('input');
  external.focus();
  reply({ success: false, error: 'stale', failure_code: 'button_changed', command_not_sent: true });
  await pending;
  assert.equal(run('notePopover'), null);
  assert.equal(harness.focused(), external);
});

test('an earlier note stays outside the input until explicitly inserted', async () => {
  for (const kind of ['pr', 'pr-list']) {
    for (const mode of ['drop', 'type', 'paste', 'insert']) {
      const harness = kind === 'pr' ? page() : listPage();
      const { run, context } = harness;
      const sent = [];
      context.chrome.runtime.sendMessage = async message => {
        sent.push(message.note);
        return { success: true, ...(kind === 'pr-list' ? {
          itemKeys: Array.from(message.selected, row => row.key),
          batch: { success: true, items: Array.from(message.selected, () => ({ success: true })) },
        } : {}) };
      };
      const mount = mountSavedGroup(harness, kind, [savedButton('a'), savedButton('b')]);
      if (mode !== 'paste') await readDraft(harness, mount, 1, 'own B');
      await readDraft(harness, mount, 0, '<note from A>');
      await mount.change([savedButton('b')]);
      const open = () => mount.views()[0].children[1].events.click(realClick);
      open();
      const note = run('notePopover');
      assert.equal(note.input.value, mode === 'paste' ? '' : 'own B');
      if (mode !== 'paste') assert.equal(earlierDraftRow(note), undefined);
      note.input.value = '';
      note.input.events.input();
      assert.equal(note.input.value, '');
      assert.equal(note.send.disabled, true);
      const earlier = note.root.children.find(node => node.className === 'terminal-note-earlier');
      assert.ok(earlier);
      const [label, text, insert] = earlier.children;
      assert.equal(earlier.hidden, false);
      assert.equal(text.textContent, '<note from A>');
      assert.equal(text.title, undefined);
      assert.equal(text.lang, '');
      assert.equal(note.input.getAttribute('aria-describedby'), `${label.id} ${text.id}`);
      assert.equal(insert.getAttribute('aria-describedby'), `${label.id} ${text.id}`);
      let blocked = false;
      const event = { preventDefault() { blocked = true; }, stopPropagation() {} };
      if (mode === 'paste') {
        note.input.events.paste({ ...event, clipboardData: { getData: () => 'first\nsecond' } });
        assert.equal(blocked, true);
      } else if (mode === 'insert') {
        insert.events.click(realClick);
        assert.equal(note.input.value, '<note from A>');
        assert.deepEqual(note.input.selection, [13, 13]);
        assert.equal(earlierDraftRow(note), undefined);
        await run('closeNotePopover()');
        open();
        assert.equal(run('notePopover.input.value'), '<note from A>');
      } else {
        if (mode === 'drop') note.input.events.drop({ ...event, dataTransfer: { getData: () => 'new sentence' } });
        assert.equal(blocked, false);
        note.input.value = 'new sentence';
        note.input.events.input();
        assert.equal(earlier.hidden, true);
        assert.equal(note.input.getAttribute('aria-describedby'), null);
        note.input.value = '';
        note.input.events.input();
        assert.equal(earlier.hidden, false);
        assert.equal(note.input.getAttribute('aria-describedby'), `${label.id} ${text.id}`);
        note.input.value = 'new sentence';
        note.input.events.input();
      }
      run('notePopover').input.events.keydown({ key: 'Enter', isTrusted: true, preventDefault() {} });
      await new Promise(resolve => setImmediate(resolve));
      assert.deepEqual(sent, mode === 'paste' ? [] : [mode === 'insert' ? '<note from A>' : 'new sentence']);
      if (mode === 'insert') {
        open();
        assert.equal(run('notePopover.input.value'), '');
        assert.equal(run('notePopover.drafts.length'), 0);
      }
    }
  }
});

test('resending an unchanged draft leaves its position when it fails', async () => {
  const harness = page(async () => ({ success: false, error: 'rejected' }));
  const { run } = harness;
  const mount = mountSavedGroup(harness, 'pr', [savedButton('a'), savedButton('b')]);
  await readDraft(harness, mount, 0, 'older A');
  await readDraft(harness, mount, 1, 'newer B');
  mount.views()[0].children[1].events.click(realClick);
  await run('submitNote(notePopover)');
  await run('closeNotePopover()');
  await mount.change([savedButton('c')]);
  mount.views()[0].children[1].events.click(realClick);
  assert.equal(run('notePopover.drafts.at(-1).text'), 'newer B');
});

test('an older send failing after a new draft does not become the newest orphan', async () => {
  let reply;
  const harness = page(() => new Promise(resolve => { reply = resolve; }));
  const mount = mountSavedGroup(harness, 'pr', [savedButton('a'), savedButton('b')]);
  const { pending } = await sendDraft(harness, mount, 'older A');
  await readDraft(harness, mount, 1, 'newer B');
  reply({ success: false, error: 'rejected' });
  await pending;
  await mount.change([savedButton('c')]);
  assert.equal(await readDraft(harness, mount, 0), 'newer B');
  await readDraft(harness, mount, 0, '');
  assert.equal(await readDraft(harness, mount, 0), 'older A');
});

test('an unseen list result survives a redraw of its buttons', async () => {
  const harness = listPage();
  const { run, context, summaryAnchor } = harness;
  const mount = mountSavedGroup(harness, 'pr-list', [savedButton('before')]);
  const [original] = mount.views()[0].children;
  const search = context.location.href;
  let reply;
  let requests = 0;
  context.chrome.runtime.sendMessage = () => {
    requests++;
    return requests === 1 ? new Promise(resolve => { reply = resolve; })
      : Promise.resolve({ success: false, failure_code: 'app_reply_lost' });
  };
  const pending = original.events.click(trustedClick);
  context.location.href += '?q=other';
  run('onUrlChange()');
  reply({ success: false, failure_code: 'app_reply_lost' });
  await pending;
  await mount.change([savedButton('after')]);
  const [replacement] = mount.views()[0].children;
  assert.notEqual(replacement, original);

  context.location.href = search;
  run('onUrlChange()');
  assert.equal(summaryAnchor.summary, undefined);
  await replacement.events.click(trustedClick);
  assert.equal(requests, 1);
  assert.match(summaryAnchor.summary.textContent, /Check the terminal first/);
  assert.match(run('failureAnnouncement.textContent'), /Check the terminal first/);
});

test('Insert sends the displayed earlier note even when a newer send fails', async () => {
  let reply;
  const sent = [];
  const harness = page(message => {
    sent.push(message.note);
    return sent.length === 1 ? new Promise(resolve => { reply = resolve; }) : Promise.resolve({ success: true });
  });
  const { run } = harness;
  const mount = mountSavedGroup(harness, 'pr', [savedButton('a'), savedButton('b')]);
  await readDraft(harness, mount, 1, 'displayed B');
  const { pending } = await sendDraft(harness, mount, 'later A');
  await mount.change([savedButton('c')]);
  mount.views()[0].children[1].events.click(realClick);
  const note = run('notePopover');
  assert.equal(earlierDraftRow(note).children[1].textContent, 'displayed B');
  reply({ success: false, error: 'rejected' });
  await pending;
  assert.equal(earlierDraftRow(note).children[1].textContent, 'displayed B');
  earlierDraftRow(note).children[2].events.click(realClick);
  assert.equal(note.input.value, 'displayed B');
  note.input.events.keydown({ key: 'Enter', isTrusted: true, preventDefault() {} });
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual(sent, ['later A', 'displayed B']);
  mount.views()[0].children[1].events.click(realClick);
  assert.equal(earlierDraftRow(run('notePopover')).children[1].textContent, 'later A');
});

test('a late failure reveals an earlier note only in the matching empty box', async () => {
  for (const mode of ['empty', 'typed', 'other page']) {
    let reply;
    const harness = page(() => new Promise(resolve => { reply = resolve; }));
    const { context, run } = harness;
    let mount = mountSavedGroup(harness, 'pr', [savedButton('a')]);
    const { pending } = await sendDraft(harness, mount, 'late note');
    await mount.change([savedButton('b')]);
    if (mode === 'other page') {
      context.location.href = 'https://github.com/o/r/pull/8';
      run('onUrlChange()');
      mount = mountSavedGroup(harness, 'pr', [savedButton('b')]);
    }
    mount.views()[0].children[1].events.click(realClick);
    const note = run('notePopover');
    assert.equal(earlierDraftRow(note), undefined);
    if (mode === 'typed') {
      note.input.value = 'new text';
      note.input.events.input();
    }
    reply({ success: false, error: 'rejected' });
    await pending;
    if (mode === 'other page') {
      assert.equal(earlierDraftRow(note), undefined);
      continue;
    }
    if (mode === 'typed') {
      assert.equal(earlierDraftRow(note), undefined);
      note.input.value = '';
      note.input.events.input();
    }
    assert.equal(note.input.value, '');
    assert.equal(earlierDraftRow(note)?.children[1].textContent, 'late note');
  }
});

test('a pending redraw lets a pressed command receive its click and recovers a missed release', async () => {
  for (const action of ['github', 'body', 'stale', 'caret', 'missed', 'cancel']) {
    const messages = [];
    const harness = page(async message => {
      messages.push(message);
      return action === 'stale'
        ? { success: false, failure_code: 'button_changed', command_not_sent: true }
        : { success: true };
    });
    const { run, context, documentEvents, body, Element } = harness;
    const tasks = [];
    context.setTimeout = (fn, delay) => { if (!delay) tasks.push(fn); };
    const a = savedButton('alpha'), b = savedButton('beta');
    const mount = mountSavedGroup(harness, 'pr', [a, b]);
    const [alpha, beta] = mount.views();
    alpha.children[1].events.click(realClick);
    const renamed = { ...a, face: 'Renamed' };
    await mount.change([renamed, action === 'stale' ? savedButton('beta', 'claude --changed') : b]);
    const target = action === 'github' ? body.appendChild(new Element('a'))
      : beta.children[action === 'caret' ? 1 : 0];
    const input = run('notePopover.input');
    const pointer = { target, pointerId: 1, button: 0, buttons: 1, isPrimary: true };
    const dispatch = (type, event) => documentEvents[type]?.forEach(listener => listener(event));
    dispatch('pointerdown', pointer);
    assert.ok(harness.focused() === input, 'pointer dismissal must not focus the caret');
    target.focus();
    await run('tryInsertButton()');
    assert.equal(run('notePopover'), null);
    assert.ok(mount.views()[0] === alpha, 'the group must survive unchanged until release');

    if (action === 'missed') {
      dispatch('pointermove', { ...pointer, target: body, buttons: 0 });
    } else if (action === 'cancel') {
      dispatch('pointercancel', { ...pointer, buttons: 0 });
    } else {
      dispatch('pointerup', { ...pointer, buttons: 0 });
      await run('tryInsertButton()');
      if (mount.group.contains(target)) await target.events.click(realClick);
    }
    for (const task of tasks.splice(0)) await task();
    assert.equal(messages.length, ['body', 'stale'].includes(action) ? 1 : 0);
    if (action === 'stale') assert.match(run('failureNotice.root.textContent'), /redrawn/);
    if (action === 'caret') {
      assert.equal(run('notePopover.caret'), target);
      assert.equal(mount.views()[0], alpha);
      await run('closeNotePopover()');
    }
    assert.notEqual(mount.views()[0], alpha);
    if (action === 'missed') assert.equal(harness.focused(), mount.views()[1].children[0]);
  }
});

test('Escape returns focus to the note caret', () => {
  const harness = page();
  const mount = mountSavedGroup(harness, 'pr', [savedButton('alpha')]);
  const caret = mount.views()[0].children[1];
  caret.events.click(realClick);
  harness.run('notePopover.root').events.keydown({ ...realClick, key: 'Escape' });
  assert.ok(harness.focused() === caret);
});

for (const replacement of ['duplicate', 'rename', 'known duplicate']) {
  for (const control of replacement === 'known duplicate' ? ['body'] : ['body', 'caret']) {
    test(`an unseen outcome follows the execution identity to a ${replacement} ${control}`, async () => {
      let reply;
      let requests = 0;
      const harness = page(() => {
        requests++;
        return requests === 1 ? new Promise(resolve => { reply = resolve; }) : Promise.resolve({ success: true });
      });
      const { run } = harness;
      const original = savedButton('original');
      const alias = { ...original, face: 'Alias', label: 'Alias' };
      const mount = mountSavedGroup(harness, 'pr', replacement === 'rename' ? [original] : [original, alias]);
      const pending = mount.views()[0].children[0].events.click(realClick);
      const [, otherCaret] = run("createCommandButton({face:'Other',command:'claude --other'},0,'repo')").children;
      otherCaret.events.click(realClick);
      reply(replacement === 'known duplicate'
        ? { success: false, failure_code: 'variable_missing', command_not_sent: true }
        : { success: false, failure_code: 'app_reply_lost' });
      await pending;
      assert.equal(run('failureNotice'), null);
      if (replacement === 'rename') await mount.change([alias]);
      // Let the original outcome marker expire before pressing the body.
      run('const [identity] = waitingNotices.keys(); splitButtonRuns.clear(identity, splitButtonRuns.tokenOf(identity)); repaintSplitButtons()');
      const [body, caret] = mount.views().at(-1).children;
      const pressed = control === 'body' ? body : caret;
      await pressed.events.click(realClick);
      if (replacement === 'known duplicate') {
        assert.equal(requests, 2);
        await run('tryInsertButton()');
        const originalBody = mount.views()[0].children[0];
        assert.ok(run('failureAnchor(failureNotice.identity, failureNotice.kind, failureNotice.view)') === originalBody);
        return;
      }
      assert.equal(requests, 1);
      assert.equal(run('notePopover'), null);
      assert.ok(run('failureAnchor(failureNotice.identity, failureNotice.kind, failureNotice.view)') === body);
      run.advance();
      await pressed.events.click(realClick);
      if (control === 'caret') {
        assert.ok(run('notePopover.caret') === caret);
        run("notePopover.input.value = 'note'");
        await run('submitNote(notePopover)');
      }
      assert.equal(requests, 2);
    });
  }
}

test('two handovers preserve ordered drafts and stop the old script without duplicate sends', async () => {
  let requests = 0;
  const send = async () => { requests++; return { success: true }; };
  let old = page(send);
  const first = old;
  const doc = old.context.document;
  doc.querySelectorAll = selector => doc.body.children.filter(node =>
    selector.split(', ').some(part => part === '.' + node.className));
  const button = savedButton('draft');
  for (let i = 0; i < 2; i++) {
    old.context.configs = [button];
    old.run("document.body.append(configuredGroup('pr', configs))");
    if (i === 0) {
      old.run(`
        view.caret = document.createElement('button'); view.before = [];
        view.shown = buttonFingerprint(configs[0]);
        openNotePopover(view);
        notePopover.drafts.push({ shown: 'earlier', text: 'first' }, { shown: 'middle', text: 'second' });
        notePopover.input.value = 'third';
      `);
      old.run("document.dispatchEvent(new Event('pull-tab-content-handover'))");
      assert.equal(old.run('contentLifetime.signal.aborted'), false);
      assert.ok(old.run('notePopover'));
    }
    old.run('contentTimeout(() => {}, 10)');
    const oldDocumentListeners = Object.values(first.documentEvents).flat();
    delete old.context.chrome.runtime.id;
    const next = page(send, doc);
    const remaining = Object.values(first.documentEvents).flat();
    assert.equal(oldDocumentListeners.filter(listener => remaining.includes(listener)).length, 0);
    assert.equal(Object.values(old.windowEvents).flat().length, 0);
    assert.deepEqual([old.intervals.size, old.timers.size, old.observers.size], [0, 0, 0]);
    assert.equal(old.run('contentLifetime.signal.aborted'), true);
    assert.equal(old.run('notePopover'), null);
    assert.equal(next.run('notePopover'), null);
    assert.deepEqual(JSON.parse(next.run('JSON.stringify([...noteDrafts.values()].flat().map(entry => entry.text))')),
      ['first', 'second', 'third']);
    assert.equal(doc.querySelectorAll('.terminal-button-group').length, 0);
    old = next;
  }
  old.context.configs = [button];
  const group = old.run("configuredGroup('pr', configs)");
  doc.body.append(group);
  const [bodyButton, caret] = group.children.find(node => node.className === 'terminal-split-btn').children;
  caret.events.click(realClick);
  assert.equal(old.run('notePopover.input.value'), 'third');
  old.run('closeNotePopover({ restoreFocus: false })');
  await bodyButton.events.click(realClick);
  assert.equal(doc.querySelectorAll('.terminal-button-group').length, 1);
  assert.equal(requests, 1);
});

test('handover keeps pending detail, note and list outcomes without resending or drawing late answers', async () => {
  for (const kind of ['detail', 'note', 'list']) {
    const old = kind === 'list' ? listPage() : page();
    let requests = 0;
    let reply;
    old.context.chrome.runtime.sendMessage = () => {
      requests++;
      return new Promise(resolve => { reply = resolve; });
    };
    let pending;
    if (kind === 'note') {
      pending = old.run(`
        view.caret = document.createElement('button'); view.before = [];
        openNotePopover(view); notePopover.input.value = 'sending draft';
        submitNote(notePopover);
      `);
    } else if (kind === 'list') {
      pending = old.run("runSplitButton({ ...view, list: true, kind: 'pr-list', action: LIST_BATCH_ACTION }, { target: pageTargetOfUrl(location.href) })");
    } else pending = press(old.run);
    assert.equal(requests, 1, kind);
    delete old.context.chrome.runtime.id;
    const next = page(() => { requests++; }, old.context.document, old.context.location.href);
    assert.equal(old.run('contentLifetime.signal.aborted'), true);
    if (kind === 'list') {
      assert.equal(next.run('currentListRun().refusal.failure_code'), 'app_reply_lost');
      await next.run('tryInsertButton()');
      assert.match(old.summaryAnchor.summary.textContent, /Could not confirm/i);
    } else {
      assert.equal(next.run('[...waitingNotices.values()][0].failure.failure_code'), 'app_reply_lost');
      if (kind === 'note') assert.equal(next.run('[...noteDrafts.values()].flat()[0].text'), 'sending draft');
      await next.run('tryInsertButton()');
      assert.equal(next.run('failureNotice.failure.failure_code'), 'app_reply_lost');
    }
    const before = next.body.textContent;
    reply({ success: true });
    await pending;
    assert.equal(next.body.textContent, before, kind);
    assert.equal(requests, 1, kind);
  }
});

test('handover ignores malformed payloads', () => {
  const old = page();
  const doc = old.context.document;
  const nodes = ['terminal-button-group', 'terminal-split-btn', 'terminal-list-btn-row', 'terminal-list-checkbox',
    'terminal-note-popover', 'terminal-failure-notice']
    .map(className => Object.assign(new old.Element('div'), { className }));
  doc.body.append(...nodes);
  doc.querySelectorAll = selector => nodes.filter(node => selector.split(', ').includes('.' + node.className));
  doc.addEventListener('pull-tab-content-handover', () => {
    doc.documentElement.dataset.pullTabHandover = JSON.stringify({
      drafts: [['location', [{ shown: 'fake', text: 123 }]]], unknown: [], listUnknown: true,
    });
  });
  const next = page(() => assert.fail('handover must not send'), doc);
  assert.equal(next.run('noteDrafts.size'), 0);
  assert.equal(next.run('waitingNotices.size'), 0);
  assert.deepEqual(nodes.map(node => node.isConnected), [true, true, true, true, true, true]);
});

for (const acknowledgment of ['time', 'close']) {
  test(`handover does not replay an unknown outcome acknowledged by ${acknowledgment}`, async () => {
    const old = page(async () => ({ success: false, failure_code: 'app_reply_lost' }));
    await press(old.run);
    assert.ok(old.run('failureNotice'));
    if (acknowledgment === 'time') old.advance();
    else old.run('failureNotice.root.children.at(-1)').events.click(trustedClick);
    delete old.context.chrome.runtime.id;
    let handed;
    const doc = old.context.document;
    doc.addEventListener('pull-tab-content-handover', () => {
      handed = JSON.parse(doc.documentElement.dataset.pullTabHandover);
    });
    let requests = 0;
    const next = page(async () => { requests++; return { success: true }; }, old.context.document);
    assert.deepEqual(handed.notices, []);
    await next.run('tryInsertButton()');
    await press(next.run);
    assert.equal(requests, 1);
  });
}

test('handover preserves drafts on a page with no button target', () => {
  const old = page();
  old.run("noteDrafts.set('other page', [{ shown: 'fingerprint', text: 'draft' }])");
  delete old.context.chrome.runtime.id;
  const next = page(undefined, old.context.document, 'https://github.com/settings/profile');
  assert.equal(next.run('pageTargetOfUrl(location.href)'), null);
  assert.equal(next.run("noteDrafts.get('other page')?.[0].text"), 'draft');
});

test('handover preserves a long unsent draft and the drafts beside it', async () => {
  const old = page(() => new Promise(() => {}));
  old.run("noteDrafts.set('page', [{ shown: 'first', text: 'x'.repeat(510000) }, { shown: 'second', text: 'y'.repeat(510000) }])");
  void press(old.run);
  delete old.context.chrome.runtime.id;
  let sends = 0;
  const next = page(async () => { sends++; return { success: true }; }, old.context.document);
  await press(next.run);
  assert.equal(sends, 0);
  assert.match(next.run('failureNotice.root.textContent'), /Could not confirm/i);
  assert.equal(next.run("noteDrafts.get('page')?.[0].text"), 'x'.repeat(510000));
  assert.equal(next.run("noteDrafts.get('page')?.[1].text"), 'y'.repeat(510000));
});

for (const nextAction of ['close', 'body', 'caret']) {
  test(`waiting notices survive a note and a repaint before ${nextAction}`, async () => {
    let requests = 0;
    const harness = page(async () => { requests++; return { success: true }; });
    const { run } = harness;
    mountSavedGroup(harness, 'pr', ['alpha', 'beta', 'note'].map(name => savedButton(name)));
    run(`
      const [a, b, writer] = buttonDrawings.get(findButtonGroup('pr')).views;
      const identityOf = view => drawingIdentityOn(view, pageTargetOfUrl(location.href));
      openNotePopover(writer);
      for (const view of [a, b]) publishFailureNotice({
        view, kind: 'pr', identity: identityOf(view), failure: { failure_code: 'app_reply_lost' },
      });
      closeNotePopover();
    `);
    assert.equal(run('failureNotice?.identity'), run('identityOf(a)'));
    await run('tryInsertButton()');
    assert.equal(run('failureNotice?.identity'), run('identityOf(a)'));
    if (nextAction === 'close') run("failureNotice.root.children[2]").events.click(realClick);
    else if (nextAction === 'caret') run('toggleNotePopover(b, false)');
    else await run('runSplitButton(b, { target: pageTargetOfUrl(location.href), bodyPress: true })');
    assert.equal(run('failureNotice?.identity'), run('identityOf(b)'));
    assert.equal(requests, 0);
  });
}

for (const viaCaret of [false, true]) {
  test(`a handed-over second unknown outcome blocks the first ${viaCaret ? 'caret' : 'body'} press`, async () => {
    const old = page();
    const configs = ['alpha', 'beta'].map(name => savedButton(name));
    old.context.configs = configs;
    old.run(`
      for (const config of configs) splitButtonRuns.start(splitButtonIdentity(
        pageTargetOfUrl(location.href), 'pr', buttonFingerprint(config)));
    `);
    delete old.context.chrome.runtime.id;
    let requests = 0;
    const next = page(async () => { requests++; return { success: true }; }, old.context.document);
    mountSavedGroup(next, 'pr', configs);
    const { run } = next;
    run("const [a,b] = buttonDrawings.get(findButtonGroup('pr')).views;");
    await run('tryInsertButton()');
    assert.match(run('failureNotice.identity'), /alpha/);
    if (viaCaret) run('toggleNotePopover(b, false)');
    else await run('runSplitButton(b, { target: pageTargetOfUrl(location.href), bodyPress: true })');
    assert.match(run('failureNotice.identity'), /beta/);
    assert.equal(requests, 0);
    run.advance();
    if (viaCaret) {
      run("toggleNotePopover(b, false); notePopover.input.value = 'new note';");
      await run('submitNote(notePopover, false)');
    } else await run('runSplitButton(b, { target: pageTargetOfUrl(location.href), bodyPress: true })');
    assert.equal(requests, 1);
  });
}

test('pressing another button closes the visible notice and shows the new failure', async () => {
  const harness = page(async () => ({ success: false, failure_code: 'app_reply_lost' }));
  const { run } = harness;
  mountSavedGroup(harness, 'pr', ['alpha', 'beta'].map(name => savedButton(name)));
  run("const [a,b] = buttonDrawings.get(findButtonGroup('pr')).views;");
  for (const [view, name] of [['a', 'alpha'], ['b', 'beta']]) {
    await run(`runSplitButton(${view}, { target: pageTargetOfUrl(location.href), bodyPress: true })`);
    run.advance();
    assert.match(run('failureNotice.identity'), new RegExp(name));
  }
});

test('a waiting notice with no anchor does not hold back a drawn button', async () => {
  const harness = page();
  const { run } = harness;
  mountSavedGroup(harness, 'pr', [savedButton('alpha')]);
  run(`
    const [a] = buttonDrawings.get(findButtonGroup('pr')).views;
    const target = pageTargetOfUrl(location.href);
    const missing = splitButtonIdentity(target, 'repo', 'not drawn yet');
    const ready = drawingIdentityOn(a, target);
    const failure = { failure_code: 'app_reply_lost' };
    queueFailureNotice({ kind: 'repo', identity: missing, failure });
    queueFailureNotice({ kind: 'pr', identity: ready, failure, view: a });
  `);
  await run('tryInsertButton()');
  assert.equal(run('failureNotice?.identity'), run('ready'));
  run.advance();
  assert.deepEqual(JSON.parse(run('JSON.stringify([...waitingNotices.keys()])')), [run('missing')]);
});

for (const route of ['another PR', 'another PR before redraw', 'another PR with handover', 'Commits']) {
  test(`an unanswered run follows its execution identity through ${route}`, async () => {
    let reply;
    let requests = 0;
    const old = page(() => { requests++; return new Promise(resolve => { reply = resolve; }); });
    const start = old.context.location.href;
    const pending = press(old.run);
    old.context.location.href = route === 'Commits' ? start + '/commits' : start.replace('/7', '/8');
    old.run('onUrlChange()');
    reply({ success: false, failure_code: 'app_reply_lost' });
    await pending;
    let current = old;
    if (route.endsWith('handover')) {
      delete old.context.chrome.runtime.id;
      current = page(undefined, old.context.document, old.context.location.href);
    }
    if (route !== 'Commits') current.context.location.href = start;
    if (route.endsWith('before redraw')) {
      await current.run('runSplitButton(view, { target: pageTargetOfUrl(location.href), bodyPress: true })');
      assert.equal(requests, 1);
    } else await current.run('tryInsertButton()');
    assert.equal(current.run('failureNotice?.failure.failure_code'), 'app_reply_lost');
  });
}

for (const visibility of ['offscreen', 'hidden tab']) {
  test(`an unseen notice (${visibility}) survives a marked body press and blocks a resend until seen`, async () => {
    let requests = 0;
    const { run, context } = page(async () => { requests++; return { success: false, failure_code: 'app_reply_lost' }; });
    context.outsideViewport = visibility === 'offscreen';
    context.document.hidden = visibility === 'hidden tab';
    await press(run);
    await run('runSplitButton(view, { target: pageTargetOfUrl(location.href), bodyPress: true })');
    assert.equal(run('failureNotice?.failure.failure_code'), 'app_reply_lost');
    run('splitButtonRuns.clear(failureNotice.identity, splitButtonRuns.tokenOf(failureNotice.identity))');
    await press(run);
    assert.equal(requests, 1);
    assert.equal(run('failureNotice.view'), context.view);
    context.outsideViewport = false;
    context.document.hidden = false;
    run("document.dispatchEvent(new Event('visibilitychange'))");
    run.advance();
    await press(run);
    assert.equal(requests, 2);
  });
}

test('Escape leaves a failure notice in place while GitHub has focus', async () => {
  const { run, context, Element, documentEvents } = page(async () => ({ success: false, error: 'unknown' }));
  await press(run);
  context.document.activeElement = new Element('input');
  documentEvents.keydown.forEach(listener => listener({
    key: 'Escape', stopPropagation: () => assert.fail('Escape was intercepted'), preventDefault: () => assert.fail('Escape default was prevented'),
  }));
  assert.ok(run('failureNotice'));
  context.document.activeElement = Object.assign(new Element('button'), { closest: () => context.view.body });
  let intercepted = false;
  documentEvents.keydown.forEach(listener => listener({
    key: 'Escape', stopPropagation() { intercepted = true; }, preventDefault() {},
  }));
  assert.equal(intercepted, true);
  assert.equal(run('failureNotice'), null);
});

test('failure notice uses the space above a button at the bottom of the viewport', () => {
  const { run } = page();
  assert.equal(run('failureNoticePosition({ left: 20, top: 670, bottom: 698 }, 120, 900, 0, 0, 90, 700).top'), 572);
  assert.equal(run('failureNoticePosition({ left: 20, top: 610, bottom: 698 }, 120, 900, 0, 0, 650, 700).top'), -48);
});

for (const route of ['body', 'caret', 'handover']) {
  test(`an unknown list result in another search is shown before sending again via ${route}`, async () => {
    const old = listPage();
    let requests = 0;
    let reply;
    const send = () => {
      requests++;
      return requests === 1 ? new Promise(resolve => { reply = resolve; }) : Promise.resolve({ success: false });
    };
    old.context.chrome.runtime.sendMessage = send;
    const button = harness => harness.run("createCommandButton({face:'Open',command:'claude'},0,'pr-list')").children;
    const first = button(old)[0].events.click(trustedClick);
    const original = old.context.location.href;
    old.context.location.href += '?q=other';
    old.run('onUrlChange()');
    reply({ success: false, failure_code: 'app_reply_lost' });
    await first;
    let next = old;
    if (route === 'handover') {
      delete old.context.chrome.runtime.id;
      next = page(send, old.context.document, old.context.location.href);
      next.context.location.href = original;
      next.context.rows = old.context.rows;
      next.run("readListSelection = () => ({ rows, mode: 'native', selected: rows }); onUrlChange();");
    }
    const [body, caret] = button(next);
    if (route === 'body') next.run(`
      const known = { search: pageURLIdentity(location.href), listKey: listRunKey(pageTargetOfUrl(location.href)), kind: 'pr-list', seen: true };
      installListResult(known, [{ key: rows[0].key, success: true },
        { key: 'another-row', success: false, command_not_sent: true }], null, false);
      listRuns.set(known.search, known);
    `);
    const press = () => (route === 'caret' ? caret : body).events.click(trustedClick);
    await press();
    assert.equal(requests, 1);
    if (route === 'handover') assert.equal(next.run('currentListRun().copy.glyph'), 'warning');
    else {
      assert.equal(next.run('failureNotice.failure.failure_code'), 'app_reply_lost');
      assert.equal(next.run('currentListRun() === (typeof known === "undefined" ? undefined : known)'), true);
      if (route === 'body') {
        next.advance();
        next.context.location.href = original;
        next.run('onUrlChange(); paintListResults(rows)');
        assert.equal(next.run('currentListRun().copy.glyph'), 'warning');
        next.context.location.href = original + '?q=other';
        next.run('onUrlChange()');
      }
    }
    next.advance();
    await press();
    if (route === 'caret') {
      next.run("notePopover.input.value = 'draft'");
      await next.run('submitNote(notePopover)');
    }
    assert.equal(requests, 2);
  });
}

for (const busy of [false, true]) {
  test(`handover keeps a mixed list reply ${busy ? 'while it waits for the next frame' : 'after drawing'}`, async () => {
    const old = listPage();
    let resume;
    if (busy) old.context.requestAnimationFrame = callback => { resume = callback; };
    const pending = old.finish();
    if (!busy) await pending;
    delete old.context.chrome.runtime.id;
    const next = page(undefined, old.context.document, old.context.location.href);
    await next.run('tryInsertButton()');
    assert.match(next.run('currentListRun()?.copy.title') ?? '', /1 opened.*1 failed/i);
    assert.match(old.summaryAnchor.summary.textContent, /1 opened.*1 failed/i);
    assert.equal(next.run('currentListRun().byKey.size'), 2);
    resume?.();
    await pending;
  });
}

test('handover restores rows selected in owned checkboxes', () => {
  const old = listPage({ native: false });
  old.run("listSelectionState = { kind: 'pr-list', mode: 'owned', rows };");
  delete old.context.chrome.runtime.id;
  const next = page(undefined, old.context.document, old.context.location.href);
  const rows = [old.row('o/r/pr/7', '7'), old.row('o/r/pr/8', '8')];
  next.context.rows = rows;
  next.run("syncListSelectionControls('pr-list', rows, 'owned')");
  assert.deepEqual(rows.map(row => row.ownedCheckbox.checked), [true, true]);
});

test('handover places a queued unknown before a run still waiting for an answer', async () => {
  const old = page();
  old.run(`
    const target = pageTargetOfUrl(location.href);
    queueFailureNotice({ identity: splitButtonIdentity(target, 'pr', 'alpha'), kind: 'pr', failure: { failure_code: 'app_reply_lost' } });
    splitButtonRuns.start(splitButtonIdentity(target, 'pr', 'beta'));
  `);
  delete old.context.chrome.runtime.id;
  const next = page(undefined, old.context.document);
  assert.deepEqual(JSON.parse(next.run('JSON.stringify([...waitingNotices.keys()].map(key => JSON.parse(key).at(-1)))')),
    ['alpha', 'beta']);
});

test('an unseen notice waiting behind a note survives a move to Commits', async () => {
  const { run, context } = page();
  run(`
    view.caret = document.createElement('button'); view.before = [];
    openNotePopover(view);
    publishFailureNotice({ identity: drawingIdentityOn(view, pageTargetOfUrl(location.href)),
      kind: 'pr', view, failure: { failure_code: 'app_reply_lost' } });
  `);
  context.location.href += '/commits';
  await run('tryInsertButton()');
  assert.equal(run('failureNotice?.failure.failure_code'), 'app_reply_lost');
});

for (const control of ['body', 'caret']) {
  test(`a handed-over duplicate uses the pressed ${control} anchor without sending`, async () => {
    const old = page();
    const a = savedButton('alpha'), b = savedButton('beta'), duplicate = { ...b, face: 'Alias', label: 'Alias' };
    old.context.configs = [a, b];
    old.run(`
      const target = pageTargetOfUrl(location.href);
      for (const config of configs) queueFailureNotice({ identity: splitButtonIdentity(target, 'pr',
        buttonFingerprint(config)), kind: 'pr', failure: { failure_code: 'app_reply_lost' } });
    `);
    delete old.context.chrome.runtime.id;
    const next = page(() => assert.fail('unknown result was resent'), old.context.document);
    const mount = mountSavedGroup(next, 'pr', [a, b, duplicate]);
    await next.run('tryInsertButton()');
    assert.match(next.run('failureNotice.identity'), /alpha/);
    const [body, caret] = mount.views().at(-1).children;
    await (control === 'body' ? body : caret).events.click(realClick);
    assert.equal(next.run('failureNotice.view.body'), body);
  });
}

test('list copy waits for native selection repair even if the page redraws', async () => {
  const harness = listPage();
  let resume;
  harness.context.requestAnimationFrame = callback => { resume = callback; };
  const pending = harness.finish();
  assert.ok(resume);
  harness.run('paintListResults(rows)');
  const prematureSummary = harness.summaryAnchor.summary;
  resume();
  await pending;
  assert.equal(prematureSummary, undefined);
  assert.equal(harness.run('currentListRun().repaired'), true);
  assert.doesNotMatch(harness.summaryAnchor.summary.textContent, /Select only the failed rows first/);
});

for (const navigate of [false, true]) {
  test(`an edited button's unknown outcome falls back to the can${navigate ? ' after returning to the PR' : ''}`, async () => {
    let reply;
    const harness = page(() => new Promise(resolve => { reply = resolve; }));
    const { run, context } = harness;
    const mount = mountSavedGroup(harness, 'pr', [savedButton('before')]);
    const original = mount.views()[0].children[0];
    const pending = original.events.click(realClick);
    await mount.change([savedButton('after')]);
    original.isConnected = false;
    const href = context.location.href;
    if (navigate) {
      context.location.href = href.replace('/7', '/8');
      run('onUrlChange()');
    }
    reply({ success: false, failure_code: 'app_reply_lost' });
    await pending;
    if (navigate) {
      context.location.href = href;
      run('onUrlChange()');
      mountSavedGroup(harness, 'pr', [savedButton('after')]);
      await run('tryInsertButton()');
    }
    assert.equal(run('failureNotice?.failure.failure_code'), 'app_reply_lost');
    assert.equal(run('failureAnchor(failureNotice.identity, failureNotice.kind, failureNotice.view)'),
      run("optionsCanAnchors.get('options:pr')"));
  });
}

test('a visible notice keeps its original side when scrolling makes room below', async () => {
  const harness = page(async () => ({ success: false, failure_code: 'app_reply_lost' }));
  let bottom = 698;
  harness.context.view.body.getBoundingClientRect = () => ({ left: 20, top: bottom - 28, bottom });
  await press(harness.run);
  assert.equal(harness.run('failureNotice.root.style.top'), '634px');
  bottom = 500;
  await harness.run('tryInsertButton()');
  assert.equal(harness.run('failureNotice.root.style.top'), '436px');
});

test('an undrawn current-search result takes priority over another search’s unknown result', async () => {
  const { run, context, summaryAnchor } = listPage();
  context.chrome.runtime.sendMessage = () => assert.fail('the press must reveal a result');
  run(`
    const current = currentListRun();
    installListResult(current, items, null, false);
    const other = { ...current, search: current.search + '?q=other' };
    installListResult(other, [], { failure_code: 'app_reply_lost' }, false);
    listRuns.set(other.search, other);
  `);
  await run("createCommandButton({ face: 'Open', command: 'echo ok' }, 0, 'pr-list')").events.click(trustedClick);
  assert.match(summaryAnchor.summary.textContent, /1 opened.*1 failed/i);
  assert.equal(run('currentListRun() === current && listRuns.get(other.search) === other'), true);
});

test('a marked body reveals its unseen result even when another notice is visible', async () => {
  const harness = page(() => assert.fail('the press must reveal a result'));
  harness.context.outsideViewport = true;
  const { run } = harness;
  mountSavedGroup(harness, 'pr', ['alpha', 'beta'].map(name => savedButton(name)));
  run(`
    const [a, b] = buttonDrawings.get(findButtonGroup('pr')).views;
    const target = pageTargetOfUrl(location.href);
    const identity = drawingIdentityOn(b, target);
    splitButtonRuns.finish(identity, splitButtonRuns.start(identity), 'unknown');
    for (const view of [a, b]) publishFailureNotice({
      view, identity: drawingIdentityOn(view, target), kind: 'pr', failure: { failure_code: 'app_reply_lost' },
    });
  `);
  assert.match(run('failureNotice.identity'), /alpha/);
  await run('runSplitButton(b, { target, bodyPress: true })');
  assert.equal(run('failureNotice.view'), run('b'));
});

test('a repository button reveals the unseen PR-page outcome on the code tab before running again', async () => {
  let requests = 0;
  const { run, context, advance } = page(async () => {
    requests++;
    return { success: false, failure_code: 'app_reply_lost' };
  });
  run("view.kind = 'repo'; view.action = 'execute_repo_command'");
  await press(run);
  advance(900);
  context.location.href = 'https://github.com/o/r';
  run('onUrlChange()');
  await press(run);
  assert.equal(requests, 1);
  assert.equal(run('failureNotice?.failure.failure_code'), 'app_reply_lost');
});

test('returning to a sending search closes the note without discarding its draft', async () => {
  const { run, context, summaryAnchor } = listPage();
  const search = context.location.href;
  let reply;
  context.chrome.runtime.sendMessage = () => new Promise(resolve => { reply = resolve; });
  const group = run("createCommandButton({face:'Open',command:'claude'},0,'pr-list')");
  const [button, caret] = group.children;
  const pending = button.events.click(trustedClick);
  context.location.href += '?q=other';
  run('onUrlChange()');
  reply({ success: false, failure_code: 'app_reply_lost' });
  await pending;
  caret.events.click(trustedClick);
  run.advance();
  caret.events.click(trustedClick);
  run("notePopover.input.value = 'draft'");
  context.location.href += '#row';
  run('onUrlChange()');
  assert.ok(run('notePopover'));
  context.location.href = search;
  run('onUrlChange(); paintListResults(rows)');
  assert.equal(run('notePopover'), null);
  assert.match(summaryAnchor.summary.textContent, /Check the terminal first/);
  caret.events.click(trustedClick);
  assert.equal(run('notePopover.input.value'), 'draft');
});

test('a briefly visible unknown list summary blocks another run and survives a search change', async () => {
  const { run, context, advance, summaryAnchor } = listPage();
  let requests = 0;
  context.chrome.runtime.sendMessage = async () => {
    requests++;
    return { success: false, failure_code: 'app_reply_lost' };
  };
  const button = run("createCommandButton({face:'Run',command:'echo list'},0,'pr-list')");
  await button.events.click(trustedClick);
  advance(900);
  await button.events.click(trustedClick);
  assert.equal(requests, 1);
  const search = context.location.href;
  context.location.href += '?q=other';
  run('onUrlChange()');
  advance();
  context.location.href = search;
  run('onUrlChange(); paintListResults(rows)');
  assert.match(summaryAnchor.summary.textContent, /Check the terminal first/);
  advance();
  await button.events.click(trustedClick);
  assert.equal(requests, 2);
});

test('a seen unknown list result does not block a different button after handover', async () => {
  const old = listPage();
  const button = (page, command) => page.run(`createCommandButton({face:'Run',command:'${command}'},0,'pr-list')`);
  old.context.chrome.runtime.sendMessage = async () => ({ success: false, failure_code: 'app_reply_lost' });
  await button(old, 'echo first').events.click(trustedClick);
  assert.match(old.summaryAnchor.summary.textContent, /Check the terminal first/);
  old.advance();
  delete old.context.chrome.runtime.id;
  let requests = 0;
  const next = page(async () => { requests++; return { success: false, command_not_sent: true }; }, old.context.document, old.context.location.href);
  next.context.rows = old.context.rows;
  next.run("readListSelection = () => ({ rows, mode: 'native', selected: rows });");
  await button(next, 'echo second').events.click(trustedClick);
  assert.equal(requests, 1);
});

for (const viaNote of [false, true]) {
  test(`handover preserves a briefly visible lost reply from ${viaNote ? 'a note' : 'a body press'}`, async () => {
    let reject;
    const old = page(() => new Promise((resolve, fail) => { reject = fail; }));
    const pressButton = harness => harness.run("runSplitButton(view, { target: pageTargetOfUrl(location.href) })");
    const mount = harness => harness.run("view = commandViews.get(createCommandButton({face:'Run',command:'claude'},0,'pr'))");
    mount(old);
    if (viaNote) old.run("openNotePopover(view); notePopover.input.value = 'unsent note'");
    const pending = viaNote ? old.run('submitNote(notePopover)') : pressButton(old);
    delete old.context.chrome.runtime.id;
    reject(new Error('The message port closed before a response was received.'));
    await pending;
    assert.match(old.run(viaNote ? 'notePopover.status.textContent' : 'failureNotice.root.textContent'), /Could not confirm/i);
    old.advance(75);

    let requests = 0;
    const next = page(async () => { requests++; return { success: true }; }, old.context.document);
    mount(next);
    next.run('flushPendingFailureNotice()');
    assert.match(next.run('failureNotice.root.textContent'), /Could not confirm/i);
    await pressButton(next);
    assert.equal(requests, 0);
    next.advance();
    if (viaNote) {
      next.run('openNotePopover(view)');
      assert.equal(next.run('notePopover.input.value'), 'unsent note');
    }
    await pressButton(next);
    assert.equal(requests, 1);
  });
}

for (const interruptedBy of ['viewport', 'hidden tab']) {
  test(`visible time starts over after interruption by ${interruptedBy}`, async () => {
    let requests = 0;
    const { run, context, advance } = page(async () => {
      requests++;
      return { success: false, failure_code: 'app_reply_lost' };
    });
    await press(run);
    advance(900);
    await press(run);
    assert.equal(requests, 1);
    if (interruptedBy === 'viewport') {
      context.outsideViewport = true;
      run('outcomeObserver.observe(failureNotice.root)');
      context.outsideViewport = false;
      run('outcomeObserver.observe(failureNotice.root)');
    } else {
      for (const hidden of [true, false]) {
        context.document.hidden = hidden;
        run("document.dispatchEvent(new Event('visibilitychange'))");
      }
    }
    advance(900);
    await press(run);
    assert.equal(requests, 1);
    advance();
    await press(run);
    assert.equal(requests, 2);
  });
}

for (const focus of ['body', 'summary close']) test(`an unseen unknown outcome off screen ignores Escape from ${focus}`, async () => {
  const { run, context } = page(async () => ({ success: false, failure_code: 'app_reply_lost' }));
  context.outsideViewport = true;
  await press(run);
  if (focus === 'summary close') run(`
    const summaryClose = document.createElement('button');
    summaryClose.closest = selector => selector.includes('.terminal-list-result-summary') ? summaryClose : null;
    summaryClose.focus();
  `);
  let prevented = 0;
  const escape = () => {
    context.escape = { type: 'keydown', key: 'Escape', stopPropagation() {}, preventDefault() { prevented++; } };
    run('document.dispatchEvent(escape)');
  };
  escape();
  assert.equal(prevented, 0);
  assert.equal(run('waitingNotices.size'), 1);
  context.outsideViewport = false;
  run('outcomeObserver.observe(failureNotice.root)');
  escape();
  assert.equal(prevented, 1);
  assert.equal(run('waitingNotices.size'), 0);
});

test('notes of a repository button stay with their pull request', () => {
  const old = page();
  const { run, context } = old;
  run("view.kind = 'repo'; view.before = []; view.caret = document.createElement('button'); openNotePopover(view); notePopover.input.value = 'seven'; closeNotePopover()");
  context.location.href = 'https://github.com/o/r/pull/8';
  run('openNotePopover(view)');
  assert.equal(run('notePopover.input.value') ?? '', '');
  run("notePopover.input.value = 'eight'; closeNotePopover()");
  context.location.href = 'https://github.com/o/r/pull/7';
  run('openNotePopover(view)');
  assert.equal(run('notePopover.input.value'), 'seven');
  delete context.chrome.runtime.id;
  const next = page(undefined, context.document, context.location.href);
  next.run("view.kind = 'repo'; view.before = []; view.caret = document.createElement('button'); openNotePopover(view)");
  assert.equal(next.run('notePopover.input.value'), 'seven');
  next.run('closeNotePopover()');
  next.context.location.href = 'https://github.com/o/r/pull/8';
  next.run('openNotePopover(view)');
  assert.equal(next.run('notePopover.input.value'), 'eight');
});

for (const list of [false, true]) {
  test(`pressing again keeps the notice that is already there (${list ? 'cross-search list' : 'detail'})`, async () => {
    const harness = list ? listPage() : page();
    const { run, context, advance } = harness;
    let requests = 0;
    context.chrome.runtime.sendMessage = async () => {
      requests++;
      return { success: false, failure_code: 'app_reply_lost' };
    };
    const button = list ? run("createCommandButton({face:'Run',command:'echo list'},0,'pr-list')") : null;
    const click = () => list ? button.events.click(trustedClick) : press(run);
    await click();
    if (list) {
      context.location.href += '?q=other';
      run('onUrlChange()');
      await click();
    }
    const root = run('failureNotice.root');
    advance(600);
    await click();
    assert.ok(run('failureNotice.root') === root);
    advance(400);
    await click();
    assert.equal(requests, 2);
  });
}

test('pressing again moves an offscreen notice below the same button', async () => {
  let requests = 0;
  const { run, context, advance } = page(async () => {
    requests++;
    return { success: false, failure_code: 'app_reply_lost' };
  });
  let bottom = 698;
  context.view.body.getBoundingClientRect = () => ({ left: 20, top: bottom - 28, bottom });
  await press(run);
  const root = run('failureNotice.root');
  assert.equal(root.style.top, '634px');

  bottom = 28;
  await run('tryInsertButton()');
  assert.equal(root.style.top, '-36px');
  context.outsideViewport = true;
  run('outcomeObserver.observe(failureNotice.root)');
  await press(run);
  assert.equal(run('failureNotice.root'), root);
  assert.ok(parseInt(root.style.top, 10) >= bottom, `notice stayed offscreen at ${root.style.top}`);
  assert.equal(requests, 1);

  context.outsideViewport = false;
  run('outcomeObserver.observe(failureNotice.root)');
  advance();
  await press(run);
  assert.equal(requests, 2);
});

test('pressing again keeps the more visible side and the original timer', async () => {
  let requests = 0;
  const { run, context, advance, Element } = page(async () => {
    requests++;
    return { success: false, failure_code: 'app_reply_lost' };
  });
  context.document.documentElement.clientHeight = 240;
  const rect = Element.prototype.getBoundingClientRect;
  Element.prototype.getBoundingClientRect = function () {
    return this.className === 'terminal-failure-notice' ? { width: 120, height: 150 } : rect.call(this);
  };
  let top = 170;
  context.view.body.getBoundingClientRect = () => ({ left: 20, top, bottom: top + 27 });
  await press(run);
  const root = run('failureNotice.root');
  top = 149;
  await run('tryInsertButton()');
  assert.equal(root.style.top, '-9px');
  advance(600);
  await press(run);
  assert.equal(run('failureNotice.root'), root);
  assert.equal(root.style.top, '-9px');
  assert.equal(requests, 1);
  advance(400);
  await press(run);
  assert.equal(requests, 2);
});

test('initial notice placement chooses the side with more visible height', () => {
  const { run } = page();
  assert.equal(run('failureNoticePosition({ left: 20, top: 149, bottom: 176 }, 120, 900, 0, 0, 150, 240).top'), -9);
});
