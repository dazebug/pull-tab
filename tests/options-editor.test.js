// Public contract and DOM-free model checks for the options popover editor.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const extension = path.join(__dirname, '../extension');
const read = name => fs.readFileSync(path.join(extension, name), 'utf8');
const source = read('options-editor.js');

function loadEditor() {
  const context = vm.createContext({ window: {}, tr: (key, ...args) => `${key}:${args.join('|')}` });
  vm.runInContext(read('defaults.js'), context);
  vm.runInContext(read('options-replica.js'), context);
  vm.runInContext(source, context);
  const model = vm.runInContext(`({
    isImeCompositionKeyEvent: typeof isImeCompositionKeyEvent === 'function' ? isImeCompositionKeyEvent : null,
    fitsFieldLimit: typeof fitsFieldLimit === 'function' ? fitsFieldLimit : null,
    appendFaceCharacter: typeof appendFaceCharacter === 'function' ? appendFaceCharacter : null,
    variablesForKind: typeof variablesForKind === 'function' ? variablesForKind : null,
    exampleValuesForKind: typeof exampleValuesForKind === 'function' ? exampleValuesForKind : null,
    expandExampleTemplate: typeof expandExampleTemplate === 'function' ? expandExampleTemplate : null,
    splitCommandSteps: typeof splitCommandSteps === 'function' ? splitCommandSteps : null,
    inputMoveAction: typeof inputMoveAction === 'function' ? inputMoveAction : null,
    inputMoveTargetIndex: typeof inputMoveTargetIndex === 'function' ? inputMoveTargetIndex : null,
    canAddClaudeInput: typeof canAddClaudeInput === 'function' ? canAddClaudeInput : null,
    maxClaudeInputs: MAX_CLAUDE_INPUTS,
    faceMaxLength: FACE_MAX_LENGTH,
    buttonMoveAction: typeof buttonMoveAction === 'function' ? buttonMoveAction : null,
  })`, context);
  return { context, model, api: context.window.optionsEditor };
}

async function loadOptionsEngine(initialSettings) {
  const { context, api: editorApi } = loadEditor();
  let stored = initialSettings;
  let writes = 0;
  let storageChanged;
  let holdWrite;
  Object.assign(context, {
    TextEncoder,
    applyDocumentLanguage() {},
    document: { getElementById: () => null },
    chrome: { storage: {
      session: { get: async () => ({}) },
      sync: { get: async () => stored, set: async payload => { writes += 1; if (holdWrite) await holdWrite; stored = payload; } },
      onChanged: { addListener(listener) { storageChanged = listener; } },
    } },
    queueMicrotask,
    setTimeout() {},
    clearTimeout() {},
  });
  context.window.optionsShell = { mount() {} };
  context.window.optionsReplica = { mount() {} };
  context.window.addEventListener = () => {};
  context.window.optionsEditor = { mount() {} };
  vm.runInContext(read('migrations.js'), context);
  vm.runInContext(read('options.js'), context);
  await new Promise(setImmediate);

  return {
    context,
    editorApi,
    engine: context.window.optionsEngine,
    stored: () => stored,
    writes: () => writes,
    holdNextWrite() {
      let release;
      holdWrite = new Promise(resolve => { release = resolve; });
      return release;
    },
    remoteSave(version) { this.remoteUpdate({ version }); },
    remoteUpdate(patch) {
      const changes = Object.fromEntries(Object.entries(patch).map(([key, newValue]) =>
        [key, { oldValue: stored[key], newValue }]));
      stored = { ...stored, ...patch };
      storageChanged(changes, 'sync');
    },
  };
}

async function loadSaveAccentScenario(version, extraButtons = []) {
  const scenario = await loadOptionsEngine({
    version,
    buttons: [{ face: 'PR', label: 'Checkout', command: 'echo existing' }, ...extraButtons],
    prListButtons: [{ face: 'PR', label: 'Checkout', command: 'gh pr checkout {pr}' }],
  });
  const { context, engine } = scenario;
  vm.runInContext(read('options-shell.js'), context);
  const update = vm.runInContext('updateOptionsSaveAccent', context);
  return {
    ...scenario,
    async act(type, args = {}) {
      const result = await engine.dispatch({ type, ...args });
      assert.equal(result.ok, true, `${type}: ${result.reason}`);
    },
    accented() {
      const snapshot = engine.getSnapshot();
      let accent;
      update({ disabled: !snapshot.save.canSave, classList: { toggle: (_, value) => { accent = value; } } }, false, snapshot);
      return accent;
    },
  };
}

test('face limit uses the same UTF-16 length unit as maxlength', () => {
  const { model } = loadEditor();
  const limit = model.faceMaxLength;
  assert.equal(typeof model.fitsFieldLimit, 'function');
  assert.equal(Number.isInteger(limit), true);
  assert.equal(model.fitsFieldLimit('a'.repeat(limit), limit), true);
  assert.equal(model.fitsFieldLimit('a'.repeat(limit + 1), limit), false);
  assert.equal(model.fitsFieldLimit('😀'.repeat(limit / 2), limit), true);
  assert.equal(model.fitsFieldLimit('😀'.repeat(limit / 2 + 1), limit), false);
  assert.equal(model.fitsFieldLimit(4, limit), false);
});

test('emoji palette appends a whole value only when it fits the face limit', () => {
  const { model } = loadEditor();
  const limit = model.faceMaxLength;
  assert.equal(typeof model.appendFaceCharacter, 'function');
  assert.equal(model.appendFaceCharacter('ab', '🌳', limit), 'ab🌳');
  assert.equal(model.appendFaceCharacter('a'.repeat(limit - 1), '🌳', limit), 'a'.repeat(limit - 1));
});

test('variable chips come from the actual kind definition and include app variables once', () => {
  const { model, context } = loadEditor();
  assert.equal(typeof model.variablesForKind, 'function');
  const names = vm.runInContext(`Object.keys(BUTTON_KINDS)`, context);
  for (const kind of names) {
    const expected = Array.from(vm.runInContext(`[...APP_VARIABLES, ...BUTTON_KINDS[${JSON.stringify(kind)}].variables]`, context));
    assert.deepEqual(Array.from(model.variablesForKind(kind)), expected.filter((name, index) => expected.indexOf(name) === index));
  }
  assert.deepEqual(Array.from(model.variablesForKind('unknown')), []);
});

test('example variables come from the replica example context and the real kind definitions', () => {
  const { model, context } = loadEditor();
  const replica = context.window.optionsReplica;
  assert.equal(typeof model.exampleValuesForKind, 'function');
  const values = model.exampleValuesForKind('pr', replica.getExampleContext());
  assert.equal(values.repo, 'sample-repo');
  assert.equal(values.owner, 'octo-demo');
  assert.equal(values.number, 42);
  assert.equal(values.branch, 'example/options');
  assert.equal(values.branch_underbar, 'example_options');
  assert.equal(values.base, 'main');
  assert.equal(values.main, 'main');
  assert.equal(values.cd, '~/Codes/sample-repo');
  const issueList = model.exampleValuesForKind('issue-list', replica.getExampleContext());
  assert.equal(issueList.number, 17);
  assert.equal(Object.hasOwn(issueList, 'branch'), false);
});

test('example expansion leaves unsupported or absent variables unchanged and identifies them', () => {
  const { model, context } = loadEditor();
  const example = context.window.optionsReplica.getExampleContext();
  assert.equal(typeof model.expandExampleTemplate, 'function');
  const pr = model.expandExampleTemplate(
    '{cd} && gh pr view {number} {branch} {missing}', 'pr', example,
  );
  assert.equal(pr.text, "cd ~/Codes/sample-repo && gh pr view 42 example/options {missing}");
  assert.equal(model.splitCommandSteps(pr.text)[0], 'cd ~/Codes/sample-repo',
    '{cd} must appear as one example command step');
  assert.deepEqual(Array.from(pr.unsupported), ['missing']);
  assert.deepEqual(Array.from(pr.missing), []);
  const issue = model.expandExampleTemplate('checkout {branch}', 'issue', example);
  assert.equal(issue.text, 'checkout {branch}');
  assert.deepEqual(Array.from(issue.unsupported), ['branch']);
});

test('example command splitting only separates certain top-level double ampersands', () => {
  const { model } = loadEditor();
  assert.equal(typeof model.splitCommandSteps, 'function');
  assert.deepEqual(Array.from(model.splitCommandSteps('cd repo && git status && claude')),
    ['cd repo', 'git status', 'claude']);
  assert.deepEqual(Array.from(model.splitCommandSteps('printf "a && b" && next')),
    ['printf "a && b"', 'next']);
  assert.deepEqual(Array.from(model.splitCommandSteps('(echo a && echo b) && next')),
    ['(echo a && echo b)', 'next']);
  assert.deepEqual(Array.from(model.splitCommandSteps('if a && b; then c; fi && next')),
    ['if a && b; then c; fi && next']);
  assert.deepEqual(Array.from(model.splitCommandSteps('[[ a && b ]] && next')),
    ['[[ a && b ]] && next']);
  assert.deepEqual(Array.from(model.splitCommandSteps("echo $(printf 'a && b') && next")),
    ["echo $(printf 'a && b')", 'next']);
  assert.deepEqual(Array.from(model.splitCommandSteps('echo "unfinished && next')), ['echo "unfinished && next']);
  assert.deepEqual(Array.from(model.splitCommandSteps('cat <<EOF\na && b\nEOF\nnext')),
    ['cat <<EOF\na && b\nEOF\nnext']);
});

test('input movement actions use the engine beforeIndex convention and respect no-op edges', () => {
  const { model } = loadEditor();
  assert.equal(typeof model.inputMoveAction, 'function');
  const inputs = ['first', 'second', 'third'];
  const plain = value => JSON.parse(JSON.stringify(value));
  assert.deepEqual(plain(model.inputMoveAction('pr', 'u1', inputs, 1, 0)), {
    type: 'input-move', kind: 'pr', buttonUid: 'u1', fromIndex: 1, beforeIndex: 0,
  });
  assert.deepEqual(plain(model.inputMoveAction('pr', 'u1', inputs, 1, 3)), {
    type: 'input-move', kind: 'pr', buttonUid: 'u1', fromIndex: 1, beforeIndex: 3,
  });
  assert.equal(model.inputMoveAction('pr', 'u1', inputs, 1, 1), null);
  assert.equal(model.inputMoveAction('pr', 'u1', inputs, 1, 2), null);
  assert.equal(model.inputMoveTargetIndex(1, 3), 2);
  assert.equal(model.inputMoveTargetIndex(1, 0), 0);
});

test('input add availability follows MAX_CLAUDE_INPUTS', () => {
  const { model, context } = loadEditor();
  assert.equal(typeof model.canAddClaudeInput, 'function');
  const max = model.maxClaudeInputs;
  assert.equal(model.canAddClaudeInput(max - 1), true);
  assert.equal(model.canAddClaudeInput(max), false);
  assert.equal(model.canAddClaudeInput(max + 1), false);
});

test('up and down controls translate to the engine beforeUid ordering', () => {
  const { model } = loadEditor();
  const snapshot = { buttons: { pr: [{ uid: 'a' }, { uid: 'b' }, { uid: 'c' }, { uid: 'd' }] } };
  const plain = value => JSON.parse(JSON.stringify(value));
  assert.deepEqual(plain(model.buttonMoveAction(snapshot, 'pr', 'b', -1)), {
    type: 'button-move', kind: 'pr', uid: 'b', beforeUid: 'a',
  });
  assert.deepEqual(plain(model.buttonMoveAction(snapshot, 'pr', 'b', 1)), {
    type: 'button-move', kind: 'pr', uid: 'b', beforeUid: 'd',
  });
  assert.deepEqual(plain(model.buttonMoveAction(snapshot, 'pr', 'c', 1)), {
    type: 'button-move', kind: 'pr', uid: 'c', beforeUid: null,
  });
  assert.equal(model.buttonMoveAction(snapshot, 'pr', 'a', -1), null);
  assert.equal(model.buttonMoveAction(snapshot, 'pr', 'd', 1), null);
});

test('Save accent follows migration decisions, not opening and closing the notice', async () => {
  const apply = await loadSaveAccentScenario(2);
  await apply.act('migration-panel-toggle');
  await apply.act('migration-panel-toggle');
  assert.equal(apply.engine.getSnapshot().save.reviewTouched, false);
  assert.equal(apply.accented(), false, 'reading the notice leaves nothing to write');
  const [candidate] = apply.engine.getSnapshot().migration.actionable;
  await apply.act('migration-selection', { uid: candidate.uid, selected: true });
  await apply.act('migration-apply');
  assert.equal(apply.accented(), true);
  await apply.act('save');
  assert.equal(apply.stored().prListButtons[0].command, 'gh pr checkout {number}');
  assert.equal(apply.accented(), false);
});

test('Save accent follows remote conflicts and the adopted settings version', async () => {
  const scenario = await loadSaveAccentScenario(3);
  const edit = async command => scenario.act('button-patch', {
    kind: 'pr-list', uid: scenario.engine.getSnapshot().buttons['pr-list'][0].uid, patch: { command },
  });
  await edit('echo local edit');
  scenario.remoteSave(4);
  await scenario.act('adopt-latest', { confirmed: true });
  assert.equal(scenario.engine.getSnapshot().save.loadedVersion, 4);
  await edit('echo edit after adopting version four');
  assert.equal(scenario.accented(), false, 'a future settings version cannot be saved');
  scenario.remoteSave(3);
  await scenario.act('adopt-latest', { confirmed: true });
  assert.equal(scenario.engine.getSnapshot().save.loadedVersion, 3);
  await edit('echo edit after adopting version three');
  assert.equal(scenario.accented(), true);
});

test('Save accent reflects writable edits while unchanged settings can still be saved', async t => {
  const unchanged = [
    ['no edits', []],
    ['unreadable stored button', [{ face: 'Broken', command: 42 }]],
  ];
  for (const [name, extraButtons] of unchanged) {
    await t.test(name, async () => {
      const scenario = await loadSaveAccentScenario(3, extraButtons);
      assert.equal(scenario.stored().buttons.length, 1 + extraButtons.length);
      assert.equal(scenario.accented(), false);
      const result = await scenario.engine.dispatch({ type: 'save' });
      assert.equal(scenario.writes(), 1);
      assert.equal(result.ok, true);
      assert.equal(result.snapshot.status.type, 'success');
      assert.deepEqual(Array.from(scenario.stored().buttons, button => button.command), ['echo existing']);
    });
  }
  const patch = (scenario, patch) => scenario.act('button-patch', {
    kind: 'pr', uid: scenario.engine.getSnapshot().buttons.pr[0].uid, patch,
  });
  const addOverride = async (scenario, index, patch) => {
    await scenario.act('override-add');
    await scenario.act('override-patch', { index, patch });
  };
  const cases = [
    ['ordinary edit', 3, scenario => patch(scenario, { command: 'echo edited' })],
    ['blank command', 3, scenario => patch(scenario, { command: '' })],
    ['blank face', 3, scenario => patch(scenario, { face: '' })],
    ['incomplete branch override', 3, scenario => addOverride(scenario, 0, { repo: 'owner/repo' })],
    ['duplicate repository', 3, async scenario => {
      await addOverride(scenario, 0, { repo: 'owner/repo', branch: 'main' });
      await addOverride(scenario, 1, { repo: 'owner/repo', branch: 'other' });
    }],
    ['oversized command', 3, scenario => patch(scenario, { command: 'echo ' + 'x'.repeat(6200) })],
    ['keep the existing commands', 2, scenario => scenario.act('migration-keep')],
    ['another device saved', 3, async scenario => {
      await patch(scenario, { command: 'echo local edit' });
      scenario.remoteSave(4);
    }],
    ['unknown settings version', 4, scenario => patch(scenario, { command: 'echo local edit' })],
  ];

  for (const [name, version, arrange] of cases) {
    await t.test(name, async () => {
      const scenario = await loadSaveAccentScenario(version);
      await arrange(scenario);
      const accented = scenario.accented();
      await scenario.engine.dispatch({ type: 'save' });
      assert.equal(accented, scenario.writes() > 0, 'accent before Save versus a storage write');
      if (name === 'keep the existing commands') {
        assert.equal(scenario.stored().version, 3);
        assert.equal(scenario.stored().prListButtons[0].command, 'gh pr checkout {pr}');
      }
    });
  }
});

async function mountedEditor(settings, { withShell = false } = {}) {
  const scenario = await loadOptionsEngine(settings);
  const { context, engine, editorApi } = scenario;
  const documentEvents = new Map();
  let root;
  class Element {
    constructor(tag, text = '') {
      this.tagName = tag.toUpperCase();
      this.textContent = text;
      this.children = [];
      this.dataset = {};
      this.style = {};
      this.attrs = new Map();
      this.events = new Map();
      this.value = '';
      this.selectionStart = this.selectionEnd = 0;
      this.clientWidth = 100;
      this.clientHeight = 20;
      this.offsetHeight = 20;
      this.scrollHeight = 35;
      this.scrollWidth = 150;
      this.scrollTop = this.scrollLeft = 0;
    }
    insertBefore(node, next) {
      node.remove();
      if (!next) this.append(node);
      else { this.children.splice(this.children.indexOf(next), 0, node); node.parent = this; }
    }
    appendChild(node) { this.append(node); }
    get childNodes() { return this.children; }
    classList = { add() {}, toggle() {} };
    append(...nodes) { this.children.push(...nodes); nodes.forEach(node => { node.parent = this; }); }
    prepend(node) { this.children.unshift(node); node.parent = this; }
    after(node) { this.parent.children.splice(this.parent.children.indexOf(this) + 1, 0, node); node.parent = this.parent; }
    replaceChildren(...nodes) { this.children.forEach(node => { node.parent = null; }); this.children = []; this.append(...nodes); }
    remove() { this.parent.children.splice(this.parent.children.indexOf(this), 1); this.parent = null; }
    contains(node) { return this === node || this.children.some(child => child.contains(node)); }
    get lastElementChild() { return this.children.at(-1); }
    get firstElementChild() { return this.children[0]; }
    get isConnected() { return root.contains(this); }
    setAttribute(name, value) { this.attrs.set(name, String(value)); }
    removeAttribute(name) { this.attrs.delete(name); }
    addEventListener(type, handler) { this.events.set(type, [...(this.events.get(type) || []), handler]); }
    emit(type, attrs = {}) {
      const event = { target: this, preventDefault() { this.defaultPrevented = true; }, ...attrs };
      for (const listener of this.events.get(type) || []) listener(event);
      return event;
    }
    focus() { context.document.activeElement = this; this.emit('focus'); }
    scrollIntoView() { this.scrolled = true; }
    closest(selector) {
      if (selector !== '[inert]') return null;
      for (let node = this; node; node = node.parent) if (node.inert) return node;
      return null;
    }
    querySelector(selector) {
      if (selector.startsWith('#')) return find(this, node => node.id === selector.slice(1));
      return find(this, node => selector === 'textarea' ? node.tagName === 'TEXTAREA'
        : selector === 'button' ? node.tagName === 'BUTTON' : Object.hasOwn(node.dataset, 'cancelReplace'));
    }
    insertAdjacentHTML() {}
    setRangeText(text, start, end) {
      this.value = this.value.slice(0, start) + text + this.value.slice(end);
      this.selectionStart = this.selectionEnd = start + text.length;
    }
    setSelectionRange(start, end) { this.selectionStart = start; this.selectionEnd = end; }
    dispatchEvent(event) { this.emit(event.type); }
  }
  function find(parent, predicate) {
    if (predicate(parent)) return parent;
    for (const child of parent.children) {
      const result = find(child, predicate);
      if (result) return result;
    }
    return null;
  }
  root = new Element('aside');
  const shell = new Element('div');
  const notices = new Element('div');
  context.document = {
    getElementById: id => id === 'options-shell-notices' ? notices : null,
    createElementNS: (_, tag) => new Element(tag),
    createElement: tag => new Element(tag),
    createTextNode: text => new Element('#text', text),
    createDocumentFragment: () => new Element('#fragment'),
    addEventListener: (name, handler) => documentEvents.set(name, handler),
    removeEventListener() {},
    execCommand: () => false,
  };
  let resize;
  context.ResizeObserver = class { constructor(callback) { resize = callback; } observe() {} disconnect() {} };
  context.Event = Event;
  context.window.matchMedia = () => ({ matches: true });
  const focus = [];
  context.window.optionsReplica = {
    describePlace: kind => kind,
    getExampleContext: () => ({}),
    refreshEditorTarget() {},
    focusButton: (...target) => focus.push(target),
  };
  vm.runInContext(read('options-shell.js'), context);
  editorApi.mount(root, engine);
  if (withShell) {
    root.append(shell, notices);
    context.window.optionsShell.mount(shell, engine, new Element('div'));
  }
  return {
    ...scenario, root, focus, api: editorApi, resize: () => resize(),
    find: predicate => find(root, predicate),
    prototype: Element,
    flush: () => new Promise(setImmediate),
    active: () => context.document.activeElement,
    escape: (target, composing = false) => documentEvents.get('keydown')({
      key: 'Escape', target, isComposing: composing, preventDefault() {},
    }),
  };
}

test('side panel preserves edit controls, returns from replacement, and exits when uid disappears', async () => {
  const h = await mountedEditor({ buttons: [{ face: 'Custom', label: '', command: 'echo custom' }] });
  const uid = h.engine.getSnapshot().buttons.pr[0].uid;
  h.api.open('pr', uid);
  const command = h.active();
  assert.equal(command.dataset.field, 'command');
  assert.equal(h.root.scrolled, true);
  const previous = command;
  command.emit('compositionstart');
  command.value = '한';
  command.emit('input', { isComposing: true });
  await h.engine.dispatch({ type: 'main-patch', value: 'other' });
  assert.equal(h.active(), previous);
  assert.equal(command.value, '한');
  h.escape(command, true);
  assert.equal(h.api.target().mode, 'edit');
  command.emit('compositionend');
  await h.flush();
  const replace = h.find(node => node.textContent === 'ext.d.editor.replacePreset:');
  replace.emit('click');
  assert.equal(h.api.target().mode, 'replace');
  h.escape(h.active());
  assert.equal(h.api.target().mode, 'edit');
  assert.equal(h.find(node => node.dataset.field === 'command'), previous);
  h.escape(h.active());
  assert.equal(h.api.target().mode, 'add');
  assert.deepEqual(h.focus.at(-1), ['pr', uid]);
  h.api.open('pr', uid);
  await h.engine.dispatch({ type: 'discard', confirmed: true });
  await h.flush();
  assert.equal(h.api.target().mode, 'add');
});

test('variable insertion uses the last row selection and only edited legacy rows lose newlines', async () => {
  const h = await mountedEditor({
    buttons: [{ face: 'Custom', label: '', command: 'claude', claudeInputs: ['one\ntwo', 'keep\nme'] }],
  });
  const uid = h.engine.getSnapshot().buttons.pr[0].uid;
  h.api.open('pr', uid);
  const row = h.find(node => node.className === 'editor-control editor-input');
  assert.equal(row.value, 'one\ntwo');
  assert.equal(row.emit('keydown', { key: 'Enter', isComposing: true }).defaultPrevented, undefined);
  assert.equal(row.emit('keydown', { key: 'Enter' }).defaultPrevented, true);
  row.focus();
  row.setSelectionRange(0, 3);
  h.find(node => node.tagName === 'BUTTON' && node.textContent === '{repo}').emit('click');
  await h.flush();
  assert.deepEqual(Array.from(h.engine.getSnapshot().buttons.pr[0].claudeInputs), ['{repo} two', 'keep\nme']);
  assert.equal(h.active(), row);
  assert.equal(row.scrolled, true);
  row.scrolled = false;
  row.setSelectionRange(0, row.value.length);
  assert.equal(row.emit('paste', { clipboardData: { getData: () => 'abc\r\ndef' } }).defaultPrevented, true);
  await h.flush();
  assert.equal(h.engine.getSnapshot().buttons.pr[0].claudeInputs[0], 'abc def');
  assert.equal(row.scrolled, false);
});

test('preview highlights allowed variables with text nodes and never parses saved markup', async () => {
  const h = await mountedEditor({
    buttons: [{ face: 'Custom', label: '', command: '<img src=x> {repo} {unknown}' }],
  });
  h.api.open('pr', h.engine.getSnapshot().buttons.pr[0].uid);
  const mirror = h.find(node => node.className === 'editor-mirror');
  assert.equal(mirror.children[0].children[0].textContent, '<img src=x> ');
  assert.equal(h.find(node => node.tagName === 'IMG'), null);
  assert.equal(h.find(node => node.tagName === 'MARK').textContent, '{repo}');
  assert.equal(mirror.children[0].children.at(-2).textContent, '{unknown}');
});

test('the panel disables full lists and the last delete, and asks before replacing custom content', async () => {
  const h = await mountedEditor({ buttons: [{ face: 'Custom', label: 'Custom tooltip', command: 'echo custom', claudeInputs: ['custom input'] }] });
  h.api.open('pr', h.engine.getSnapshot().buttons.pr[0].uid);
  assert.equal(h.find(node => node.className === 'editor-quiet editor-delete').disabled, true);
  assert.equal(h.find(node => node.textContent === '←').hidden, true);
  h.find(node => node.textContent === 'ext.d.editor.replacePreset:').emit('click');
  h.find(node => node.textContent === 'ext.d.editor.replace:').emit('click');
  assert.ok(h.find(node => node.className === 'editor-replace-confirm'));
  await h.engine.dispatch({ type: 'save' });
  assert.equal(h.stored().buttons[0].command, 'echo custom');
  const uid = h.api.target().uid;
  h.find(node => node.className === 'editor-replace-confirm').lastElementChild.emit('click');
  await h.flush();
  assert.equal(h.api.target().mode, 'edit');
  assert.equal(h.api.target().uid, uid);
  const replacement = h.engine.getSnapshot().buttons.pr[0];
  const preset = vm.runInContext('BUTTON_KINDS.pr.presets[0]', h.context);
  assert.equal(replacement.face, preset.face);
  assert.equal(replacement.label, preset.description);
  assert.equal(replacement.command, preset.command);
  assert.deepEqual(Array.from(replacement.claudeInputs), Array.from(preset.claudeInputs || []));
  for (const field of ['face', 'label', 'command']) {
    assert.equal(h.find(node => node.dataset.field === field).value, replacement[field]);
  }
  for (let i = 1; i < 5; i++) await h.engine.dispatch({ type: 'button-add', kind: 'pr' });
  h.api.select('pr');
  assert.equal(h.find(node => node.textContent === 'ext.d.editor.add:').disabled, true);
  assert.equal(h.find(node => node.textContent === 'ext.d.editor.limitReached:').hidden, false);
});

test('choosing a preset adds and focuses its command, then excludes that preset from replacement', async () => {
  const h = await mountedEditor({});
  h.find(node => node.textContent === 'ext.d.editor.add:').emit('click');
  await h.flush();
  const target = h.api.target();
  assert.equal(target.mode, 'edit');
  assert.equal(h.active().dataset.field, 'command');
  const button = h.engine.getSnapshot().buttons[target.kind].find(button => button.uid === target.uid);
  assert.equal(button.presetReplacementNeedsConfirmation, false);
  h.find(node => node.textContent === 'ext.d.editor.replacePreset:').emit('click');
  const firstAlternative = h.find(node => node.className === 'editor-choice');
  assert.notEqual(firstAlternative.children[0].textContent, button.face);
  firstAlternative.children[2].emit('click');
  await h.flush();
  assert.equal(h.api.target().mode, 'edit');
  assert.equal(h.api.target().uid, target.uid);
});

test('Escape closes inner disclosures before leaving the editor', async () => {
  const h = await mountedEditor({ buttons: [{ face: 'PR', command: 'pwd' }] });
  h.api.open('pr', h.engine.getSnapshot().buttons.pr[0].uid);
  for (const text of ['ext.d.editor.variables:', '☺']) {
    const toggle = h.find(node => node.textContent === text);
    toggle.emit('click');
    assert.equal(toggle.attrs.get('aria-expanded'), 'true');
    h.escape(toggle);
    assert.equal(h.api.target().mode, 'edit');
    assert.equal(toggle.attrs.get('aria-expanded'), 'false');
    assert.equal(h.active(), toggle);
  }
});

test('Claude inputs share the command mirror and Save focus reveals the local reason', async () => {
  const h = await mountedEditor({ buttons: [{ face: '', command: 'claude {repo}', claudeInputs: ['{number}'] }] });
  const uid = h.engine.getSnapshot().buttons.pr[0].uid;
  h.api.open('pr', uid, 'face');
  const error = h.find(node => node.id === 'editor-face-error');
  assert.equal(error.textContent, 'ext.validate.localFace:');
  assert.equal(error.scrolled, true);
  assert.equal(h.find(node => node.tagName === 'MARK' && node.textContent === '{number}')?.textContent, '{number}');
});

test('Escape leaves editing and focus alone while an ancestor is inert', async () => {
  const h = await mountedEditor({ buttons: [{ face: 'Custom', command: 'pwd' }] });
  const uid = h.engine.getSnapshot().buttons.pr[0].uid;
  h.api.open('pr', uid);
  const command = h.active();
  const app = new h.prototype('main');
  app.append(h.root);
  app.inert = true;

  h.escape(command);
  assert.equal(h.api.target().mode, 'edit');
  assert.equal(h.active(), command);
  assert.deepEqual(h.focus, []);

  app.inert = false;
  h.escape(command);
  assert.equal(h.api.target().mode, 'add');
  assert.deepEqual(h.focus, [['pr', uid]]);
});

test('moving first below second keeps variable insertion on the moved input node', async () => {
  const h = await mountedEditor({ buttons: [{ face: 'PR', command: 'claude', claudeInputs: ['first', 'second'] }] });
  h.api.open('pr', h.engine.getSnapshot().buttons.pr[0].uid);
  const first = h.find(node => node.value === 'first');
  first.focus();
  first.setSelectionRange(5, 5);
  h.find(node => node.textContent === '⠿').emit('keydown', { key: 'ArrowDown' });
  await h.flush();
  h.find(node => node.tagName === 'BUTTON' && node.textContent === '{repo}').emit('click');
  await h.flush();
  assert.deepEqual(Array.from(h.engine.getSnapshot().buttons.pr[0].claudeInputs), ['second', 'first{repo}']);
});

test('cancelled composition leaves a legacy multiline input and its draft unchanged', async () => {
  const h = await mountedEditor({ buttons: [{ face: 'PR', command: 'claude', claudeInputs: ['line one\nline two'] }] });
  h.api.open('pr', h.engine.getSnapshot().buttons.pr[0].uid);
  const field = h.find(node => node.value === 'line one\nline two');
  field.emit('compositionstart');
  field.emit('compositionend');
  await h.flush();
  assert.equal(h.engine.getSnapshot().buttons.pr[0].claudeInputs[0], 'line one\nline two');
  assert.equal(h.engine.getSnapshot().save.hasUnsavedWork, false);
});

test('one-line example marks command boundaries and exposes short multiline commands', async () => {
  const h = await mountedEditor({ buttons: [{ face: 'PR', command: 'echo one\necho two' }] });
  h.api.open('pr', h.engine.getSnapshot().buttons.pr[0].uid);
  const summary = h.find(node => node.className === 'editor-example-line');
  summary.scrollWidth = summary.clientWidth;
  await h.engine.dispatch({ type: 'main-patch', value: 'other' });
  await h.flush();
  assert.equal(summary.textContent, 'echo one ⏎ echo two');
  assert.equal(h.find(node => node.textContent === 'ext.d.editor.showAll:').disabled, false);
});

test('remote replacement focuses the add panel without adding a close button', async () => {
  const h = await mountedEditor({ buttons: [{ face: 'Original', command: 'pwd' }] });
  h.api.open('pr', h.engine.getSnapshot().buttons.pr[0].uid);
  assert.equal(h.active().dataset.field, 'command');

  h.remoteUpdate({ buttons: [{ face: 'Remote', command: 'pwd' }] });
  await h.flush();

  assert.equal(h.api.target().mode, 'add');
  assert.equal(h.find(node => node.tagName === 'BUTTON' && node.textContent === '×'), null);
  assert.equal(h.active(), h.root.firstElementChild);
});

test('Claude row handles share a single reorder hint below the input list', async () => {
  const h = await mountedEditor({ buttons: [{ face: 'PR', command: 'claude', claudeInputs: ['first', 'second'] }] });
  h.api.open('pr', h.engine.getSnapshot().buttons.pr[0].uid);
  const rows = h.find(node => node.className === 'editor-input-rows');
  const hint = rows.parent.children[rows.parent.children.indexOf(rows) + 1];
  assert.equal(hint.textContent, 'ext.claudeInput.reorder.hint:');
  for (const row of rows.children) {
    assert.equal(row.firstElementChild.attrs.get('aria-describedby'), hint.id);
    assert.equal(row.firstElementChild.title, hint.textContent);
    assert.equal(row.children.length, 3);
  }
});

test('replacement resets insertion to the command instead of a previous Claude row', async () => {
  const h = await mountedEditor({ buttons: [{ face: 'PR', command: 'claude', claudeInputs: ['custom'] }] });
  h.api.open('pr', h.engine.getSnapshot().buttons.pr[0].uid);
  h.find(node => node.value === 'custom').focus();
  h.find(node => node.textContent === 'ext.d.editor.replacePreset:').emit('click');
  const review = h.find(node => node.className === 'editor-choice' && node.children[0].textContent.includes('review'));
  assert.ok(review);
  review.children[2].emit('click');
  h.find(node => node.className === 'editor-replace-confirm').lastElementChild.emit('click');
  await h.flush();
  const before = h.engine.getSnapshot().buttons.pr[0];
  const command = h.find(node => node.dataset.field === 'command');
  command.setSelectionRange(command.value.length, command.value.length);
  h.find(node => node.tagName === 'BUTTON' && node.textContent === '{repo}').emit('click');
  await h.flush();
  const after = h.engine.getSnapshot().buttons.pr[0];
  assert.equal(after.command, before.command + '{repo}');
  assert.deepEqual(Array.from(after.claudeInputs), Array.from(before.claudeInputs));
});

test('accepting the only preset focuses the command', async () => {
  const h = await mountedEditor({ prListButtons: [{ face: 'Custom', command: 'echo custom' }] });
  h.api.open('pr-list', h.engine.getSnapshot().buttons['pr-list'].at(-1).uid);
  h.active().scrolled = false;
  h.find(node => node.textContent === 'ext.d.editor.replacePreset:').emit('click');
  h.find(node => node.textContent === 'ext.d.editor.replace:').emit('click');
  const confirm = h.find(node => node.className === 'editor-replace-confirm').children.at(-1);
  confirm.focus();
  confirm.emit('click');
  await h.flush();
  assert.equal(h.active().dataset.field, 'command');
  assert.equal(h.active().scrolled, true);
});

test('remote adoption that fills a place moves Add focus to the panel', async () => {
  const buttons = Array.from({ length: 4 }, (_, i) => ({ face: String(i), command: 'pwd' }));
  const h = await mountedEditor({ buttons });
  h.find(node => node.textContent === 'ext.d.editor.add:').focus();
  h.remoteUpdate({ buttons: [...buttons, { face: '5', command: 'pwd' }] });
  await h.flush();
  assert.equal(h.active(), h.root.firstElementChild);
});

test('deleting a composing row releases automatic sync protection', async () => {
  const h = await mountedEditor({ buttons: [{ face: 'PR', command: 'claude', claudeInputs: ['first'] }] });
  const uid = h.engine.getSnapshot().buttons.pr[0].uid;
  h.api.open('pr', uid);
  const row = h.find(node => node.className === 'editor-input-row');
  row.querySelector('textarea').emit('compositionstart');
  row.children[2].emit('click');
  await h.flush();
  await h.engine.dispatch({ type: 'save' });
  h.remoteUpdate({ buttons: [{ face: 'Remote', command: 'pwd' }] });
  await h.flush();
  assert.equal(h.engine.getSnapshot().buttons.pr[0].face, 'Remote');
});

test('Save refusal in replacement mode reuses the original command node', async () => {
  const h = await mountedEditor({ buttons: [{ face: 'PR', command: 'pwd' }] });
  const uid = h.engine.getSnapshot().buttons.pr[0].uid;
  h.api.open('pr', uid);
  const command = h.active();
  command.value = '';
  command.emit('input');
  await h.flush();
  h.find(node => node.textContent === 'ext.d.editor.replacePreset:').emit('click');
  h.find(node => node.textContent === 'ext.d.editor.replace:').emit('click');
  h.context.window.optionsEditor = h.api;
  h.context.window.optionsReplica.showPage = kind => h.api.select(kind);
  const result = await h.engine.dispatch({ type: 'save' });
  vm.runInContext('focusOptionsSaveDiagnostic', h.context)(result.diagnostic);
  assert.equal(h.api.target().mode, 'edit');
  assert.equal(h.active(), command);
});

test('Save cleanup moves focus from a deleted empty Claude row to the panel', async () => {
  const h = await mountedEditor({ buttons: [{ face: 'PR', command: 'claude', claudeInputs: ['first'] }] });
  const uid = h.engine.getSnapshot().buttons.pr[0].uid;
  h.api.open('pr', uid);
  await h.engine.dispatch({ type: 'input-add', kind: 'pr', buttonUid: uid });
  const release = h.holdNextWrite();
  const saving = h.engine.dispatch({ type: 'save' });
  await h.flush();
  const empty = h.find(node => node.tagName === 'TEXTAREA' && node.value === '');
  empty.focus();
  release();
  await saving;
  await h.flush();
  assert.equal(empty.isConnected, false);
  assert.equal(h.active(), h.root.firstElementChild);
});

test('applying a migration resets variable insertion to the command', async () => {
  const kind = 'pr-list';
  const h = await mountedEditor({ version: 2, prListButtons: [
    { face: 'A', command: 'claude', claudeInputs: ['!gh pr diff {pr}'] },
  ] });
  const { uid } = h.engine.getSnapshot().buttons[kind][0];
  h.api.open(kind, uid);
  h.find(node => node.value === '!gh pr diff {pr}').focus();
  assert.equal((await h.engine.dispatch({ type: 'migration-apply' })).ok, true);
  await h.flush();
  const command = h.find(node => node.dataset.field === 'command');
  command.setSelectionRange(command.value.length, command.value.length);
  h.find(node => node.tagName === 'BUTTON' && node.textContent === '{repo}').emit('click');
  await h.flush();
  const button = h.engine.getSnapshot().buttons[kind][0];
  assert.equal(button.command, 'claude{repo}');
  assert.deepEqual(Array.from(button.claudeInputs), ['!gh pr diff {number}']);
});

test('resizing wider keeps Show all focused until focus leaves the page control', async () => {
  const h = await mountedEditor({ buttons: [{ face: 'PR', command: 'echo something' }] });
  h.api.open('pr', h.engine.getSnapshot().buttons.pr[0].uid);
  const show = h.find(node => node.textContent === 'ext.d.editor.showAll:');
  const command = h.active();
  command.scrolled = false;
  show.focus();
  const line = h.find(node => node.className === 'editor-example-line');
  line.clientWidth = line.scrollWidth;
  h.resize();
  assert.equal(h.active(), show);
  assert.equal(show.disabled, false);
  show.emit('blur');
  assert.equal(show.disabled, false, 'window blur keeps the active element');
  command.focus();
  show.emit('blur');
  assert.equal(show.disabled, true);
  assert.equal(command.scrolled, false);
});

test('example truncation is independent of previous Show all visibility', async () => {
  const h = await mountedEditor({ buttons: [{ face: 'PR', command: 'echo something' }] });
  h.api.open('pr', h.engine.getSnapshot().buttons.pr[0].uid);
  const show = h.find(node => node.textContent === 'ext.d.editor.showAll:');
  const line = h.find(node => node.className === 'editor-example-line');
  Object.defineProperty(line, 'clientWidth', { get: () => show.hidden ? 160 : 100 });
  line.scrollWidth = 150;
  h.resize();
  assert.ok(!show.hidden && !show.disabled);
  line.scrollWidth = 80;
  h.resize();
  assert.ok(show.hidden || show.disabled);
  line.scrollWidth = 150;
  h.resize();
  assert.ok(!show.hidden && !show.disabled);
});

test('review that leaves no alternative preset returns to the edited command', async () => {
  const kind = 'pr-list';
  const { context } = loadEditor();
  const preset = vm.runInContext("BUTTON_KINDS['pr-list'].presets[0]", context);
  const h = await mountedEditor({ version: 2, prListButtons: [{
    face: preset.face, label: preset.description,
    command: preset.command.replaceAll('{number}', '{pr}'),
    claudeInputs: Array.from(preset.claudeInputs || [], input => input.replaceAll('{number}', '{pr}')),
  }] });
  h.api.open(kind, h.engine.getSnapshot().buttons[kind][0].uid);
  h.find(node => node.textContent === 'ext.d.editor.replacePreset:').emit('click');
  const { uid } = h.engine.getSnapshot().migration.actionable[0];
  await h.engine.dispatch({ type: 'migration-selection', uid, selected: true });
  await h.engine.dispatch({ type: 'migration-apply' });
  await h.flush();
  assert.equal(h.api.target().mode, 'edit');
  assert.equal(h.active().dataset.field, 'command');
});

test('a focused example toggle can collapse and expand a now-short example', async () => {
  const h = await mountedEditor({ buttons: [{ face: 'PR', command: 'echo something' }] });
  const { uid } = h.engine.getSnapshot().buttons.pr[0];
  h.api.open('pr', uid);
  const show = h.find(node => node.textContent === 'ext.d.editor.showAll:');
  show.focus();
  show.emit('click');
  await h.engine.dispatch({ type: 'button-patch', kind: 'pr', uid, patch: { command: 'pwd' } });
  const line = h.find(node => node.className === 'editor-example-line');
  line.scrollWidth = line.clientWidth;
  show.emit('click');
  assert.equal(show.disabled, false);
  assert.equal(h.active(), show);
  assert.equal(show.attrs.get('aria-expanded'), 'false');
  show.emit('click');
  assert.equal(show.attrs.get('aria-expanded'), 'true');
});

test('a storage update keeps the focused review Apply button at its previous height', async () => {
  const button = { face: 'A', command: 'gh pr checkout {pr}' };
  const h = await mountedEditor({ version: 2, prListButtons: [button] }, { withShell: true });
  await h.engine.dispatch({ type: 'migration-panel-toggle' });
  await h.flush();
  const panel = h.find(node => node.id === 'shell-migration-panel');
  const apply = () => h.find(node => node.id === 'shell-migration-apply');
  const oldApply = apply();
  h.prototype.prototype.getBoundingClientRect = function () {
    return { top: (this === oldApply ? 120 : 210) - panel.scrollTop };
  };
  panel.scrollTop = 20;
  oldApply.focus();
  h.remoteUpdate({ prListButtons: [button, { ...button, face: 'B' }] });
  await h.flush();
  assert.notEqual(apply(), oldApply);
  assert.equal(h.active(), apply());
  assert.equal(panel.scrollTop, 110);
});

for (const trigger of ['Collapse', 'resize']) {
  test(`${trigger} keeps Show all focused and preserves the last Claude insertion target`, async () => {
    const h = await mountedEditor({ buttons: [{
      face: 'PR', command: 'claude --verbose', claudeInputs: ['review'],
    }] });
    const { uid } = h.engine.getSnapshot().buttons.pr[0];
    h.api.open('pr', uid);
    const command = h.active();
    const show = h.find(node => node.textContent === 'ext.d.editor.showAll:');
    if (trigger === 'Collapse') show.emit('click');
    command.value = 'claude';
    command.emit('input');
    await h.flush();
    const row = h.find(node => node.value === 'review');
    row.focus();
    row.setSelectionRange(6, 6);
    show.focus();
    const line = h.find(node => node.className === 'editor-example-line');
    line.clientWidth = line.scrollWidth;
    if (trigger === 'Collapse') show.emit('click');
    else h.resize();
    assert.equal(h.active(), show);
    assert.equal(show.disabled, false);
    const variables = h.find(node => node.textContent === 'ext.d.editor.variables:');
    variables.focus();
    show.emit('blur');
    assert.equal(show.disabled, true);
    variables.emit('click');
    h.find(node => node.tagName === 'BUTTON' && node.textContent === '{repo}').emit('click');
    await h.flush();
    const button = h.engine.getSnapshot().buttons.pr[0];
    assert.deepEqual([button.command, button.claudeInputs[0]], ['claude', 'review{repo}']);
  });
}
