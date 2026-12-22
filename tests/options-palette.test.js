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
  const github = /--gh-(?:canvas|inset|subtle|border|muted-border|fg|muted|accent|button|button-hover|button-border|green|green-hover|green-fg|danger|window-bar|address|topbar|dim|led-red|led-yellow|led-green|avatar|white|open-tab|closed):\s*#[\da-fA-F]+;/g;
  const styles = [html.match(/<style>([\s\S]*?)<\/style>/)[1].replace(root[0], ''), ...css];
  styles[3] = styles[3].replace(github, '');
  assert.deepEqual(styles.flatMap(style => style.match(/#[\da-fA-F]{3,8}\b/g) || []), []);
  assert.doesNotMatch(css[1], /border-left(?:-color)?:/);
});

test('status renderer draws distinct filled glyphs with cutouts and leaves information unmarked', () => {
  const context = vm.createContext({ window: {} });
  vm.runInContext(read('defaults.js'), context, { filename: 'defaults.js' });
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
  const render = (hasChangesToWrite, confirmationOpen = false) => {
    update(save, confirmationOpen, { save: { hasChangesToWrite } });
    return accented;
  };
  assert.equal(render(false), false);
  assert.equal(render(true), true);
  assert.equal(render(true, true), false);
  save.disabled = true;
  assert.equal(render(true), false);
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

test('hovering an unselected page card does not give it the selected outline', () => {
  const hover = '.replica-page-card:hover { background: var(--panel); }';
  const selected = '.replica-page-card[aria-current="page"] { border-color: var(--outline); background: var(--selected); }';
  assert.ok(css[2].includes(hover));
  assert.ok(css[2].indexOf(selected) > css[2].indexOf(hover));
});

function checkDropTargetRing(selector) {
  const declarations = css[2].matchAll(/([^{}]+)\{([^{}]*)\}/g);
  const rule = [...declarations].find(([, selectors]) => selectors.trim() === selector);
  assert.ok(rule, selector);
  const shadow = rule[2].match(/box-shadow:\s*([^;]+)/);
  assert.ok(shadow, 'drop target has a ring');
  const layers = shadow[1].split(',').map(layer => layer.trim());
  for (const layer of layers) assert.doesNotMatch(layer, /\binset\b/);

  const [separator, ring] = layers.slice(-2).map(layer => {
    const match = layer.match(/^0\s+0\s+0\s+(\d+)px\s+var\((--[\w-]+)\)$/);
    assert.ok(match, layer);
    return { spread: Number(match[1]), token: match[2] };
  });
  assert.ok(separator.spread > 0 && ring.spread > separator.spread);
  assert.equal(separator.token, '--gh-canvas');
  function luminance(token) {
    const colors = root[1] + css[2].match(/:root\s*\{([^}]+)\}/)[1];
    const hex = colors.match(new RegExp(`(?:^|\\s)${token}:\\s*#([0-9a-f]{6});`, 'i'));
    assert.ok(hex, token);
    return hex[1].match(/../g).reduce((sum, byte, index) => {
      const value = parseInt(byte, 16) / 255;
      const linear = value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4;
      return sum + linear * [0.2126, 0.7152, 0.0722][index];
    }, 0);
  }
  for (const background of [separator.token, '--gh-button', '--gh-button-hover']) {
    const [light, dark] = [luminance(ring.token), luminance(background)].sort((a, b) => b - a);
    assert.ok((light + 0.05) / (dark + 0.05) >= 3, `ring contrasts with ${background}`);
  }
}

for (const selector of ['.replica-edit-button.is-drop-target', '.replica-edit-button.is-editing.is-drop-target']) {
  test(`${selector} has an outer ring separated by the page background`, () => checkDropTargetRing(selector));
}
