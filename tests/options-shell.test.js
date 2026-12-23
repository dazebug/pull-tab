// Public contract checks for the options shell module, without a DOM implementation.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '../extension/options-shell.js'), 'utf8');

test('options shell exposes the save area, engine, and settings mount contract', () => {
  const context = vm.createContext({ window: {} });
  vm.runInContext(source, context);
  const api = context.window.optionsShell;
  assert.deepEqual(Object.keys(api), ['mount']);
  assert.equal(typeof api.mount, 'function');
  assert.equal(api.mount.length, 3);
});

test('options shell documents both roots and the engine parameter', () => {
  assert.match(source, /@param \{HTMLElement\} root/);
  assert.match(source, /@param \{OptionsEngine\} engine/);
  assert.match(source, /@param \{HTMLElement\} settingsRoot/);
});

test('save bar state comes from the engine snapshot and keeps the first-load gate closed', () => {
  const context = vm.createContext({ window: {} });
  vm.runInContext(source, context);
  const viewState = vm.runInContext('optionsShellViewState', context);
  const snapshot = overrides => ({
    load: { loaded: true, status: 'loaded', inFlight: 0, retryAvailable: false },
    save: { canSave: true, saving: false, hasUnsavedWork: false },
    sync: { staleSinceLoad: false },
    migration: { pending: false },
    status: { type: 'idle', message: '' },
    ...overrides,
  });

  const blocked = viewState(snapshot({
    load: { loaded: false, status: 'unloaded', inFlight: 0, retryAvailable: false },
    save: { canSave: false, saving: false, hasUnsavedWork: false },
  }));
  assert.equal(blocked.saveState, 'blocked');
  assert.equal(blocked.saveDisabled, true);
  assert.equal(blocked.discardDisabled, true);

  const failed = viewState(snapshot({
    load: { loaded: false, status: 'error', inFlight: 0, retryAvailable: true },
    save: { canSave: false, saving: false, hasUnsavedWork: false },
  }));
  assert.equal(failed.showLoadError, true);
  assert.equal(failed.retryDisabled, false);

  const dirty = viewState(snapshot({
    save: { canSave: true, saving: false, hasUnsavedWork: true },
    sync: { staleSinceLoad: true },
    migration: { pending: true },
    status: { type: 'error', message: 'Save failed' },
  }));
  assert.equal(dirty.saveState, 'dirty');
  assert.equal(dirty.discardDisabled, false);
  assert.equal(dirty.showStaleBanner, true);
  assert.equal(dirty.showMigration, true);
  assert.equal(dirty.showStatus, true);

  const saving = viewState(snapshot({ save: { canSave: false, saving: true, hasUnsavedWork: true } }));
  assert.equal(saving.saveState, 'saving');
  assert.equal(saving.saveDisabled, true);
  assert.equal(saving.discardDisabled, true);

  const clean = viewState(snapshot({ save: { canSave: true, saving: false, hasUnsavedWork: false } }));
  assert.equal(clean.saveState, 'saved');
  assert.equal(clean.discardDisabled, true);
  assert.equal(clean.showStatus, false);
});

test('sync conflict copy does not offer export as a way to preserve unsaved edits', () => {
  const root = path.join(__dirname, '../extension/_locales');
  const exportTerms = {
    en: /\bexport\b/i,
    ko: /내보내기/,
    ja: /エクスポート/,
    zh_CN: /导出/,
    zh_TW: /匯出/,
  };
  for (const [locale, term] of Object.entries(exportTerms)) {
    const messages = JSON.parse(fs.readFileSync(path.join(root, locale, 'messages.json'), 'utf8'));
    for (const key of ['ext_error_saveConflict']) {
      assert.doesNotMatch(messages[key].message, term, `${locale}/${key} recommends export`);
    }
  }

  const english = JSON.parse(fs.readFileSync(path.join(root, 'en/messages.json'), 'utf8'));
  assert.match(english.ext_error_saveConflict.message, /Press \$ARG1\$, then make your edits again and save/i);
});

test('global settings view state follows the snapshot and maps override validation', () => {
  const context = vm.createContext({ window: {} });
  vm.runInContext(source, context);
  const viewState = vm.runInContext('optionsShellSettingsViewState', context);
  const snapshot = {
    load: { loaded: true },
    save: { saving: false, importing: false },
    globalSettings: {
      defaultMain: '',
      repoMainBranch: [
        { index: 0, repo: 'partial-repo', branch: '' },
        { index: 1, repo: 'same-repo', branch: 'main' },
      ],
    },
    validation: {
      overrides: [
        { index: 0, errors: ['incomplete'] },
        { index: 1, errors: ['duplicate'] },
      ],
    },
  };
  const result = JSON.parse(JSON.stringify(viewState(snapshot)));
  assert.equal(result.disabled, false);
  assert.equal(result.inert, false);
  assert.equal(result.defaultMain, '');
  assert.equal(result.showEmptyOverrides, false);
  assert.deepEqual(result.overrides.map(row => row.validationMessage), [
    { key: 'ext.validate.override.incomplete', args: [1] },
    { key: 'ext.validate.override.duplicate', args: [2, 'same-repo'] },
  ]);
  assert.equal(viewState({ ...snapshot, save: { saving: false, importing: true } }).disabled, true);
  const blocked = viewState({ ...snapshot, load: { loaded: false } });
  assert.equal(blocked.disabled, true);
  assert.equal(blocked.inert, true);
});

test('every shell text input has an associated label or accessible name', () => {
  assert.match(source, /defaultMainLabel\.htmlFor = 'shell-default-main';[\s\S]*?defaultMain\.id = 'shell-default-main';/);
  assert.match(source, /repoLabel\.htmlFor = `shell-override-\$\{row\.index\}-repo`;[\s\S]*?repoInput\.id = repoLabel\.htmlFor;/);
  assert.match(source, /branchLabel\.htmlFor = `shell-override-\$\{row\.index\}-branch`;[\s\S]*?branchInput\.id = branchLabel\.htmlFor;/);
  assert.match(source, /const importFileLabel = optionsShellElement\('label', 'options-shell-sr-only', importButton\.textContent\)/);
  assert.match(source, /importFileLabel\.htmlFor = 'shell-import-file'/);
  assert.match(source, /importFile\.className = 'options-shell-sr-only'/);
  assert.match(source, /importFile\.tabIndex = -1/);
  assert.doesNotMatch(source, /importFile\.hidden = true/);
  assert.match(source, /backupActions\.append\(exportButton, importButton, resetButton, importFileLabel, importFile\)/);

  const start = source.indexOf('function renderMigration(');
  const end = source.indexOf('\n    function createOverrideRow(', start);
  const renderMigration = source.slice(start, end);
  assert.match(renderMigration, /label\.append\(checkbox, optionsShellElement\('span', '', optionsShellMessage\(item\.label\)\)\)/);
  assert.doesNotMatch(renderMigration, /heading\.append\(checkbox, label/);
  assert.match(renderMigration, /heading\.append\(label, position, source\)/);
});

test('shell key handling leaves IME composition keys to the input method', () => {
  const start = source.indexOf("document.addEventListener('keydown', event => {");
  const end = source.indexOf('\n    });', start);
  const handler = source.slice(start, end);
  assert.ok(start >= 0 && end > start);
  assert.match(handler, /if \(event\.isComposing \|\| event\.keyCode === 229\) return;/);
  assert.ok(handler.indexOf('event.isComposing') < handler.indexOf("event.key === 'Escape'"));
});

test('shell confirmations isolate the whole page and reject background edits', () => {
  const targetsStart = source.indexOf('const confirmationBackground = [');
  const targetsEnd = source.indexOf('\n    function canRestoreFocus(', targetsStart);
  const targets = source.slice(targetsStart, targetsEnd);
  assert.ok(targetsStart >= 0 && targetsEnd > targetsStart);
  assert.match(source, /const appRoot = document\.getElementById\('app'\)/);
  assert.match(targets, /appRoot/);
  assert.match(targets, /settingsRoot/);
  assert.match(targets, /saveBar/);
  assert.match(targets, /stale, migrationBadge, migrationPanel, loadError, status/);
  assert.match(source, /function setConfirmationBackgroundInert\(inert\)\s*\{\s*engine\.setInertReason\('confirmation', confirmationBackground, inert\);/);
  assert.doesNotMatch(source, /\.inert\s*=|setAttribute\('inert'|removeAttribute\('inert'/);
  assert.match(source, /document\.addEventListener\('focusin', event => \{\s*if \(!confirmation\.hidden && !confirmation\.contains\(event\.target\)\) keepEditing\.focus\(\);/);

  const actionStart = source.indexOf('async function runAction(action)');
  const actionEnd = source.indexOf('\n    function appendMigrationDiff(', actionStart);
  const runAction = source.slice(actionStart, actionEnd);
  assert.match(runAction, /if \(!confirmation\.hidden\)/);
});

test('the confirmation consumes the Escape that closes it, so nothing behind it acts on the same key', () => {
  const start = source.indexOf("document.addEventListener('keydown', event => {");
  const end = source.indexOf('\n    });', start);
  const handler = source.slice(start, end);
  assert.ok(start >= 0 && end > start);
  const escape = handler.slice(handler.indexOf("if (event.key === 'Escape') {"), handler.indexOf("if (event.key === 'Tab') {"));
  const consumed = escape.indexOf('event.stopImmediatePropagation();');
  assert.ok(consumed >= 0 && consumed < escape.indexOf('closeConfirmation();'),
    'closing lifts inert from the page, so a document listener after this one (the drawer) would act on the same Escape');
});

test('shell modal traps Tab and restores focus on every close path', () => {
  const start = source.indexOf("document.addEventListener('keydown', event => {");
  const end = source.indexOf('\n    });', start);
  const handler = source.slice(start, end);
  assert.ok(start >= 0 && end > start);
  assert.match(handler, /event\.key === 'Tab'/);
  assert.match(handler, /event\.shiftKey/);
  assert.match(handler, /event\.preventDefault\(\)/);
  assert.match(source, /if \(restoreFocus && canRestoreFocus\(returnFocus\)\) returnFocus\.focus\(\)/);
});

test('the folded main branch summary uses draft branch and exception count', () => {
  const context = vm.createContext({ window: {}, DEFAULT_MAIN: 'main', tr: (...args) => args.join('|') });
  vm.runInContext(source, context);
  const summary = vm.runInContext('mainBranchSummary', context);
  assert.equal(summary({ defaultMain: ' ', repoMainBranch: [] }), 'ext.d.shell.mainNoExceptions|main');
  assert.equal(summary({ defaultMain: 'trunk', repoMainBranch: [
    { repo: '', branch: '' }, { repo: 'a/b', branch: 'work' },
  ] }), 'ext.d.shell.mainExceptions|trunk|1');
});

test('stale settings expose one adopt action and retired strings are absent from all catalogues', () => {
  const stale = source.slice(source.indexOf('const stale ='), source.indexOf('const migrationBadge ='));
  assert.equal([...stale.matchAll(/optionsShellButton\(/g)].length, 1);
  assert.match(source, /staleAccept\.addEventListener\('click'.*type: 'adopt-latest'/);
  for (const locale of ['en', 'ko', 'ja', 'zh_CN', 'zh_TW']) {
    const catalogue = JSON.parse(fs.readFileSync(path.join(__dirname, `../extension/_locales/${locale}/messages.json`), 'utf8'));
    for (const key of ['d_shell_reload', 'd_shell_later', 'd_shell_deferred', 'd_editor_addTitle',
      'd_replica_drawer_open', 'd_replica_drawer_instructions', 'd_replica_placeholders_show', 'd_replica_mode']) {
      assert.equal(Object.hasOwn(catalogue, `ext_${key}`), false, `${locale}/${key}`);
    }
  }
});

test('a refused Save opens the matching tab and editor field or expands the exception row', () => {
  const focus = [];
  const context = vm.createContext({ window: {
    optionsReplica: { showPage: kind => focus.push(kind) },
    optionsEditor: { open: (...args) => focus.push(args) },
  } });
  vm.runInContext(source, context);
  const reveal = vm.runInContext('focusOptionsSaveDiagnostic', context);
  reveal({ kind: 'issue', uid: 'missing-text', field: 'face' });
  assert.deepEqual(focus, ['issue', ['issue', 'missing-text', 'face']]);
  const details = { open: false };
  reveal({ override: 2, field: 'branch' }, { closest: () => details }, {
    querySelector: selector => ({ focus: () => focus.push(selector) }),
  });
  assert.equal(details.open, true);
  assert.equal(focus.at(-1), '#shell-override-2-branch');
});

test('recovery notices share the sticky Save container while migration stays in page flow', () => {
  const root = { replaceChildren(...children) { this.children = children; } };
  const flow = { append(...children) { this.children = children; } };
  const parts = Object.fromEntries(['saveBar', 'confirmation', 'stale', 'status', 'loadError', 'migrationBadge', 'migrationPanel'].map(key => [key, {}]));
  const context = vm.createContext({ window: {} });
  vm.runInContext(source, context);
  const mount = vm.runInContext('mountOptionsNotices', context);
  mount(root, flow, parts);
  assert.ok(root.children.includes(parts.status));
  assert.ok(root.children.includes(parts.stale));
  assert.ok(root.children.includes(parts.loadError));
  assert.deepEqual(flow.children, [parts.migrationBadge, parts.migrationPanel]);
});

test('review redraw restores the same candidate checkbox or falls back to the panel', () => {
  const context = vm.createContext({ window: {}, document: {} });
  vm.runInContext(source, context);
  const redraw = vm.runInContext('preserveOptionsFocus', context);
  const node = uid => ({
    dataset: { migrationUid: uid }, isConnected: true, closest: () => null,
    focus() { context.document.activeElement = this; },
  });
  const panel = node();
  let checkbox = node('candidate');
  panel.contains = target => target === checkbox || target === panel;
  for (const exists of [true, false]) {
    checkbox.focus();
    const same = previous => checkbox?.dataset.migrationUid === previous.dataset.migrationUid ? checkbox : null;
    redraw(panel, () => {
      checkbox.isConnected = false;
      checkbox = exists ? node('candidate') : null;
    }, () => panel, same);
    assert.equal(context.document.activeElement, checkbox || panel);
  }
});

test('review redraw restores Apply and Keep focus unless the replacement is disabled', () => {
  const context = vm.createContext({ window: {}, document: {} });
  vm.runInContext(source, context);
  const redraw = vm.runInContext('preserveOptionsFocus', context);
  const equivalent = vm.runInContext('equivalentMigrationControl', context);
  const node = (id, disabled = false) => ({
    id, disabled, isConnected: true, closest: () => null,
    focus() { context.document.activeElement = this; },
  });
  for (const id of ['shell-migration-apply', 'shell-migration-keep']) {
    for (const disabled of [false, true]) {
      let control = node(id);
      const panel = node('panel');
      panel.contains = target => target === control || target === panel;
      panel.querySelector = selector => selector === `#${id}` ? control : null;
      control.focus();
      redraw(panel, () => {
        control.isConnected = false;
        control = node(id, disabled);
      }, () => panel, previous => equivalent(panel, previous));
      assert.equal(context.document.activeElement, disabled ? panel : control);
    }
  }
});

test('a confirmed discard or reset releases the waiting editor location after settling', async () => {
  for (const action of ['discard', 'reset', 'failed discard', 'retry', 'retry after Tab', 'retry succeeds', 'retry succeeds after Tab', 'retry succeeds with a waiting location']) {
    const nodes = [];
    const app = { append() {} };
    const document = {
      activeElement: null, body: {},
      createElement() {
        const node = {
          events: {}, dataset: {}, classList: { toggle() {} }, isConnected: true,
          append() {}, appendChild() {}, replaceChildren() {}, insertAdjacentHTML() {}, setAttribute() {}, closest: () => null, contains: () => false,
          addEventListener(type, callback) { this.events[type] = callback; },
          focus() { document.activeElement = this; },
        };
        nodes.push(node);
        return node;
      },
      getElementById: () => app,
      addEventListener() {},
    };
    const snapshot = {
      load: { loaded: true, inFlight: 0 }, save: { canSave: true, hasUnsavedWork: true },
      sync: {}, migration: {}, status: { type: 'idle' }, validation: { overrides: [] },
      globalSettings: { defaultMain: 'main', repoMainBranch: [] },
    };
    let settle;
    let locked;
    let waiting = false;
    let applied = false;
    const editorButton = document.createElement();
    const engine = {
      getSnapshot: () => snapshot,
      subscribe() {},
      setInertReason(reason, _, active) {
        if (reason !== 'confirmation') return;
        locked = active;
        if (!active && waiting && !snapshot.load.errorMessage) queueMicrotask(() => {
          applied = true;
          editorButton.focus();
        });
      },
      async dispatch(request) {
        if (request.type === 'discard' && !request.confirmed) return { ok: false, reason: 'needs-confirmation' };
        if (action.startsWith('retry')) document.activeElement = document.body;
        assert.equal(request.type, action.startsWith('retry') ? 'retry-load' : action === 'reset' ? 'reset' : 'discard');
        return new Promise(resolve => { settle = resolve; });
      },
    };
    const focusDefault = document.createElement();
    const optionsReplica = { showPage() { focusDefault.focus(); } };
    const context = vm.createContext({ window: { optionsReplica }, document, tr: key => key, tHTML: key => key, DEFAULT_MAIN: 'main', ResizeObserver: class { observe() {} }, createCanIcon: () => ({ classList: { add() {} }, setAttribute() {} }), STATUS_GLYPH_PATHS: new Map() });
    vm.runInContext(source, context);
    context.window.optionsShell.mount(document.createElement(), engine, document.createElement());
    const byId = id => nodes.find(node => node.id === id);
    if (action.startsWith('retry')) {
      const retry = byId('shell-retry');
      const external = document.createElement();
      Object.assign(snapshot.load, { retryAvailable: true, errorMessage: 'read failed' });
      retry.focus();
      const retried = retry.events.click();
      const succeeds = action.startsWith('retry succeeds');
      const focusMoved = action.endsWith('after Tab') || action.endsWith('with a waiting location');
      if (focusMoved) external.focus();
      if (succeeds) Object.assign(snapshot.load, { retryAvailable: false, errorMessage: null });
      settle({ ok: succeeds });
      await retried;
      await new Promise(resolve => setImmediate(resolve));
      assert.equal(document.activeElement, focusMoved ? external : succeeds ? focusDefault : retry, action);
      continue;
    }
    byId(action === 'reset' ? 'shell-reset' : 'shell-discard').events.click();
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(locked, true, action);
    waiting = true;
    const done = byId('shell-confirm-accept').events.click();
    assert.equal(locked, true, action);
    assert.equal(applied, false, action);
    if (action === 'failed discard') Object.assign(snapshot.load, { retryAvailable: true, errorMessage: 'read failed' });
    settle({ ok: action !== 'failed discard' });
    await done;
    assert.equal(document.activeElement, action === 'failed discard' ? byId('shell-retry') : editorButton);
  }
});

test('retry is disabled when saving or importing', () => {
  const context = vm.createContext({ window: {} });
  vm.runInContext(source, context);
  for (const busy of ['saving', 'importing']) {
    context.snapshot = { load: { loaded: true, retryAvailable: true, inFlight: 0 },
      save: { [busy]: true }, sync: {}, migration: {}, status: {} };
    assert.equal(vm.runInContext('optionsShellViewState(snapshot).retryDisabled', context), true);
  }
});

test('a read error hides the editor only before settings have loaded', () => {
  const context = vm.createContext({ window: {} });
  vm.runInContext(source, context);
  const viewState = vm.runInContext('optionsShellViewState', context);
  const html = fs.readFileSync(path.join(__dirname, '../extension/options.html'), 'utf8');
  const selector = html.match(/^\s*(body[^\n]*load-error[^\n]* #app)\s*\{\s*display:\s*none;\s*\}/m)?.[1];
  const stateRequired = selector?.match(/\.options-shell-save-state\[data-state="([^"]+)"\]/)?.[1];
  assert.ok(selector);
  for (const loaded of [true, false]) {
    const state = viewState({
      load: { loaded, retryAvailable: true },
      save: { canSave: loaded, hasUnsavedWork: loaded },
      sync: {}, migration: {}, status: { type: 'idle' },
    });
    assert.equal(state.showLoadError, true);
    const hidesEditor = !stateRequired || stateRequired === state.saveState;
    assert.equal(hidesEditor, !loaded, `loaded=${loaded}, save state=${state.saveState}`);
  }
});
