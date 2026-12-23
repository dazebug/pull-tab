// The service worker's side of a click-time claude note, run for real: extension/background.js in a
// realm of its own (tests/worker-harness.js), driven through its runtime and icon listeners, with the
// native host's inbox as the observation. Run with `node --test` from the repo root.
const assert = require('node:assert/strict');
const { test } = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { loadWorker, PAGES, NATIVE_HOST } = require('./worker-harness.js');

// This realm builds what a content script would send, from the same defaults.js
const readExtension = name => fs.readFileSync(path.join(__dirname, '../extension', name), 'utf8');
vm.runInThisContext(readExtension('i18n.js'));
vm.runInThisContext(readExtension('defaults.js'));
const { catalogueBackend } = require('./chrome-messages.js');
vm.runInThisContext('({ installMessageBackend })').installMessageBackend(catalogueBackend('en'));
const { BUTTON_KINDS, MAX_CLAUDE_INPUTS, buttonFingerprint, pageTargetOfUrl, buildListBatchMessage } =
  vm.runInThisContext('({ BUTTON_KINDS, MAX_CLAUDE_INPUTS, buttonFingerprint, pageTargetOfUrl, buildListBatchMessage })');

const cp = (...points) => String.fromCodePoint(...points);
const DETAIL_ACTION = { pr: 'execute_command', issue: 'execute_issue_command', repo: 'execute_repo_command' };
const LIST_KINDS = new Set(['pr-list', 'issue-list']);
const preset = id => Object.values(BUTTON_KINDS).flatMap(kind => kind.presets).find(p => p.id === id);
const kindOf = id => Object.entries(BUTTON_KINDS).find(([, kind]) => kind.presets.some(p => p.id === id))[0];
const stored = ({ face = 'x', command, claudeInputs = [] }) => ({ face, label: 'label', command, claudeInputs: [...claudeInputs] });

// What each page kind's click hands the app as variables, in the worker's own order
const VARIABLES = {
  pr: { repo: 'r', owner: 'o', number: '7', branch: 'feat/x', main: 'main', branch_underbar: 'feat_x', base: 'main' },
  issue: { repo: 'r', owner: 'o', number: '3', main: 'main' },
  repo: { repo: 'r', owner: 'o', main: 'main' },
};
const ITEMS = {
  'pr-list': [{ variables: { repo: 'r', owner: 'o', number: '7' } }, { variables: { repo: 'r', owner: 'o', number: '8' } }],
  'issue-list': [{ variables: { repo: 'r', owner: 'o', number: '3' } }, { variables: { repo: 'r', owner: 'o', number: '4' } }],
};

// The native call a click on `kind` must produce: to the host the app registers, a single command, or
// a batch on a list page — its items in the page's order unless a test reorders the page
function expected(kind, command, inputs, items = ITEMS[kind]) {
  const claude = inputs.length ? { claude_inputs: inputs } : {};
  const message = LIST_KINDS.has(kind)
    ? { command, items, ...claude }
    : { command_template: command, variables: VARIABLES[kind], ...claude };
  return { host: NATIVE_HOST, message: { ...message, extension_version: 'unknown' } };
}

// A worker whose storage holds `button` as the first button of `kind`, on a page of `page`'s kind
function workerWith(kind, button, page = kind, extra = {}) {
  return loadWorker({ store: { [BUTTON_KINDS[kind].storageKey]: [button], ...extra }, page: PAGES[page] });
}

// The message a content script sends for button 0 of `kind`. `options.note` is sent only when the key
// is present — a note-less click carries no `note` key at all.
function click(kind, button, options = {}) {
  const shown = options.shown ?? buttonFingerprint(button);
  const page = options.page ?? kind;
  const target = options.target ?? pageTargetOfUrl(PAGES[page].href);
  const hasNote = Object.hasOwn(options, 'note');
  if (LIST_KINDS.has(kind)) {
    const selected = options.selected ?? PAGES[page].selected;
    return hasNote
      ? buildListBatchMessage(0, shown, target, selected, options.note)
      : buildListBatchMessage(0, shown, target, selected);
  }
  const message = { action: DETAIL_ACTION[kind], buttonIndex: 0, shown, target };
  if (hasNote) message.note = options.note;
  return message;
}

const refusals = worker => new Map(Array.from(worker.get('CLAUDE_NOTE_REFUSALS'), ([code, text]) => [code, text]));

test('every shipped preset clicked without a note sends exactly what it sent before', async () => {
  const ids = Object.values(BUTTON_KINDS).flatMap(kind => kind.presets.map(p => p.id));
  assert.equal(ids.length, 13);
  for (const id of ids) {
    const kind = kindOf(id);
    const button = stored(preset(id));
    const worker = workerWith(kind, button);
    const response = await worker.dispatch(click(kind, button));
    assert.equal(response?.success, true, `${id}: ${JSON.stringify(response)}`);
    assert.deepEqual(worker.native(), [expected(kind, button.command, button.claudeInputs)], id);
    assert.ok(worker.storageUntouched(), `${id}: the worker changed what storage handed it`);
  }
});

test('a note joins as the last claude input, once, on every branch', async () => {
  const note = 'look at the retry path first';
  const cases = [
    ['pr', 'pr.review'], ['issue', 'issue.read'], ['repo', 'repo.openClaude'],
    ['pr-list', 'pr-list.checkoutClaude'], ['issue-list', 'issue-list.triageClaude'],
  ];
  for (const [kind, id] of cases) {
    const button = stored(preset(id));
    const worker = workerWith(kind, button);
    const response = await worker.dispatch(click(kind, button, { note }));
    assert.equal(response?.success, true, `${id}: ${JSON.stringify(response)}`);
    assert.deepEqual(worker.native(), [expected(kind, button.command, [...button.claudeInputs, note])], id);
    assert.ok(worker.storageUntouched(), `${id}: the worker changed what storage handed it`);
  }
});

test('a note on the saved issue-list button reaches the worker in its own slot', async () => {
  const note = 'is this issue still open?';
  const fixture = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures/saved-issue-list-buttons.json'), 'utf8'));
  const issueListButton = fixture.issueListButtons[0];
  const issueWorker = workerWith('issue-list', issueListButton);
  const issueResponse = await issueWorker.dispatch(click('issue-list', issueListButton, { note }));
  assert.equal(issueResponse?.success, true, JSON.stringify(issueResponse));
  assert.deepEqual(issueWorker.native(), [expected('issue-list', issueListButton.command, [...issueListButton.claudeInputs, note])]);
  assert.equal(issueWorker.native()[0].message.claude_inputs.length, 6);

  const full = stored({
    command: '{cd} && claude',
    claudeInputs: Array.from({ length: MAX_CLAUDE_INPUTS }, (_, i) => `!echo ${i}`),
  });
  const boundaryWorker = workerWith('issue-list', full);
  const boundaryResponse = await boundaryWorker.dispatch(click('issue-list', full, { note }));
  assert.equal(boundaryResponse?.success, true, JSON.stringify(boundaryResponse));
  const payload = boundaryWorker.native()[0].message.claude_inputs;
  assert.equal(payload.length, MAX_CLAUDE_INPUTS + 1);
  assert.equal(payload.at(-1), note);
});

test('the note sent is the worker\'s own verdict on it, after the stored inputs as a click sends them', async () => {
  const button = stored({ command: '{cd} && claude', claudeInputs: ['  !gh pr diff {number}  ', '', '   '] });
  const worker = workerWith('pr', button);
  const response = await worker.dispatch(click('pr', button, { note: '   look here   ' }));
  assert.equal(response?.success, true, JSON.stringify(response));
  assert.deepEqual(worker.native(), [expected('pr', button.command, ['!gh pr diff {number}', 'look here'])]);
});

test('a refused note never reaches the native host, and is refused before anything is read', async () => {
  const button = stored(preset('pr.review'));
  const listButton = stored(preset('issue-list.triageClaude'));
  const cases = [
    [42, 'not-string'], [null, 'not-string'], [{}, 'not-string'], [[], 'not-string'], [true, 'not-string'],
    ['', 'empty'], ['    ', 'empty'],
    [`a${cp(0xD800)}b`, 'unpaired-surrogate'], [`a${cp(0xDC00)}`, 'unpaired-surrogate'],
    [`a${cp(10)}b`, 'control-character'], [`a${cp(0x7F)}b`, 'control-character'],
    ['!rm -rf ~', 'leading-character'], ['/login', 'leading-character'], ['#remember', 'leading-character'],
    [`${cp(0x200B)}!x`, 'leading-character'],
    ['look at {repo}', 'braces'], ['{{number}}', 'braces'],
    ['a'.repeat(4097), 'too-long'],
  ];
  for (const [kind, subject] of [['pr', button], ['issue-list', listButton]]) {
    for (const [note, code] of cases) {
      const worker = workerWith(kind, subject);
      const response = await worker.dispatch(click(kind, subject, { note }));
      const label = `${kind} ${JSON.stringify(note).slice(0, 30)}`;
      assert.deepEqual(response, { success: false, error: refusals(worker).get(code), failure_code: 'note_rejected', command_not_sent: true }, label);
      assert.equal(worker.calls.native.length, 0, `${label}: sent anyway`);
      assert.deepEqual(worker.calls.storage, [], `${label}: storage was read before the note was judged`);
      assert.deepEqual(worker.calls.scripting, [], `${label}: the page was read before the note was judged`);
    }
  }
});

test('a note is refused by a button whose command does not start claude', async () => {
  const notTaking = ['pr.checkout', 'pr.worktree', 'issue.open', 'repo.open', 'repo.updateMain']
    .map(id => [kindOf(id), stored(preset(id))]);
  for (const [kind, button] of notTaking) {
    const worker = workerWith(kind, button);
    const response = await worker.dispatch(click(kind, button, { note: 'please' }));
    assert.deepEqual(response, { success: false, error: worker.get('CLAUDE_NOTE_NOT_TAKEN_ERROR'), failure_code: 'note_rejected', command_not_sent: true }, button.command);
    assert.equal(worker.calls.native.length, 0, `${button.command}: sent anyway`);
    assert.ok(worker.calls.storage.length > 0, 'refused before storage was read');
  }
});

test('a note does not get past a changed button or a click from another page', async () => {
  const button = stored(preset('pr.review'));
  const drawn = stored(preset('pr.checkoutClaude'));

  const changed = workerWith('pr', button);
  const refusedButton = await changed.dispatch(click('pr', button, { note: 'hi', shown: buttonFingerprint(drawn) }));
  assert.deepEqual(refusedButton, { success: false, error: changed.get('BUTTON_CHANGED_ERROR'), failure_code: 'button_changed', command_not_sent: true });
  assert.equal(changed.calls.native.length, 0);

  // Clicked on PR 7, but the tab — and so every value read from it — is on PR 8
  const moved = workerWith('pr', button);
  moved.navigate('https://github.com/o/r/pull/8');
  const refusedPage = await moved.dispatch(click('pr', button, { note: 'hi' }), { url: 'https://github.com/o/r/pull/8' });
  assert.deepEqual(refusedPage, { success: false, error: moved.get('PAGE_CHANGED_ERROR'), failure_code: 'page_changed', command_not_sent: true });
  assert.equal(moved.calls.native.length, 0);
});

test('the final gate refuses a note whose page moved after every earlier read had answered', async () => {
  // The page moves on its own, right after the last read before the gate has answered — not inside the
  // gate's read — so it moves whether or not a gate is there to see it. Another page, not a sub-path:
  // `/pull/7/files` is still PR 7 to the gate.
  const cases = [
    ['pr', 'pr.review', 'repoMainBranch', 'https://github.com/o/r/pull/8'],
    ['issue', 'issue.read', 'repoMainBranch', 'https://github.com/o/r/issues/4'],
    ['repo', 'repo.openClaude', 'repoMainBranch', 'https://github.com/o/other'],
    ['pr-list', 'pr-list.checkoutClaude', 'readListSelectionFromPage', 'https://github.com/o/other/pulls'],
    ['issue-list', 'issue-list.triageClaude', 'readListSelectionFromPage', 'https://github.com/o/other/issues'],
  ];
  for (const [kind, id, lastRead, movedTo] of cases) {
    const button = stored(preset(id));
    const worker = workerWith(kind, button);
    let moved = false;
    worker.afterAnswer(lastRead, () => {
      worker.navigate(movedTo);
      moved = true;
    });
    const response = await worker.dispatch(click(kind, button, { note: 'hi' }));
    assert.equal(moved, true, `${kind}: the page never moved`);
    assert.deepEqual(worker.native(), [], `${kind}: sent past a moved page`);
    assert.deepEqual(response, { success: false, error: worker.get('PAGE_CHANGED_ERROR'), failure_code: 'page_changed', command_not_sent: true }, kind);
    assert.equal(worker.calls.scripting.at(-1), 'readCurrentHref', `${kind}: the gate was not the last read`);
  }
});

test('a list note does not survive a selection the worker reads differently', async () => {
  const button = stored(preset('pr-list.checkoutClaude'));
  const worker = loadWorker({
    store: { [BUTTON_KINDS['pr-list'].storageKey]: [button] },
    page: { ...PAGES['pr-list'], selected: [{ key: 'o/r/pr/7', title: 'Seven' }] },
  });
  const response = await worker.dispatch(click('pr-list', button, { note: 'hi', selected: PAGES['pr-list'].selected }));
  assert.deepEqual(response, { success: false, error: worker.get('LIST_SELECTION_CHANGED_ERROR'), failure_code: 'selection_changed', command_not_sent: true });
  assert.equal(worker.calls.native.length, 0);
});

test('a click the app refused is the click\'s failure, with the app\'s own reason', async () => {
  // Success on the page means the app took the request; a refusal from the app has to arrive as a
  // failure, not be read as one more success
  const refusal = { success: false, error: 'Variable {base} not provided' };
  for (const [kind, id] of [['pr', 'pr.review'], ['issue', 'issue.read'], ['repo', 'repo.openClaude']]) {
    const button = stored(preset(id));
    const worker = loadWorker({ store: { [BUTTON_KINDS[kind].storageKey]: [button] }, page: PAGES[kind], reply: () => refusal });
    const response = await worker.dispatch(click(kind, button, { note: 'hi' }));
    assert.deepEqual(response, refusal, kind);
    assert.deepEqual(worker.native(), [expected(kind, button.command, [...button.claudeInputs, 'hi'])], kind);
  }
});

test('a batch the app ran in part arrives as the app\'s own result, keyed in the order the worker read', async () => {
  // A batch answers per item, so an item that failed does not fail the click: the app's result comes
  // back whole inside an outer success, and `itemKeys` names the rows in the order the worker read
  // them from the page — the order of the items it sent — not the order the click's snapshot had
  const outcome = { success: false, items: [{ success: true }, { success: false, error: 'worktree already exists' }] };
  for (const [kind, id] of [['pr-list', 'pr-list.checkoutClaude'], ['issue-list', 'issue-list.triageClaude']]) {
    const button = stored(preset(id));
    const current = [...PAGES[kind].selected].reverse();
    const worker = loadWorker({
      store: { [BUTTON_KINDS[kind].storageKey]: [button] },
      page: { ...PAGES[kind], selected: current },
      reply: () => outcome,
    });
    const response = await worker.dispatch(click(kind, button, { note: 'hi' }));
    assert.deepEqual(response, { success: true, batch: outcome, itemKeys: current.map(row => row.key) }, kind);
    // One request, its items in the page's current order — an item that failed is not sent again
    const currentItems = [...ITEMS[kind]].reverse();
    assert.deepEqual(worker.native(), [expected(kind, button.command, [...button.claudeInputs, 'hi'], currentItems)], kind);
  }
});

test('the can opens the requested options location for own kinds only', async () => {
  for (const kind of [...Object.keys(PAGES), 'bogus', 'constructor', undefined]) {
    const worker = loadWorker();
    assert.deepEqual(await worker.dispatch({ action: 'open_options', kind }), { success: true });
    assert.deepEqual(worker.calls.options, [{ optionsKind: Object.hasOwn(PAGES, kind) ? kind : null }]);
  }
});

test('a failed session write still opens the editor from the can and toolbar', async () => {
  const sessionWriteError = new Error('session unavailable');
  const can = loadWorker({ sessionWriteError });
  assert.deepEqual(await can.dispatch({ action: 'open_options', kind: 'pr' }), { success: true });
  const toolbar = loadWorker({ sessionWriteError });
  await toolbar.clickIcon();
  for (const worker of [can, toolbar]) {
    assert.deepEqual(worker.calls.options, [{}]);
    assert.ok(worker.logs.some(args => args.includes(sessionWriteError)));
    assert.deepEqual(worker.calls.native, []);
  }
});

test('opening options reuses the preferred tab and falls back if activation fails', async () => {
  const local = { id: 11, windowId: 1, lastAccessed: 10 };
  const remote = { id: 22, windowId: 2, lastAccessed: 20 };
  for (const { tabs, chosen, fails, toolbar } of [
    { tabs: [] },
    { tabs: [local], chosen: local },
    { tabs: [remote], chosen: remote },
    { tabs: [remote, local], chosen: local, toolbar: true },
    { tabs: [local, remote], chosen: remote, toolbar: true, windowId: 3 },
    { tabs: [remote], chosen: remote, fails: true },
  ]) {
    const worker = loadWorker({ optionsTabs: tabs, activationError: fails && new Error('tab closed') });
    if (toolbar) await worker.clickIcon({ windowId: tabs[0] === local ? 3 : 1 });
    else assert.deepEqual(await worker.dispatch({ action: 'open_options', kind: 'pr' }, { windowId: 1 }), { success: true });
    assert.deepEqual(worker.calls.activations, chosen ? [{
      id: chosen.id, options: { active: true }, session: { optionsKind: { kind: 'pr', tabId: chosen.id } },
    }] : []);
    assert.deepEqual(worker.calls.focusedWindows, chosen && !fails ? [{ id: chosen.windowId, options: { focused: true } }] : []);
    assert.deepEqual(worker.calls.options, !chosen || fails ? [{ optionsKind: 'pr' }] : []);
  }
});

test('the toolbar opens options from the URL without native requests or script injection', async () => {
  for (const [url, kind] of [
    ...Object.entries(PAGES).map(([kind, page]) => [page.href, kind]),
    ['https://github.com/o/r/blob/main/README.md', 'repo'],
    ['https://github.com/settings/profile', null],
    ['https://example.com/o/r', null],
    [undefined, null],
  ]) {
    const worker = loadWorker();
    await worker.clickIcon({ url });
    assert.deepEqual(worker.calls.options, [{ optionsKind: kind }], url);
    assert.deepEqual(worker.calls.native, [], url);
    assert.deepEqual(worker.calls.scripting, [], url);
  }
});

test('every refusal code has one English diagnostic, and none is a message id', () => {
  const worker = loadWorker();
  const codes = Array.from(worker.get('CLAUDE_NOTE_ERRORS'));
  const map = refusals(worker);
  assert.deepEqual([...map.keys()].sort(), [...codes].sort());
  for (const text of [...map.values(), worker.get('CLAUDE_NOTE_NOT_TAKEN_ERROR')]) {
    assert.equal(typeof text, 'string');
    assert.ok(text.length > 0 && !/^ext\./.test(text), JSON.stringify(text));
  }
});

for (const [error, missing] of [
  ['Specified native messaging host not found.', true],
  ['Access to the specified native messaging host is forbidden.', true],
  ['Native host has exited.', false],
  ['Error when communicating with the native messaging host.', false],
  ['Unexpected transport error', false],
]) {
  test(`Native failure preserves the transport verdict: ${error}`, async () => {
    const button = stored({ command: 'echo ok' });
    const worker = loadWorker({
      store: { [BUTTON_KINDS.pr.storageKey]: [button] },
      reply: () => { throw new Error(error); },
    });
    assert.deepEqual(await worker.dispatch(click('pr', button)), {
      success: false, error, failure_code: missing ? 'native_host_missing' : 'app_reply_lost',
      ...(missing ? { command_not_sent: true } : {}),
    });
  });
}

test('Legacy native refusal keeps the original error without send proof', async () => {
  const button = stored({ command: 'echo ok' });
  const response = { success: false, error: '<img onerror=alert(1)>' };
  const worker = loadWorker({ store: { [BUTTON_KINDS.pr.storageKey]: [button] }, reply: () => response });
  assert.deepEqual(await worker.dispatch(click('pr', button)), response);
});

test('Failure catalogue covers the contract and requires literal send proof', () => {
  const fixture = require('./fixtures/failure-contract.json');
  const present = vm.runInThisContext('failurePresentation');
  const generic = present({ failure_code: 'future', command_not_sent: true });
  const settings = [];
  for (const code of [...fixture.app, ...fixture.extension]) {
    const result = present({ failure_code: code, command_not_sent: true, variable_name: 'branch' });
    assert.notEqual(result.title, generic.title, code);
    if (result.settings) settings.push(code);
  }
  assert.deepEqual(settings.sort(), [...fixture.settings].sort());
  const unknown = present({ failure_code: 'app_reply_lost', command_not_sent: true });
  for (const value of [1, 'true', false, undefined]) {
    assert.deepEqual(present({ failure_code: 'terminal_missing', command_not_sent: value }), unknown);
  }
});

test('settings sends only the allowlisted action and code after a user gesture', async () => {
  const worker = loadWorker({ reply: () => ({ success: false, error: 'command_template is required' }) });
  const request = { action: 'open_settings', failure_code: 'terminal_missing', command_template: 'ignore' };
  assert.equal((await worker.dispatch(request)).success, false);
  assert.equal((await worker.dispatch({ ...request, isUserGesture: true, failure_code: 'app_reply_lost' })).success, false);
  assert.deepEqual(worker.native(), []);
  assert.deepEqual(await worker.dispatch({ ...request, isUserGesture: true }),
    { success: false, error: 'command_template is required' });
  assert.deepEqual(worker.native(), [
    { host: NATIVE_HOST, message: { action: 'open_settings', failure_code: 'terminal_missing' } },
  ]);
});

test('a batch refusal preserves the envelope, row metadata and key order', async () => {
  const kind = 'pr-list';
  const button = stored({ command: 'echo {number}' });
  const batch = {
    success: false, error: 'missing value', failure_code: 'variable_missing', command_not_sent: true,
    items: [
      { success: false, error: 'missing value', failure_code: 'variable_missing', command_not_sent: true, variable_name: 'repo' },
      { success: false, error: 'rejected batch', failure_code: 'batch_rejected', command_not_sent: true },
    ],
  };
  const worker = loadWorker({
    page: PAGES[kind], store: { [BUTTON_KINDS[kind].storageKey]: [button] }, reply: () => batch,
  });
  assert.deepEqual(await worker.dispatch(click(kind, button)), {
    success: true, batch, itemKeys: PAGES[kind].selected.map(row => row.key),
  });
});


test('open_options reports success and failure without sending an execution request', async () => {
  const worker = loadWorker();
  let calls = 0;
  worker.get('chrome.runtime').openOptionsPage = async () => { calls++; };
  assert.deepEqual(await worker.dispatch({ action: 'open_options' }), { success: true });
  worker.get('chrome.runtime').openOptionsPage = () => { calls++; throw new Error('not available'); };
  assert.deepEqual(await worker.dispatch({ action: 'open_options' }), { success: false });
  assert.equal(calls, 2);
  assert.deepEqual(worker.native(), []);
});

test('only extension install and update announce the loaded manifest version', async () => {
  const version = '2.0.0 (1a2b3c4d)';
  for (const [reason, sends] of [['install', true], ['update', true], ['chrome_update', false], ['shared_module_update', false]]) {
    const worker = loadWorker({ manifest: { version_name: version }, reply: () => { throw Error('offline'); } });
    worker.install(reason);
    await new Promise(resolve => setImmediate(resolve));
    assert.deepEqual(worker.native(), sends
      ? [{ host: NATIVE_HOST, message: { action: 'hello', extension_version: version } }]
      : []);
    assert.deepEqual(worker.logs, []);
  }
});

test('execution sends the loaded version rather than content-supplied metadata', async () => {
  const kind = 'pr';
  const button = stored({ command: 'echo {number}' });
  const version = '2.0.0 (1a2b3c4d)';
  const worker = loadWorker({ manifest: { version_name: version }, store: { [BUTTON_KINDS[kind].storageKey]: [button] } });
  await worker.dispatch({ ...click(kind, button), extension_version: 'override' });
  assert.equal(worker.native()[0]?.message.extension_version, version);
});

test('reload injects manifest files independently and skips sleeping or ready tabs', async () => {
  const rule = { matches: ['https://github.com/*/*'], css: ['page.css'], js: ['defaults.js', 'content.js'] };
  const calls = [];
  const worker = loadWorker({ manifest: { content_scripts: [rule] } });
  worker.get('chrome').tabs.query = async query => {
    assert.deepEqual(JSON.parse(JSON.stringify(query)), { url: rule.matches });
    return [1, 2, 3, 4, 5, 6, 7, 8].map(id => ({ id, discarded: id === 2 }));
  };
  worker.get('chrome').scripting.executeScript = async ({ target, files, func }) => {
    calls.push([target.tabId, files ? Array.from(files) : 'probe']);
    if (target.tabId === 3) return [{ result: true }];
    if (target.tabId === 4) throw Error('tab closed');
    if (target.tabId === 5) return new Promise(() => {});
    if (!files && target.tabId >= 6) return [{ result: vm.runInNewContext(`(${func})()`, {
      document: {
        documentElement: { dataset: target.tabId === 8 ? { pullTabHandover: '' } : {} },
        querySelectorAll() { return target.tabId === 7 ? [] : [{ value: 'unsaved legacy note' }]; },
        querySelector(selector) {
          const matches = selector.split(', ').includes('.terminal-cmd-btn:disabled');
          return target.tabId === 7 && matches ? { className: 'terminal-cmd-btn', disabled: true } : null;
        },
      },
    }) }];
    return [{ result: false }];
  };
  worker.get('chrome').scripting.insertCSS = async ({ target, files }) => {
    calls.push([target.tabId, Array.from(files)]);
  };
  worker.install('chrome_update');
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual(calls, []);
  for (const reason of ['install', 'update']) {
    worker.install(reason);
    await new Promise(resolve => setImmediate(resolve));
    assert.deepEqual(calls, [[1, 'probe'], [3, 'probe'], [4, 'probe'], [5, 'probe'], [6, 'probe'], [7, 'probe'], [8, 'probe'], [1, rule.css], [8, rule.css], [1, rule.js], [8, rule.js]]);
    calls.length = 0;
  }
});
