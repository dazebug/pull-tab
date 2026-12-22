const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const read = name => fs.readFileSync(path.join(__dirname, '../extension', name), 'utf8');
const html = read('options.html');
const root = html.match(/:root\s*\{([^}]+)\}/);
const css = ['shell', 'editor', 'replica'].map(name => read(`options-${name}.css`));
const shell = read('options-shell.js');

test('options colors come from tokens and notices have no colored left strips', () => {
  // GitHub scenery and simulated button faces retain their own colors.
  const github = /--gh-(?:canvas|inset|subtle|border|muted-border|fg|muted|accent|button|button-border|green|green-hover|green-fg|warning|danger|tc-green|window-bar|address|topbar|dim|led-red|led-yellow|led-green|avatar|white|open-tab|closed):\s*#[\da-fA-F]+;/g;
  const styles = [html.match(/<style>([\s\S]*?)<\/style>/)[1].replace(root[0], ''), ...css];
  styles[3] = styles[3].replace(github, '');
  assert.deepEqual(styles.flatMap(style => style.match(/#[\da-fA-F]{3,8}\b/g) || []), []);
  assert.doesNotMatch(css[1], /border-left(?:-color)?:/);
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
  let accented;
  const save = { disabled: false, classList: { toggle: (_, on) => { accented = on; } } };
  const render = (hasUnsavedWork, staleSinceLoad, confirmationOpen = false) => {
    update(save, confirmationOpen, { save: { hasUnsavedWork }, sync: { staleSinceLoad } });
    return accented;
  };
  assert.equal(render(true, false), true);
  assert.equal(render(true, true), false, 'a sync conflict removes the accent');
  assert.equal(render(true, true), false, 'another edit while stale keeps it neutral');
  assert.equal(render(true, true, true), false);
  assert.equal(render(true, true), false, 'closing a confirmation while stale keeps it neutral');
  assert.equal(render(false, false), false, 'accepting latest leaves a clean draft');
  assert.equal(render(true, false), true, 'editing the accepted draft restores the accent');
  assert.equal(render(true, false, true), false);
  save.disabled = true;
  assert.equal(render(true, false), false);
  assert.doesNotMatch(shell + read('options-editor.js'), /btn-primary/);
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
