const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const root = path.resolve(__dirname, '..');
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');

test('shipped product names agree and bundle identifiers stay stable', () => {
  const plist = read('app/Info.plist');
  const plistString = (key) => plist.match(new RegExp(`<key>${key}</key>\\s*<string>([^<]*)</string>`))?.[1];
  assert.equal(plistString('CFBundleIdentifier'), 'com.dazebug.terminal-checkout');
  assert.equal(plistString('CFBundleExecutable'), 'TerminalCheckout');

  const names = {
    CFBundleDisplayName: plistString('CFBundleDisplayName'),
    CFBundleName: plistString('CFBundleName'),
    appDisplayName: read('app/Sources/Core/Paths.swift').match(/let appDisplayName = "([^"]+)"/)?.[1],
    optionsTitle: read('extension/options.html').match(/<title>([^<]+)<\/title>/)?.[1],
  };
  for (const locale of ['en', 'ja', 'ko', 'zh_CN', 'zh_TW']) {
    names[locale] = JSON.parse(read(`extension/_locales/${locale}/messages.json`)).extName?.message;
  }
  assert.equal(read('install.sh').match(/^APP_NAME="([^"]+)"$/m)?.[1], 'Pull Tab.app');
  assert.equal(read('app/build.sh').match(/^APP="build\/([^"]+)"$/m)?.[1], 'Pull Tab.app');
  assert.deepEqual(names, Object.fromEntries(Object.keys(names).map((key) => [key, 'Pull Tab'])));
});

function* filesUnder(directory) {
  for (const entry of fs.readdirSync(path.join(root, directory), { withFileTypes: true })) {
    const file = path.posix.join(directory, entry.name);
    if (entry.isDirectory()) yield* filesUnder(file);
    if (entry.isFile()) yield file;
  }
}

test('shipped text contains the former product name only at documented exceptions', () => {
  const exceptions = [
    {
      file: 'app/Sources/Core/WarpControl.swift',
      line: 'public let warpTabConfigLegacyHeader = "# Terminal Checkout이 자동 생성합니다"',
      reason: 'Recognizes Warp Tab Config files on disk from older releases.',
    },
    {
      file: 'app/build.sh',
      line: 'rm -rf "$APP" "build/Terminal Checkout.app"',
      reason: 'Removes an old build that shares the bundle ID.',
    },
    {
      file: 'install.sh',
      line: 'FORMER_APP_NAME="Terminal Checkout.app"',
      reason: 'Finds the installed app to compare its cdhash and remove it after replacement.',
    },
    {
      file: 'uninstall.sh',
      line: 'FORMER_APP_NAME="Terminal Checkout.app"',
      reason: 'Finds old installs for removal.',
    },
    {
      file: 'uninstall.sh',
      line: '    if [ -f "$toml" ] && [ ! -L "$toml" ] && head -1 "$toml" | grep -qE \'^#!terminal-checkout/tab-config/v1$|^# Terminal Checkout이 자동 생성합니다\'; then',
      reason: 'Recognizes the legacy Warp Tab Config header.',
    },
  ];
  const files = [
    'app/Info.plist', ...filesUnder('app/Sources'), ...filesUnder('extension'),
    'install.sh', 'tools/install-app.sh', 'uninstall.sh', 'app/build.sh', 'app/verify-bundle.sh', 'app/e2e.sh',
  ];
  const matches = [];
  let scanned = 0;
  for (const file of files.sort()) {
    const bytes = fs.readFileSync(path.join(root, file));
    if (bytes.includes(0) || !Buffer.from(bytes.toString('utf8')).equals(bytes)) continue;
    scanned++;
    for (const line of bytes.toString('utf8').split(/\r?\n/)) {
      if (line.includes('Terminal Checkout')) matches.push({ file, line });
    }
  }
  assert.ok(scanned > 0, 'expected to scan shipped text files');
  assert.deepEqual(matches, exceptions.map(({ file, line }) => ({ file, line })),
    JSON.stringify(exceptions, null, 2));
});
