// Replica model and source contracts, without a DOM implementation.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const extension = path.join(__dirname, '../extension');
const read = name => fs.readFileSync(path.join(extension, name), 'utf8');
const source = read('options-replica.js');
const context = vm.createContext({
  window: {},
  Element: class {},
  tr: (key, ...args) => key.replace(/%1\$s/g, String(args[0] ?? '')),
});
vm.runInContext(read('defaults.js'), context, { filename: 'defaults.js' });
vm.runInContext(source, context, { filename: 'options-replica.js' });
const buttonKinds = vm.runInContext('BUTTON_KINDS', context);
const replica = context.window.optionsReplica;
const model = replica.model;
const asArray = value => JSON.parse(JSON.stringify(value));

test('replica publishes one immutable example context and the complete GitHub copy table', () => {
  assert.equal(replica.mount.length, 3);
  assert.equal(typeof replica.focusButton, 'function');
  assert.equal(replica.describePlace('pr'), 'ext.d.replica.place.pr');
  assert.equal(replica.describePlace('issue-list'), 'ext.d.replica.place.issueList');
  assert.equal(replica.getExampleContext(), replica.EXAMPLE_CONTEXT);
  assert.deepEqual(asArray(replica.EXAMPLE_CONTEXT), {
    owner: 'octo-demo',
    repo: 'sample-repo',
    pullRequest: { number: 42, branch: 'example/options', base: 'main', title: 'Add button presets' },
    issue: { number: 17, title: 'Example tracking issue' },
    repoPath: '~/Codes/sample-repo',
  });
  assert.equal(Object.isFrozen(replica.EXAMPLE_CONTEXT), true);
  assert.equal(Object.isFrozen(replica.EXAMPLE_CONTEXT.pullRequest), true);
  assert.equal(Object.isFrozen(replica.EXAMPLE_CONTEXT.issue), true);
  assert.equal(Object.isFrozen(replica.GITHUB_UI_COPY), true);
  assert.ok(Object.values(replica.GITHUB_UI_COPY).every(value => typeof value === 'string'));
  assert.equal(replica.GITHUB_UI_COPY.open, 'Open');
  assert.equal(replica.GITHUB_UI_COPY.pullRequests, 'Pull requests');
  assert.equal(replica.GITHUB_UI_COPY.allIssues, 'All issues');
});

test('the replica adds a caret only to buttons that take a note', () => {
  assert.equal(model.replicaButtonHasCaret({ command: '{cd} && claude', claudeInputs: ['!gh pr view {number}'] }), true);
  assert.equal(model.replicaButtonHasCaret({ command: '{cd}', claudeInputs: ['!gh pr view {number}'] }), false);
});

test('only the trusted drag-generated click for the moved button is suppressed', () => {
  assert.equal(typeof model.shouldSuppressReplicaDragClick, 'function');
  assert.equal(model.shouldSuppressReplicaDragClick('moved', 'moved', { isTrusted: true, detail: 1 }), true);
  assert.equal(model.shouldSuppressReplicaDragClick('moved', 'moved', { isTrusted: false, detail: 0 }), false);
  assert.equal(model.shouldSuppressReplicaDragClick('moved', 'moved', { isTrusted: true, detail: 0 }), false);
  assert.equal(model.shouldSuppressReplicaDragClick('moved', 'other', { isTrusted: true, detail: 1 }), false);
  assert.equal(model.shouldSuppressReplicaDragClick(null, 'moved', { isTrusted: true, detail: 1 }), false);
  assert.equal(/(?:document|root\.ownerDocument)\.addEventListener\('pointerdown', handleReplicaPointerDown, true\)/.test(source), true,
    'a new pointer interaction clears a pending drag click when the drag made no click');
});

test('replica event blocking recognizes an inert surface or inert event-path ancestor', () => {
  assert.equal(typeof model.isReplicaEventBlocked, 'function');
  assert.equal(model.isReplicaEventBlocked([], false), false);
  assert.equal(model.isReplicaEventBlocked([], true), true);
  assert.equal(model.isReplicaEventBlocked([{ inert: true }], false), true);
  assert.equal(model.isReplicaEventBlocked([{ hasAttribute: name => name === 'inert' }], false), true);
  assert.equal(model.isReplicaEventBlocked([{ inert: false }], false), false);
});

test('all replica document and surface interaction listeners ignore events while blocked', () => {
  for (const [name, event] of [
    ['handleReplicaPointerDown', 'PointerEvent'],
    ['handleReplicaClick', 'MouseEvent'],
    ['handleReplicaKeydown', 'KeyboardEvent'],
    ['handleReplicaDragStart', 'DragEvent'],
    ['handleReplicaDragOver', 'DragEvent'],
    ['handleReplicaDrop', 'DragEvent'],
  ]) {
    const start = source.indexOf(`function ${name}(`);
    const end = source.indexOf('\nfunction ', start + 1);
    assert.ok(start >= 0 && end > start, `${name} listener is missing`);
    const handler = source.slice(start, end);
    assert.match(handler, new RegExp(`replicaInteractionIsBlocked\\(event\\)`), `${name} (${event})`);
  }
  assert.doesNotMatch(source, /window\.addEventListener\(/,
    'the replica must not install an unguarded window listener');
  const documentRegistrations = [...source.matchAll(/root\.ownerDocument\.addEventListener\('([^']+)',\s*(\w+)(?:,\s*(true))?\)/g)]
    .map(([, event, handler, capture]) => [event, handler, capture === 'true']);
  assert.deepEqual(documentRegistrations, [
    ['pointerdown', 'handleReplicaPointerDown', true],
  ]);
  const mountStart = source.indexOf('function mountReplica(root, engine, editor) {');
  const mountEnd = source.indexOf('\nfunction ', mountStart + 1);
  const mount = source.slice(mountStart, mountEnd);
  for (const [event, handler, capture] of documentRegistrations) {
    const captureOption = capture ? ', true' : '';
    assert.ok(mount.includes(`ownerDocument.removeEventListener('${event}', ${handler}${captureOption})`),
      `${event} listener must be removed when its root is replaced`);
  }
});

test('GitHub copy and fixed example scenery declare English without labeling user button text', () => {
  assert.equal(/function gh\(key\) \{\s*return `<span[^>]*lang="en"/.test(source), true);
  assert.equal(/function ghScenery\(value\) \{\s*return `<span[^>]*lang="en"/.test(source), true);
  const pageStart = source.indexOf('function renderGitHubPage(kind, snapshot) {');
  const pageEnd = source.indexOf('\nfunction ', pageStart + 1);
  assert.ok(pageStart >= 0 && pageEnd > pageStart);
  const renderer = source.slice(pageStart, pageEnd);
  assert.equal(/replicaEscape\(context\.(?:owner|repo|pullRequest\.(?:title|base|branch)|issue\.title)\)/.test(renderer), false,
    'fixed textual scenery is marked English through its helper');
  assert.equal(/ghScenery\(context\.pullRequest\.title\)/.test(renderer), true);
  assert.equal(/ghScenery\(context\.issue\.title\)/.test(renderer), true);
  assert.equal(/ghScenery\(context\.owner\)/.test(renderer), true);
  assert.equal(/ghScenery\(context\.repo\)/.test(renderer), true);
  const buttonStart = source.indexOf('function renderEditButton(kind, button, loaded, describedBy = \'\') {');
  const buttonEnd = source.indexOf('\nfunction ', buttonStart + 1);
  assert.ok(buttonStart >= 0 && buttonEnd > buttonStart);
  assert.equal(/lang="en"/.test(source.slice(buttonStart, buttonEnd)), false,
    'user supplied button faces and labels inherit no forced language');
});

test('list buttons unavailable on GitHub remain editable and explain the unavailable variable', () => {
  const unsupported = { uid: 'bad', face: '🤖', command: '{cd} && git checkout {branch}', claudeInputs: [] };
  const supported = { uid: 'good', face: '📂', command: '{cd}', claudeInputs: [] };
  const unsupportedInput = { uid: 'bad-input', face: '📝', command: '{cd}', claudeInputs: ['!gh pr view {branch}'] };
  assert.deepEqual(asArray(model.replicaButtonsForSlot('pr-list', [unsupported, supported])), [unsupported, supported]);
  assert.deepEqual(asArray(model.replicaButtonsForSlot('issue-list', [unsupported, supported])), [unsupported, supported]);
  assert.deepEqual(asArray(model.replicaButtonPageStatus('pr-list', unsupported)), {
    hiddenOnGitHub: true,
    unavailableVariables: ['branch'],
  });
  assert.deepEqual(asArray(model.replicaButtonPageStatus('issue-list', supported)), {
    hiddenOnGitHub: false,
    unavailableVariables: [],
  });
  assert.deepEqual(asArray(model.replicaButtonPageStatus('pr-list', unsupportedInput)), {
    hiddenOnGitHub: true,
    unavailableVariables: ['branch'],
  });
  for (const kind of ['pr', 'issue', 'repo']) {
    assert.deepEqual(asArray(model.replicaButtonsForSlot(kind, [unsupported, supported])), [unsupported, supported]);
    assert.equal(model.replicaButtonPageStatus(kind, unsupported).hiddenOnGitHub, false);
  }
  const slotStart = source.indexOf('function renderSlot(kind, snapshot) {');
  const slotEnd = source.indexOf('\nfunction ', slotStart + 1);
  assert.ok(slotStart >= 0 && slotEnd > slotStart);
  const slotRenderer = source.slice(slotStart, slotEnd);
  assert.match(slotRenderer, /\.map\(button => renderReplicaEditEntry\(kind, button/);
  assert.match(slotRenderer, /all\.length, MAX_BUTTONS/);
  assert.match(source, /class="replica-button-hidden-note"/);
});

test('keyboard movement and drag placement produce beforeUid actions without array indexes', () => {
  const buttons = [{ uid: 'a' }, { uid: 'b' }, { uid: 'c' }];
  assert.deepEqual(asArray(model.buttonMoveAction('pr', buttons, 'b', -1)), {
    type: 'button-move', kind: 'pr', uid: 'b', beforeUid: 'a',
  });
  assert.deepEqual(asArray(model.buttonMoveAction('pr', buttons, 'b', 1)), {
    type: 'button-move', kind: 'pr', uid: 'b', beforeUid: null,
  });
  assert.equal(model.buttonMoveAction('pr', buttons, 'a', -1), null);
  assert.equal(model.buttonMoveAction('pr', buttons, 'c', 1), null);
  assert.deepEqual(asArray(model.dropMoveAction('pr', buttons, 'a', 'b', true)), {
    type: 'button-move', kind: 'pr', uid: 'a', beforeUid: 'c',
  });
  assert.deepEqual(asArray(model.dropMoveAction('pr', buttons, 'c', 'a', false)), {
    type: 'button-move', kind: 'pr', uid: 'c', beforeUid: 'a',
  });
  assert.equal(model.dropMoveAction('pr', buttons, 'b', 'b', false), null);
});

test('the selected tab owns focus through the keyboard', () => {
  let focused;
  const panel = { dataset: {}, scrollTop: 0 };
  const order = ['pr', 'pr-list', 'issue', 'issue-list', 'repo'];
  const tabs = order.map(kind => ({
    dataset: { pageKind: kind, focusKey: `page:${kind}` },
    closest: selector => selector === '[role="tab"]' ? tabs[order.indexOf(kind)] : null,
    focus: () => { focused = kind; },
  }));
  const root = {
    ownerDocument: { addEventListener() {}, removeEventListener() {} },
    querySelector: () => panel,
    querySelectorAll: selector => selector === '[data-focus-key]' ? tabs : [],
  };
  const snapshot = { load: { loaded: true }, buttons: Object.fromEntries(order.map(kind => [kind, []])) };
  let panelKind;
  replica.mount(root, { getSnapshot: () => snapshot, subscribe: () => () => {} }, {
    target: () => ({ mode: 'add', kind: panelKind }), select: kind => { panelKind = kind; },
  });
  replica.showPage('issue');
  assert.equal(panelKind, 'issue');
  assert.match(root.innerHTML, /id="replica-tab-issue"[^>]*aria-selected="true" tabindex="0"/);
  for (const [from, key, to] of [
    ['issue', 'End', 'repo'],
    ['repo', 'ArrowRight', 'pr'],
    ['pr', 'ArrowLeft', 'repo'],
    ['repo', 'Home', 'pr'],
  ]) {
    let prevented = false;
    root.onkeydown({ target: tabs[order.indexOf(from)], key, preventDefault: () => { prevented = true; } });
    assert.equal(prevented, true);
    assert.equal(focused, to);
    assert.equal(panelKind, to);
    assert.match(root.innerHTML, new RegExp(`id="replica-tab-${to}"[^>]*aria-selected="true" tabindex="0"`));
  }
  for (const event of [{ key: 'Enter' }, { key: 'End', isComposing: true }, { key: 'End', keyCode: 229 }]) {
    root.onkeydown({ target: tabs[0], ...event, preventDefault: () => assert.fail('key was consumed') });
    assert.equal(focused, 'pr');
  }
});

test('same-face buttons have distinct names that start with their visible text', () => {
  const fixture = vm.createContext({ window: {}, tr: key => key });
  vm.runInContext(read('defaults.js'), fixture);
  vm.runInContext(source.replace(/\}\)\(\);\s*$/, 'window.render = renderEditButton; })();'), fixture);
  const render = fixture.window.render;
  for (const [label, name] of [['Run tests', 'Run, Run tests'], ['Run tests (1)', 'Run, Run tests (1)'], ['', 'Run'], ['Run', 'Run']]) {
    const html = render('pr', { uid: 'test', face: 'Run', label }, true);
    assert.equal(html.match(/aria-label="([^"]*)"/)?.[1], name);
  }
});

test('an editor location focuses its first edit control and repeating it leaves the editor alone', () => {
  let focused;
  let target;
  const button = (kind, uid) => ({ dataset: { kind, uid }, closest: () => null, classList: { toggle() {} }, focus() { focused = uid; } });
  const buttons = [button('pr', 'pr-first'), button('pr', 'pr-second'), button('repo', 'repo-first')];
  const add = { dataset: { slotKind: 'pr-list' }, classList: { toggle() {} }, focus() { focused = 'pr-list-add'; } };
  const root = {
    ownerDocument: { addEventListener() {}, removeEventListener() {} },
    querySelector: () => ({ scrollTop: 0, dataset: {} }),
    querySelectorAll: selector => ({
      '[data-replica-button]': buttons,
      '.replica-slot-add': [add],
    })[selector] || [],
  };
  const snapshot = { load: { loaded: true }, buttons: {
    pr: buttons.slice(0, 2).map(node => ({ ...node.dataset, command: 'pwd' })),
    repo: [{ uid: 'repo-first', command: 'pwd' }],
  } };
  replica.mount(root, { getSnapshot: () => snapshot, subscribe: () => () => {} }, {
    target: () => target, select: kind => { target = { mode: 'add', kind }; },
  });
  replica.showPage('pr');
  assert.equal(focused, 'pr-first');
  for (const otherTarget of [
    { mode: 'edit', kind: 'repo', uid: 'repo-first' },
    { mode: 'add', kind: 'repo' },
  ]) {
    target = otherTarget;
    focused = 'editor';
    replica.showPage('pr');
    assert.deepEqual(target, { mode: 'add', kind: 'pr' });
    assert.equal(focused, 'pr-first');
  }
  for (const mode of ['edit', 'replace']) {
    target = { mode, kind: 'pr', uid: 'pr-second' };
    focused = 'editor';
    replica.showPage('pr');
    assert.equal(focused, 'editor');
    assert.deepEqual(target, { mode, kind: 'pr', uid: 'pr-second' });
  }
  for (const mode of ['edit', 'replace']) {
    replica.showPage('pr');
    const editor = target = { mode, kind: 'repo', uid: 'repo-first' };
    focused = 'editor';
    replica.showPage('repo');
    assert.match(root.innerHTML, /id="replica-tab-repo"[^>]*aria-selected="true"/);
    assert.equal(target, editor);
    assert.equal(focused, 'editor');
  }
  replica.showPage('pr');
  replica.showPage('repo');
  assert.equal(focused, 'repo-first');
  assert.equal(target.kind, 'repo');
  replica.showPage('pr-list');
  assert.equal(focused, 'pr-list-add');
  assert.equal(target.kind, 'pr-list');
});
