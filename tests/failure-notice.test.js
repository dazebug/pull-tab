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
      this.style = {};
      this.events = {};
      this.isConnected = true;
      this.textContent = '';
    }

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
