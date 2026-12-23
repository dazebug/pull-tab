// Source contracts for the options page's storage boundary and module entry points.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const extension = path.join(__dirname, '../extension');
const read = name => fs.readFileSync(path.join(extension, name), 'utf8');

test('only Save writes option settings and views use no Chrome APIs or browser dialogs', () => {
  const source = read('options.js');
  for (const name of ['options-shell.js', 'options-replica.js', 'options-editor.js']) {
    assert.doesNotMatch(read(name), /\bchrome\s*\./, `${name} directly accesses Chrome APIs`);
  }
  for (const name of ['options.js', 'options-shell.js', 'options-replica.js', 'options-editor.js']) {
    assert.doesNotMatch(read(name), /\b(?:confirm|alert|prompt)\s*\(/, `${name} opens a browser dialog`);
  }
  const writes = [...source.matchAll(/\bchrome\.storage\.sync\.set\s*\(/g)];
  assert.equal(writes.length, 1);
  const saveStart = source.indexOf('async function saveSettings()');
  const saveEnd = source.indexOf('\nfunction settleSave(', saveStart);
  assert.ok(saveStart >= 0 && writes[0].index > saveStart && writes[0].index < saveEnd);
});

test('the page contains all module roots and loads the contract modules before the engine', () => {
  const html = read('options.html');
  for (const id of ['options-shell-root', 'options-replica-root', 'options-editor-root', 'options-shell-settings-root']) {
    assert.match(html, new RegExp(`id=["']${id}["']`));
  }
  assert.ok(html.indexOf('id="options-shell-root"') < html.indexOf('<main id="app"'));
  assert.ok(html.indexOf('id="options-shell-settings-root"') < html.indexOf('</main>'));
  const scripts = ['options-shell.js', 'options-replica.js', 'options-editor.js', 'options.js'];
  const positions = scripts.map(name => html.indexOf(`<script src="${name}"`));
  assert.equal(positions.every(position => position >= 0), true);
  assert.deepEqual(positions, [...positions].sort((a, b) => a - b));
});

test('the linked module stylesheets exist as local assets', () => {
  const html = read('options.html');
  for (const name of ['options-shell.css', 'options-replica.css', 'options-editor.css']) {
    assert.match(html, new RegExp(`<link[^>]+href=["']${name}["']`));
    assert.equal(fs.statSync(path.join(extension, name)).isFile(), true);
  }
});

test('the page makes the hidden attribute override module display styles', () => {
  const html = read('options.html');
  const shellStyles = read('options-shell.css');
  const baseStyles = html.match(/<style>([\s\S]*?)<\/style>/)?.[1] || '';
  assert.match(baseStyles, /^\s*\[hidden\]\s*\{\s*display:\s*none\s*!important;\s*\}\s*$/m);
  assert.doesNotMatch(shellStyles, /\[hidden\][^{]*\{[^}]*display\s*:\s*(?!none\b)/s);
});

test('the engine reads no rendered settings and only uses the module roots and inert gate', () => {
  const source = read('options.js');
  const lookups = [...source.matchAll(/document\.getElementById\('([^']+)'\)/g)].map(([, id]) => id);
  assert.deepEqual([...new Set(lookups)].sort(), [
    'app', 'options-editor-root', 'options-replica-root', 'options-shell-root', 'options-shell-settings-root',
  ]);
  assert.doesNotMatch(source, /document\.(?:querySelector|querySelectorAll)\s*\(/);
  assert.doesNotMatch(source, /(?:\.value|\.textContent|\.innerHTML)\s*(?:=|\+=)/,
    'engine state still depends on markup fields or legacy rendering');
});

test('the engine snapshot projects its global settings and status', () => {
  const source = read('options.js');
  assert.match(source, /const defaultMain = state\.defaultMain\.trim\(\) \|\| DEFAULT_MAIN/);
  assert.match(source, /loadErrorMessage: null/);
  assert.match(source, /status: \{ type: 'idle', message: '' \}/);
  assert.match(source, /errorMessage: state\.loadErrorMessage/);
});

test('Korean wrapping rules follow only the Korean document language', () => {
  const html = read('options.html');
  const baseStyles = html.match(/<style>([\s\S]*?)<\/style>/)?.[1] || '';
  const languageRules = [...baseStyles.matchAll(/([^{}]*:lang\([^)]*\)[^{}]*)\{([^{}]*)\}/g)]
    .filter(([, , declarations]) => /\b(?:word-break|overflow-wrap)\s*:/.test(declarations));
  assert.equal(languageRules.length, 1);
  assert.equal(languageRules[0][1].trim(), ':lang(ko)');
  assert.match(languageRules[0][2], /\bword-break:\s*keep-all\s*;/);
  assert.match(languageRules[0][2], /\boverflow-wrap:\s*anywhere\s*;/);
});

test('the engine dispatch contract is promise-based with structured outcomes', () => {
  const source = read('options.js');
  assert.match(source, /@typedef \{Object\} OptionsDispatchResult[\s\S]*?@property \{boolean\} ok[\s\S]*?@property \{\('not-loaded'\|'busy'\|'limit'\|'not-found'\|'needs-confirmation'\|'invalid'\|'failed'\)=\} \[reason\][\s\S]*?@property \{string=\} \[createdUid\][\s\S]*?@property \{OptionsEngineSnapshot\} snapshot/);
  assert.match(source, /@property \{\(action: OptionsEngineAction\) => Promise<OptionsDispatchResult>\} dispatch/);
});

test('dispatch mutates engine state without DOM edits or synthetic events', () => {
  const source = read('options.js');
  const start = source.indexOf('async function dispatchOptionsEngineAction(');
  const end = source.indexOf('\n/** @type {OptionsEngine} */', start);
  assert.ok(start >= 0 && end > start);
  const dispatch = source.slice(start, end);
  assert.doesNotMatch(dispatch, /document\.|\.click\s*\(|dispatchEvent\s*\(|\.value\s*=/);
});

test('the face editor reads its limit from defaults.js', () => {
  const defaults = read('defaults.js');
  const editor = read('options-editor.js');
  assert.match(defaults, /const FACE_MAX_LENGTH = 24;/);
  assert.match(editor, /maxLength = FACE_MAX_LENGTH/);
  assert.match(editor, /appendFaceCharacter\(face\.control\.value, character, FACE_MAX_LENGTH\)/);
  assert.doesNotMatch(editor, /maxLength:\s*24\b/);
});

test('page inert state is the union of independent engine reasons', () => {
  const engine = read('options.js');
  const shell = read('options-shell.js');
  assert.match(engine, /@typedef \{'first-load'\|'confirmation'\} OptionsInertReason/);
  assert.match(engine, /@property \{\(reason: OptionsInertReason, elements: ReadonlyArray<HTMLElement>, active: boolean\) => void\} setInertReason/);
  assert.match(engine, /function updateLoadedGate\(\)\s*\{[^}]*setOptionsPageInertReason\('first-load', \[document\.getElementById\('app'\)\], !state\.loaded\)/s);
  assert.match(engine, /setInertReason: setOptionsPageInertReason/);
  assert.match(shell, /engine\.setInertReason\('confirmation', confirmationBackground, inert\)/);
  assert.match(shell, /engine\.setInertReason\('first-load', \[settingsRegion\], settings\.inert\)/);
  const inertWriters = [...engine.matchAll(/\.inert\s*=/g)];
  assert.equal(inertWriters.length, 1, 'only the engine reason manager writes the inert property');
  for (const name of ['options-shell.js', 'options-replica.js', 'options-editor.js']) {
    assert.doesNotMatch(read(name), /\.inert\s*=(?!=)|setAttribute\('inert'|removeAttribute\('inert'/, `${name} delegates inert state to the engine`);
  }

  const start = engine.indexOf('const optionsPageInertReasons = new WeakMap();');
  const end = engine.indexOf('\nfunction updateLoadedGate()', start);
  assert.ok(start >= 0 && end > start, 'the engine must own the inert reason manager');
  const context = vm.createContext({});
  vm.runInContext(`${engine.slice(start, end)}\nglobalThis.setOptionsPageInertReason = setOptionsPageInertReason;`, context);
  const element = {
    attributes: new Set(),
    get inert() { return this.attributes.has('inert'); },
    set inert(value) { this.toggleAttribute('inert', value); },
    toggleAttribute(name, force) {
      if (force) this.attributes.add(name);
      else this.attributes.delete(name);
    },
  };
  context.setOptionsPageInertReason('first-load', [element], true);
  context.setOptionsPageInertReason('confirmation', [element], true);
  context.setOptionsPageInertReason('first-load', [element], false);
  assert.equal(element.inert, true, 'finishing the load cannot release an open confirmation');
  context.setOptionsPageInertReason('confirmation', [element], false);
  assert.equal(element.inert, false, 'closing the last blocker releases the element');
});

function optionsNavigationHarness() {
  const windowEvents = new Map();
  const timers = new Map();
  let timerId = 0;
  let writeSettings;
  const app = { inert: true };
  const selected = [];
  const removed = [];
  let listener;
  let readSession;
  let readSettings;
  let rejectSettings;
  const context = vm.createContext({
    console,
    queueMicrotask,
    setTimeout: fn => { timers.set(++timerId, fn); return timerId; },
    clearTimeout: id => timers.delete(id),
    URL,
    TextEncoder,
    File, Blob,
    document: { getElementById: () => app, createElement: () => ({ click() {}, remove() {} }), body: { appendChild() {} } },
    window: {
      optionsShell: { mount() {} },
      optionsReplica: { mount() {}, showPage: kind => selected.push(kind) },
      optionsEditor: { mount() {} },
      addEventListener: (name, handler) => windowEvents.set(name, handler),
    },
    chrome: { tabs: { getCurrent: async () => ({ id: 33 }) }, i18n: { getMessage: (id, args = []) =>
      ['ext_import_skippedNote', 'ext_status_importedWithNotes'].includes(id) ? [id, ...args].join(' ') : id }, storage: {
      onChanged: { addListener: fn => { listener = fn; } },
      session: {
        get: () => {
          assert.equal(typeof listener, 'function');
          return new Promise(resolve => { readSession = resolve; });
        },
        remove: async key => { removed.push(key); },
      },
      sync: {
        get: () => new Promise((resolve, reject) => { readSettings = resolve; rejectSettings = reject; }),
        set: value => new Promise(resolve => { writeSettings = () => resolve(value); }),
      },
    } },
  });
  for (const name of ['i18n.js', 'defaults.js', 'migrations.js', 'options.js']) {
    vm.runInContext(read(name), context, { filename: name });
  }
  const run = source => vm.runInContext(source, context);
  return {
    selected, removed, run,
    beforeUnload: event => windowEvents.get("beforeunload")(event),
    event: newValue => listener({ optionsKind: { newValue } }, 'session'),
    async startup(kind) { readSession({ optionsKind: kind }); await Promise.resolve(); await Promise.resolve(); },
    async load(data = {}) { readSettings(data); await Promise.resolve(); await Promise.resolve(); },
    write: () => writeSettings(),
    async failLoad(message) { rejectSettings(new Error(message)); await Promise.resolve(); await Promise.resolve(); },
    expire: () => { for (const fn of timers.values()) fn(); timers.clear(); },
    sync: changes => listener(changes, "sync"),
    act: action => run(`dispatchOptionsEngineAction(${JSON.stringify(action)})`),
    snapshot: () => run("getOptionsEngineSnapshot()"),
    import: text => {
      context.importFile = new File([text], "settings.json");
      return run("dispatchOptionsEngineAction({ type: 'import-file', file: importFile })");
    },
    failRead() { rejectSettings(new Error('storage unavailable')); },
  };
}

test('only the addressed options tab consumes a targeted session request', async () => {
  const page = optionsNavigationHarness();
  await page.load();
  await page.startup({ kind: 'issue', tabId: 44 });
  assert.deepEqual(page.selected, []);
  assert.deepEqual(page.removed, []);
  await page.event({ kind: 'repo', tabId: 33 });
  assert.deepEqual(page.selected, ['repo']);
  assert.deepEqual(page.removed, ['optionsKind']);
});

test('startup location is consumed and waits for the first settings load', async () => {
  const page = optionsNavigationHarness();
  await page.startup('repo');
  assert.deepEqual(page.selected, []);
  assert.deepEqual(page.removed, ['optionsKind']);
  await page.load();
  assert.deepEqual(page.selected, ['repo']);
});

test('warm location events win over the startup read and can repeat the same kind', async () => {
  const page = optionsNavigationHarness();
  page.event('pr-list');
  await page.startup('pr');
  await page.load();
  page.event('pr-list');
  page.event(undefined);
  page.event('constructor');
  assert.deepEqual(page.selected, ['pr-list', 'pr-list']);
  assert.deepEqual(page.removed, ['optionsKind', 'optionsKind', 'optionsKind']);
});

test('a full-page confirmation defers location without mutating edits, review, or conflict state', async () => {
  const page = optionsNavigationHarness();
  await page.startup(undefined);
  await page.load();
  page.run(`state.buttons.pr[0].command = 'edited';
    state.reviewTouched = true;
    state.migrationPanelOpen = true;
    state.staleSinceLoad = true;
    setOptionsPageInertReason('confirmation', [document.getElementById('app')], true)`);
  const snapshot = () => page.run('JSON.stringify(getOptionsEngineSnapshot())');
  const before = snapshot();
  page.event('pr');
  page.event('issue-list');
  assert.deepEqual(page.selected, []);
  assert.equal(page.run("document.getElementById('app').inert"), true);
  page.run("setOptionsPageInertReason('confirmation', [document.getElementById('app')], false)");
  await Promise.resolve();
  assert.deepEqual(page.selected, ['issue-list']);
  assert.equal(snapshot(), before);
});

test('saving after a failed settings read clears the alert and applies the waiting location', async () => {
  const page = optionsNavigationHarness();
  await page.load();
  const discard = page.run("dispatchOptionsEngineAction({ type: 'discard', confirmed: true })");
  page.failRead();
  assert.equal((await discard).ok, false);
  await page.event('issue');
  assert.deepEqual(page.selected, []);
  const save = page.run("dispatchOptionsEngineAction({ type: 'save' })");
  await page.load();
  page.write();
  const saved = await save;
  assert.equal(saved.ok, true);
  assert.equal(saved.snapshot.load.errorMessage, null);
  assert.deepEqual(page.selected, ['issue']);
});

test('a successful retry removes the read alert without leaving a second status', async () => {
  const page = optionsNavigationHarness();
  page.failRead();
  await Promise.resolve();
  assert.equal(page.run('getOptionsEngineSnapshot().status.type'), 'idle');
  const retry = page.run("dispatchOptionsEngineAction({ type: 'retry-load' })");
  await page.load();
  const loaded = await retry;
  assert.equal(loaded.ok, true);
  assert.equal(loaded.snapshot.load.errorMessage, null);
  assert.equal(loaded.snapshot.status.type, 'idle');
});

test('canonical drafts start clean and ignore reverted fields, order, additions and empty rows', async () => {
  const h = optionsNavigationHarness();
  await h.load();
  const kind = 'pr';
  const act = (type, fields) => h.act({ type, kind, ...fields });
  const { createdUid: extra } = await act('button-add');
  await act('preset-replace', { uid: extra, presetId: 'pr.checkoutClaude' });
  const saved = h.act({ type: 'save' });
  await h.load();
  h.write();
  assert.equal((await saved).ok, true);
  const [first, second] = h.snapshot().buttons.pr;
  assert.equal(h.snapshot().dirty, false);
  await act('button-patch', { uid: first.uid, patch: { face: 'Changed' } });
  assert.equal(h.snapshot().dirty, true);
  await act('button-patch', { uid: first.uid, patch: { face: first.face } });
  assert.equal(h.snapshot().dirty, false);
  await act('button-move', { uid: second.uid, beforeUid: first.uid });
  assert.equal(h.snapshot().dirty, true);
  await act('button-move', { uid: first.uid, beforeUid: second.uid });
  assert.equal(h.snapshot().dirty, false);
  const { createdUid } = await act('button-add');
  assert.equal(h.snapshot().dirty, true);
  await act('button-remove', { uid: createdUid });
  assert.equal(h.snapshot().dirty, false);
  await act('input-add', { buttonUid: first.uid });
  await act('override-add');
  assert.equal(h.snapshot().dirty, false);
  await act('override-patch', { index: 0, patch: { repo: 'a/b' } });
  assert.equal(h.snapshot().dirty, true);
  await act('override-patch', { index: 0, patch: { repo: '' } });
  assert.equal(h.snapshot().dirty, false);
});

test('preset replacement protects every edited field and accepts the untouched blank', async () => {
  const h = optionsNavigationHarness();
  await h.load();
  const kind = 'pr';
  const presetId = 'pr.checkout';
  const { createdUid: uid } = await h.act({ type: 'button-add', kind });
  await h.act({ type: 'input-add', kind, buttonUid: uid });
  const replace = () => h.act({ type: 'preset-replace', kind, uid, presetId });
  assert.equal((await replace()).ok, true);
  const original = h.snapshot().buttons.pr.find(button => button.uid === uid);
  for (const [field, value] of Object.entries({
    command: 'echo custom', face: 'Custom', label: '', claudeInputs: ['custom'],
  })) {
    if (field === 'claudeInputs') await h.act({ type: 'input-add', kind, buttonUid: uid, value: value[0] });
    else await h.act({ type: 'button-patch', kind, uid, patch: { [field]: value } });
    assert.equal((await replace()).reason, 'needs-confirmation', field);
    if (field === 'claudeInputs') await h.act({ type: 'input-remove', kind, buttonUid: uid, inputIndex: 0 });
    else await h.act({ type: 'button-patch', kind, uid, patch: { [field]: original[field] } });
  }
});

test('field validation returns a diagnostic without publishing a top notice', async () => {
  const h = optionsNavigationHarness();
  await h.load();
  const { createdUid: uid } = await h.act({ type: 'button-add', kind: 'pr' });
  const result = await h.act({ type: 'save' });
  assert.equal(result.reason, 'invalid');
  h.expire();
  assert.equal(h.snapshot().status.type, 'idle');
  assert.deepEqual(JSON.parse(JSON.stringify(result.diagnostic)), { kind: 'pr', uid, field: 'command' });
  await h.act({ type: 'button-patch', kind: 'pr', uid, patch: { command: 'pwd' } });
  await h.act({ type: 'override-add' });
  await h.act({ type: 'override-patch', index: 0, patch: { repo: 'a/b' } });
  const override = await h.act({ type: 'save' });
  assert.deepEqual(JSON.parse(JSON.stringify(override.diagnostic)), { override: 0, field: 'branch' });
  await h.act({ type: 'override-patch', index: 0, patch: { branch: 'main' } });
  await h.act({ type: 'override-add' });
  await h.act({ type: 'override-patch', index: 1, patch: { repo: 'a/b', branch: 'main' } });
  const duplicate = await h.act({ type: 'save' });
  assert.deepEqual(JSON.parse(JSON.stringify(duplicate.diagnostic)), { override: 1, field: 'repo' });
});

test('a successful save compares subsequent edits with the submitted payload', async () => {
  for (const inFlightValue of ['main', 'draft']) {
    const h = optionsNavigationHarness();
    await h.load();
    await h.act({ type: 'main-patch', value: 'submitted' });
    const saving = h.act({ type: 'save' });
    await h.load();
    await h.act({ type: 'main-patch', value: inFlightValue });
    h.write();
    assert.equal((await saving).ok, true);
    assert.equal(h.snapshot().dirty, true);
    await h.act({ type: 'main-patch', value: 'submitted' });
    assert.equal(h.snapshot().dirty, false);
  }
});

test('opening migration review is clean and checkbox selection protects against remote adoption', async () => {
  const h = optionsNavigationHarness();
  const legacy = h.run("({ version: 0, prListButtons: [{ emoji: '🤖', label: '', command: 'gh pr checkout {pr}' }] })");
  await h.load(legacy);
  await h.act({ type: 'migration-panel-toggle' });
  assert.equal(h.snapshot().save.hasUnsavedWork, false);
  assert.equal(h.snapshot().migration.reviewTouched, false);
  const [candidate] = h.snapshot().migration.actionable;
  assert.equal(candidate.label, '🤖');
  await h.act({ type: 'migration-selection', uid: candidate.uid, selected: false });
  assert.equal(h.snapshot().save.hasUnsavedWork, false);
  assert.equal(h.snapshot().migration.reviewTouched, true);
  h.sync({ defaultMain: { newValue: 'remote' } });
  assert.equal(h.snapshot().sync.staleSinceLoad, true);
  assert.equal(h.snapshot().load.inFlight, 0);
  assert.equal(h.snapshot().migration.selectedUids.includes(candidate.uid), false);
});

test('a reverted draft stays clean but invalidates a late storage read', async () => {
  const h = optionsNavigationHarness();
  await h.load();
  h.sync({ defaultMain: { newValue: 'remote' } });
  assert.equal(h.snapshot().load.inFlight, 1);
  await h.act({ type: 'main-patch', value: 'temporary' });
  await h.act({ type: 'main-patch', value: 'main' });
  assert.equal(h.snapshot().dirty, false);
  await h.load({ defaultMain: 'remote' });
  assert.equal(h.snapshot().globalSettings.defaultMain, 'main');
  assert.equal(h.snapshot().sync.staleSinceLoad, true);
});

test('clean Save writes defaults and expires only its success message', async () => {
  const h = optionsNavigationHarness();
  await h.load();
  assert.equal(h.snapshot().dirty, false);
  const saving = h.act({ type: 'save' });
  await h.load();
  h.write();
  assert.equal((await saving).ok, true);
  assert.equal(h.snapshot().dirty, false);
  assert.equal(h.snapshot().status.message, 'ext_status_saved');
  h.expire();
  assert.equal(h.snapshot().status.type, 'idle');
});

test('import and reset compare the draft and retain explicit migration consent', async () => {
  const h = optionsNavigationHarness();
  await h.load({ defaultMain: 'main', version: 2 });
  assert.equal(h.snapshot().dirty, false);
  assert.equal(h.snapshot().save.versionToWrite, 2);
  assert.equal((await h.import('{"defaultMain":"trunk","version":2}')).ok, true);
  assert.equal(h.snapshot().dirty, true);
  assert.equal(h.snapshot().save.versionToWrite, 2);
  assert.equal((await h.import('{"defaultMain":"main","version":2}')).ok, true);
  assert.equal(h.snapshot().dirty, false);
  await h.act({ type: 'reset' });
  assert.equal(h.snapshot().dirty, true);
  assert.equal(h.snapshot().save.versionToWrite, h.run('SETTINGS_VERSION'));
});

test('beforeunload warns when an in-flight Save will outlast a reverted draft', async () => {
  const h = optionsNavigationHarness();
  await h.load();
  await h.act({ type: 'main-patch', value: 'submitted' });
  const saving = h.act({ type: 'save' });
  await h.load();
  await h.act({ type: 'main-patch', value: 'main' });
  assert.equal(h.snapshot().dirty, false);
  let warned = false;
  h.beforeUnload({ preventDefault() { warned = true; } });
  h.write();
  await saving;
  assert.equal(warned, true);
});

test('a failed initial read leaves retry available and a successful retry opens options', async () => {
  const h = optionsNavigationHarness();
  await h.failLoad('test read failure');
  assert.equal(h.snapshot().load.status, 'error');
  assert.equal(h.snapshot().load.retryAvailable, true);
  assert.match(h.snapshot().load.errorMessage, /test read failure/);
  assert.equal(h.run("document.getElementById('app').inert"), true);
  const retry = h.act({ type: 'retry-load' });
  await h.load();
  assert.equal((await retry).ok, true);
  assert.equal(h.snapshot().load.status, 'loaded');
  assert.equal(h.run("document.getElementById('app').inert"), false);
});

test('explicit latest load skips confirmation for review choices and confirms dirty drafts', async () => {
  const h = optionsNavigationHarness();
  await h.load({ version: 2, prListButtons: [{ face: 'PR', command: 'gh pr checkout {pr}' }] });
  const [candidate] = h.snapshot().migration.actionable;
  await h.act({ type: 'migration-selection', uid: candidate.uid, selected: false });
  h.sync({ defaultMain: { newValue: 'trunk' } });
  assert.equal(h.snapshot().sync.staleSinceLoad, true);
  const latest = h.act({ type: 'adopt-latest' });
  await h.load({ defaultMain: 'trunk', version: 2 });
  assert.equal((await latest).ok, true);
  assert.equal(h.snapshot().globalSettings.defaultMain, 'trunk');
  await h.act({ type: 'main-patch', value: 'draft' });
  assert.equal((await h.act({ type: 'adopt-latest' })).reason, 'needs-confirmation');
});

test('migration replans edited checkout before and after Save without reviewing a stale choice', async () => {
  for (const saveFirst of [false, true]) {
    const h = optionsNavigationHarness();
    const stored = { version: 2, prListButtons: [{ face: 'PR', command: 'gh pr checkout {pr}' }] };
    await h.load(stored);
    const kind = 'pr-list';
    const uid = h.snapshot().buttons[kind][0].uid;
    for (const selected of [false, true]) await h.act({ type: 'migration-selection', uid, selected });
    let warned = false;
    h.beforeUnload({ preventDefault() { warned = true; } });
    await h.act({ type: 'button-patch', kind, uid, patch: { command: 'gh pr checkout {pr} && echo updated' } });
    if (saveFirst) {
      const saving = h.act({ type: 'save' });
      await h.load(stored);
      h.write();
      await saving;
      assert.equal(h.snapshot().migration.actionable[0].from, 'gh pr checkout {pr} && echo updated');
    } else {
      await h.act({ type: 'migration-apply' });
      assert.equal(h.snapshot().save.versionToWrite, 2);
      assert.equal(h.snapshot().migration.pending, true);
    }
    assert.equal(warned, true);
  }
});

test('successful retry clears its obsolete loading status', async () => {
  const h = optionsNavigationHarness();
  await h.failLoad('test read failure');
  const retry = h.act({ type: 'retry-load' });
  await h.load();
  await retry;
  assert.equal(h.snapshot().status.type, 'idle');
});

test('an unchecked migration choice survives replanning with an empty Claude row', async () => {
  const h = optionsNavigationHarness();
  const kind = 'pr-list';
  await h.load({ version: 2, prListButtons: [
    { face: 'A', command: 'claude', claudeInputs: ['!gh pr diff {pr}'] },
    { face: 'B', command: 'gh pr checkout {pr}' },
  ] });
  const [a, b] = h.snapshot().buttons[kind];
  await h.act({ type: 'migration-selection', uid: a.uid, selected: false });
  await h.act({ type: 'input-add', kind, buttonUid: a.uid });
  await h.act({ type: 'button-patch', kind, uid: b.uid, patch: { command: 'gh pr checkout {pr} && echo changed' } });
  await h.act({ type: 'migration-apply' });
  assert.equal(h.snapshot().migration.pending, true);
  assert.ok(h.snapshot().migration.actionable.some(candidate => candidate.uid === a.uid));
  assert.equal(h.snapshot().migration.selectedUids.includes(a.uid), false);
});

async function refuseOversizedSave(h) {
  const { uid } = h.snapshot().buttons.pr[0];
  await h.act({ type: 'button-patch', kind: 'pr', uid, patch: { command: 'x'.repeat(9000) } });
  assert.equal((await h.act({ type: 'save' })).ok, false);
  return uid;
}

test('shortening an oversized command clears its Save refusal without clearing the import result', async () => {
  const h = optionsNavigationHarness();
  await h.load();
  const uid = await refuseOversizedSave(h);
  assert.equal((await h.import('{"version":3,"defaultMain":"trunk"}')).ok, true);
  assert.equal(h.snapshot().status.type, 'info');
  assert.ok(h.snapshot().saveRefusal);
  await h.act({ type: 'button-patch', kind: 'pr', uid, patch: { command: 'pwd' } });
  assert.equal(h.snapshot().saveRefusal, '');
  assert.equal(h.snapshot().status.type, 'info');
  await h.act({ type: 'button-patch', kind: 'pr', uid, patch: { command: 'x'.repeat(9000) } });
  assert.equal(h.snapshot().saveRefusal, '');
});

test('export reports its result alongside an outstanding size refusal', async () => {
  const h = optionsNavigationHarness();
  const saved = { version: 3, defaultMain: 'main' };
  await h.load(saved);
  await refuseOversizedSave(h);
  const exporting = h.act({ type: 'export-saved' });
  await h.load(saved);
  await exporting;
  assert.equal(h.snapshot().status.message, 'ext_export_excludedUnsaved');
  assert.ok(h.snapshot().saveRefusal);
  await h.act({ type: 'dismiss-status' });
  assert.equal(h.snapshot().saveRefusal, '');
  assert.equal(h.snapshot().status.type, 'idle');
});

test('applying checked review rewrites the current Claude rows without restoring or dropping empty rows', async () => {
  for (const startsEmpty of [true, false]) {
    const h = optionsNavigationHarness();
    const kind = 'pr-list';
    const claudeInputs = startsEmpty ? ['!gh pr diff {pr}', ''] : ['!gh pr diff {pr}'];
    await h.load();
    await h.import(JSON.stringify({ version: 2, prListButtons: [{ face: 'A', command: 'claude', claudeInputs }] }));
    const { uid } = h.snapshot().buttons[kind][0];
    await h.act({ type: 'migration-panel-toggle' });
    await h.act(startsEmpty
      ? { type: 'input-remove', kind, buttonUid: uid, inputIndex: 1 }
      : { type: 'input-add', kind, buttonUid: uid });
    await h.act({ type: 'migration-apply' });
    const expected = startsEmpty ? ['!gh pr diff {number}'] : ['!gh pr diff {number}', ''];
    assert.deepEqual(Array.from(h.snapshot().buttons[kind][0].claudeInputs), expected);
  }
});

test('partial review reports applied and outstanding candidates alongside a size refusal', async () => {
  const h = optionsNavigationHarness();
  const kind = 'pr-list';
  await h.load({ version: 2, prListButtons: ['A', 'B'].map(face => ({ face, command: 'gh pr checkout {pr}' })) });
  const [, b] = h.snapshot().buttons[kind];
  await h.act({ type: 'migration-panel-toggle' });
  await h.act({ type: 'button-patch', kind, uid: b.uid, patch: { command: 'gh pr checkout {pr} && echo changed' } });
  await refuseOversizedSave(h);
  assert.equal((await h.act({ type: 'migration-apply' })).ok, true);
  assert.equal(h.snapshot().migration.pending, true);
  assert.equal(h.snapshot().buttons[kind][0].command, 'gh pr checkout {number}');
  assert.equal(h.snapshot().status.message, 'ext_migration_appliedWithDeclined');
  assert.ok(h.snapshot().saveRefusal);
});

test('repeated size refusal keeps the partial import result and skipped section', async () => {
  const h = optionsNavigationHarness();
  await h.load();
  const uid = await refuseOversizedSave(h);
  assert.equal((await h.import('{"version":3,"defaultMain":"trunk","prListButtons":[]}')).ok, true);
  const imported = h.snapshot().status;
  assert.equal(imported.type, 'info');
  assert.match(imported.message, /prListButtons/);
  assert.ok(h.snapshot().saveRefusal);
  assert.equal((await h.act({ type: 'save' })).ok, false);
  assert.ok(h.snapshot().saveRefusal);
  assert.deepEqual(h.snapshot().status, imported);
  await h.act({ type: 'button-patch', kind: 'pr', uid, patch: { command: 'pwd' } });
  assert.equal(h.snapshot().saveRefusal, '');
  assert.deepEqual(h.snapshot().status, imported);
});

test('size refusal clears the preceding Save success', async () => {
  const h = optionsNavigationHarness();
  await h.load();
  const saving = h.act({ type: 'save' });
  await h.load();
  h.write();
  assert.equal((await saving).ok, true);
  assert.equal(h.snapshot().status.type, 'success');
  await refuseOversizedSave(h);
  assert.ok(h.snapshot().saveRefusal);
  assert.equal(h.snapshot().status.type, 'idle');
});

test('a command-only preview leaves a newly added legacy input for a second review', async () => {
  const h = optionsNavigationHarness();
  const kind = 'pr-list';
  const stored = { version: 2, prListButtons: [{ face: 'PR', command: 'gh pr checkout {pr}' }] };
  await h.load(stored);
  const { uid } = h.snapshot().buttons[kind][0];
  await h.act({ type: 'migration-panel-toggle' });
  await h.act({ type: 'input-add', kind, buttonUid: uid, value: '!gh pr diff {pr}' });
  await h.act({ type: 'migration-apply' });
  assert.equal(h.snapshot().migration.pending, true, 'the legacy input still needs review');
  const [remaining] = h.snapshot().migration.actionable;
  assert.equal(remaining.uid, uid);
  assert.deepEqual(Array.from(remaining.fromInputs), ['!gh pr diff {pr}']);
  const saving = h.act({ type: 'save' });
  await h.load(stored);
  h.write();
  assert.equal((await saving).ok, true);
  assert.equal(h.snapshot().save.loadedVersion, 2);
  await h.act({ type: 'migration-apply' });
  const [button] = h.snapshot().buttons[kind];
  assert.equal(h.snapshot().migration.pending, false);
  assert.equal(h.snapshot().save.versionToWrite, 3);
  assert.equal(button.command, 'gh pr checkout {number}');
  assert.deepEqual(Array.from(button.claudeInputs), ['!gh pr diff {number}']);
});

test('a legacy button added after preview keeps review open unless it was unchecked', async () => {
  const h = optionsNavigationHarness();
  const kind = 'pr-list';
  await h.load({ version: 2, prListButtons: [{ face: 'PR', command: 'gh pr checkout {pr}' }] });
  await h.act({ type: 'migration-panel-toggle' });
  const { createdUid: uid } = await h.act({ type: 'button-add', kind });
  await h.act({ type: 'button-patch', kind, uid, patch: { command: 'gh pr checkout {pr}' } });
  await h.act({ type: 'migration-apply' });
  assert.equal(h.snapshot().migration.pending, true, 'the new button still needs review');
  assert.deepEqual(Array.from(h.snapshot().migration.actionable, item => item.uid), [uid]);
  await h.act({ type: 'migration-selection', uid, selected: false });
  await h.act({ type: 'migration-apply' });
  assert.equal(h.snapshot().migration.pending, false);
  assert.equal(h.snapshot().save.versionToWrite, 3);
});

test('Apply finishes a v0 review with a custom command left unchecked by default', async () => {
  const h = optionsNavigationHarness();
  const checkout = 'z {repo} && git fetch origin && { git checkout {branch} || cd ../{repo}-{branch_underbar}; }';
  const custom = 'z {repo} && npm test';
  const stored = { version: 0, buttons: [
    { face: 'Checkout', command: checkout },
    { face: 'Test', command: custom },
  ] };
  await h.load(stored);
  await h.act({ type: 'migration-panel-toggle' });
  const [preset, edited] = h.snapshot().buttons.pr;
  assert.deepEqual(Array.from(h.snapshot().migration.selectedUids), [preset.uid]);
  assert.equal(h.snapshot().migration.actionable.find(item => item.uid === edited.uid).effect, 'behavior-change');

  assert.equal((await h.act({ type: 'migration-apply' })).ok, true);
  assert.deepEqual(Array.from(h.snapshot().buttons.pr, button => button.command), [
    checkout.replace('z {repo}', '{cd}'), custom,
  ]);
  assert.equal(h.snapshot().migration.pending, false, 'the unchecked custom command is already decided');
  const saving = h.act({ type: 'save' });
  await h.load(stored);
  h.write();
  assert.equal((await saving).ok, true);
  assert.equal(h.snapshot().save.loadedVersion, 3);
});

test('an unchecked command proposal does not decide a later input proposal for the same button', async () => {
  const h = optionsNavigationHarness();
  const kind = 'pr-list';
  const stored = { version: 2, prListButtons: ['A', 'B'].map(face => ({ face, command: 'gh pr checkout {pr}' })) };
  await h.load(stored);
  const [a] = h.snapshot().buttons[kind];
  await h.act({ type: 'migration-panel-toggle' });
  await h.act({ type: 'migration-selection', uid: a.uid, selected: false });
  await h.act({ type: 'button-patch', kind, uid: a.uid, patch: { command: 'gh pr checkout {number}' } });
  await h.act({ type: 'input-add', kind, buttonUid: a.uid, value: '!gh pr diff {pr}' });

  await h.act({ type: 'migration-apply' });
  const { migration } = h.snapshot();
  assert.equal(migration.pending, true, 'the input proposal was never declined');
  assert.deepEqual(Array.from(migration.actionable, item => item.uid), [a.uid]);
  const [remaining] = migration.actionable;
  assert.equal(remaining.from, remaining.to);
  assert.deepEqual(Array.from(remaining.fromInputs), ['!gh pr diff {pr}']);
  assert.deepEqual(Array.from(remaining.toInputs), ['!gh pr diff {number}']);
  const saving = h.act({ type: 'save' });
  await h.load(stored);
  h.write();
  assert.equal((await saving).ok, true);
  assert.equal(h.snapshot().save.loadedVersion, 2);

  await h.act({ type: 'migration-apply' });
  assert.equal(h.snapshot().migration.pending, false);
  assert.equal(h.snapshot().save.versionToWrite, 3);
  assert.deepEqual(Array.from(h.snapshot().buttons[kind][0].claudeInputs), ['!gh pr diff {number}']);
});
