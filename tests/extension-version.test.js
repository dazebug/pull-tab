const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');

const root = path.resolve(__dirname, '..');
const sourceManifest = path.join(root, 'extension/manifest.json');

test('only the bundled manifest receives a fingerprint of the sorted extension files', () => {
  const fixture = fs.mkdtempSync(path.join(os.tmpdir(), 'pull-tab-version-'));
  try {
    const manifest = fs.readFileSync(sourceManifest, 'utf8');
    const { version } = JSON.parse(manifest);
    assert.equal(Object.hasOwn(JSON.parse(manifest), 'version_name'), false);
    fs.writeFileSync(path.join(fixture, 'manifest.json'), manifest);
    fs.writeFileSync(path.join(fixture, 'a.js'), 'before');
    const bash = (command, ...args) => execFileSync('/bin/bash', [
      '-c', `source app/extension-version.sh; ${command}`, 'fixture', ...args,
    ], { cwd: root, encoding: 'utf8' });
    const fingerprint = () => bash('extension_version_name "$1"', fixture).trim();
    const hash = bytes => createHash('sha256').update(bytes).digest('hex');
    const lines = `${hash('before')}  ./a.js\n${hash(manifest)}  ./manifest.json\n`;
    const expected = `${version} (${hash(lines).slice(0, 8)})`;
    assert.equal(fingerprint(), expected);
    fs.writeFileSync(path.join(fixture, '.DS_Store'), 'ignored');
    assert.equal(fingerprint(), expected);
    const stamped = bash('extension_manifest_with_version "$1" "$2"', path.join(fixture, 'manifest.json'), expected);
    assert.equal(JSON.parse(stamped).version_name, expected);
    assert.equal(stamped.replace(/^  "version_name": .*\n/m, ''), manifest);
    fs.writeFileSync(path.join(fixture, 'a.js'), 'after');
    assert.notEqual(fingerprint(), expected);
  } finally {
    fs.rmSync(fixture, { recursive: true, force: true });
  }
});
