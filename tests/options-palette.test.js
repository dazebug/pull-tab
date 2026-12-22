const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const read = name => fs.readFileSync(path.join(__dirname, '../extension', name), 'utf8');
const html = read('options.html');
const root = html.match(/:root\s*\{([^}]+)\}/);
const entries = [...root[1].matchAll(/--([\w-]+):\s*(#[\da-fA-F]+);/g)].map(([, key, value]) => [key, value]);
const palette = Object.fromEntries(entries);
const css = ['shell', 'editor', 'replica'].map(name => read(`options-${name}.css`));
const shell = read('options-shell.js');

test('options root defines the exact Pull Tab palette', () => {
  assert.deepEqual(entries, Object.entries({
    bg: '#17121C', panel: '#241B2A', chip: '#100C14', border: '#3B2F43', outline: '#857591',
    text: '#F3EEF6', dim: '#B7ABC0', faint: '#9688A0', ok: '#7FC581', warn: '#F7C243',
    err: '#F6558A', accent: '#FF703C', ink: '#2E1E33', selected: '#2E1E33',
  }));
});

test('options colors come from tokens and notices have no colored left strips', () => {
  // GitHub scenery and simulated button faces retain their own colors.
  const github = /--gh-(?:canvas|inset|subtle|border|muted-border|fg|muted|accent|button|button-border|green|green-hover|green-fg|warning|danger|tc-green|window-bar|address|topbar|dim|led-red|led-yellow|led-green|avatar|white|open-tab|closed):\s*#[\da-fA-F]+;/g;
  const styles = [html.match(/<style>([\s\S]*?)<\/style>/)[1].replace(root[0], ''), ...css];
  styles[3] = styles[3].replace(github, '');
  assert.deepEqual(styles.flatMap(style => style.match(/#[\da-fA-F]{3,8}\b/g) || []), []);
  assert.doesNotMatch(css[1], /border-left(?:-color)?:/);
});

function luminance(role) {
  assert.ok(palette[role], role);
  return palette[role].slice(1).match(/../g).reduce((sum, byte, index) => {
    const channel = parseInt(byte, 16) / 255;
    const linear = channel <= 0.04045 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4;
    return sum + linear * [0.2126, 0.7152, 0.0722][index];
  }, 0);
}

test('options text, glyphs and interaction outlines meet contrast thresholds', () => {
  function check(foreground, background, threshold) {
    const levels = [luminance(foreground), luminance(background)].sort((a, b) => b - a);
    const ratio = (levels[0] + 0.05) / (levels[1] + 0.05);
    assert.ok(ratio >= threshold, `${foreground} on ${background}: ${ratio.toFixed(2)} < ${threshold}`);
  }
  for (const surface of ['bg', 'panel', 'chip']) {
    for (const role of ['text', 'dim', 'faint', 'ok', 'warn', 'err']) check(role, surface, 4.5);
    check('outline', surface, 3);
    for (const glyph of ['ok', 'warn', 'err']) check(glyph, surface, 3);
    check('accent', surface, 3);
  }
  for (const role of ['text', 'dim', 'faint', 'warn']) check(role, 'selected', 4.5);
  check('outline', 'selected', 3);
  check('accent', 'selected', 3);
  check('ink', 'accent', 4.5);
});

test('status renderer draws distinct filled glyphs with cutouts and leaves information unmarked', () => {
  const context = vm.createContext({ window: {} });
  vm.runInContext(shell, context);
  const glyph = vm.runInContext('optionsStatusGlyph', context);
  const icons = ['success', 'warning', 'error'].map(glyph);
  for (const icon of icons) assert.match(icon, /<svg[^>]*aria-hidden="true"[^>]*><path[^>]*fill-rule="evenodd"/);
  assert.equal(new Set(icons.map(icon => icon.match(/ d="([^"]+)"/)[1])).size, 3);
  assert.equal(glyph('info'), '');
});

test('only an enabled and unobscured Save receives the accent class', () => {
  const context = vm.createContext({ window: {} });
  vm.runInContext(shell, context);
  const update = vm.runInContext('updateOptionsSaveAccent', context);
  for (const disabled of [false, true]) {
    for (const confirmationOpen of [false, true]) {
      for (const hasUnsavedWork of [false, true]) {
        const classes = new Set(['is-primary']);
        update({ disabled, classList: { toggle: (name, on) => on ? classes.add(name) : classes.delete(name) } }, confirmationOpen, hasUnsavedWork);
        assert.equal(classes.has('is-primary'), !disabled && !confirmationOpen && hasUnsavedWork);
      }
    }
  }
  assert.doesNotMatch(shell + read('options-editor.js'), /btn-primary/);
  assert.match(shell, /updateOptionsSaveAccent\(save, !confirmation.hidden, viewState.saveState === 'dirty'\)/);
  assert.match(shell, /updateOptionsSaveAccent\(save, inert, saveState.dataset.state === 'dirty'\)/);
});

test('locale messages leave leading status glyphs to the options renderer', () => {
  const matches = [];
  for (const locale of ['en', 'ko', 'ja', 'zh_CN', 'zh_TW']) {
    const messages = JSON.parse(read(`_locales/${locale}/messages.json`));
    for (const [key, { message }] of Object.entries(messages)) {
      if (/^\s*[●○✓✗✔✘⚠]/u.test(message)) matches.push(`${locale}/${key}`);
    }
  }
  assert.deepEqual(matches, []);
});

test('the command prompt and textarea share the browser focus outline', () => {
  assert.match(css[1], /\.options-editor-command-box:focus-within\s*\{\s*outline: auto -webkit-focus-ring-color;\s*\}/);
  assert.match(css[1], /\.options-editor-command-box \.options-editor-control:focus\s*\{\s*outline: none;\s*\}/);
});
