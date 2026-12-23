const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { test } = require('node:test');

const root = path.resolve(__dirname, '..');
const readmes = [
  { file: 'README.md', appLocale: 'en', extensionLocale: 'en' },
  { file: 'README.ko.md', appLocale: 'ko', extensionLocale: 'ko' },
  { file: 'README.ja.md', appLocale: 'ja', extensionLocale: 'ja' },
  { file: 'README.zh-Hant.md', appLocale: 'zh-Hant', extensionLocale: 'zh_TW' },
];

function appCatalogue(locale) {
  const file = path.join(root, 'app/Sources/App/Resources', `${locale}.lproj/Localizable.strings`);
  const result = spawnSync('plutil', ['-convert', 'json', '-o', '-', file], { encoding: 'utf8' });
  assert.equal(result.status, 0, `could not read app catalogue ${file}: ${result.stderr}`);
  return JSON.parse(result.stdout);
}

function appCatalogueValues(locale) {
  return Object.values(appCatalogue(locale));
}

function extensionCatalogueValues(locale) {
  const file = path.join(root, 'extension/_locales', locale, 'messages.json');
  return Object.values(JSON.parse(fs.readFileSync(file, 'utf8'))).map(entry => entry.message);
}

function labelsOutsideCodeBlocks(markdown) {
  const labels = [];
  let fence = null;

  for (const [index, line] of markdown.split(/\r?\n/).entries()) {
    const marker = line.match(/^ {0,3}(`{3,}|~{3,})/);
    if (marker) {
      const current = marker[1];
      if (fence === null) fence = current;
      else if (current[0] === fence[0] && current.length >= fence.length) fence = null;
      continue;
    }
    if (fence !== null) continue;

    for (const match of line.matchAll(/\[([^\]\r\n]+)\](?![([]|:)/g)) {
      if (match[1].startsWith('"')) continue;
      labels.push({ label: match[1], line: index + 1 });
    }
  }
  return labels;
}

test('bracketed README labels are catalogue values for their language', () => {
  const englishValues = new Set([
    ...appCatalogueValues('en'),
    ...extensionCatalogueValues('en'),
  ]);
  const failures = [];

  for (const { file, appLocale, extensionLocale } of readmes) {
    const accepted = new Set([
      ...appCatalogueValues(appLocale),
      ...extensionCatalogueValues(extensionLocale),
      ...englishValues,
    ]);
    const markdown = fs.readFileSync(path.join(root, file), 'utf8');
    for (const { label, line } of labelsOutsideCodeBlocks(markdown)) {
      if (!accepted.has(label)) failures.push(`${file}:${line} [${label}]`);
    }
  }

  assert.deepEqual(failures, [], `README labels missing from the catalogues:\n${failures.join('\n')}`);
});

test('Rex recovery distinguishes the problem-block action from the Help recheck', () => {
  const recoverySteps = [
    ['README.md', 'select [Open Rex] in the problem block at the top of the settings window', 'in Help, select [Check Rex status again]'],
    ['README.ko.md', '설정 창 위쪽 문제 블록의 [Rex 열기]', '도움말에서 [Rex 상태 다시 확인]'],
    ['README.ja.md', '設定ウィンドウ上部の問題ブロックで [Rex を開く]', 'ヘルプで [Rex の状態を再確認]'],
    ['README.zh-Hant.md', '在設定視窗上方的問題區塊按下[開啟 Rex]', '在說明中選擇[重新檢查 Rex 狀態]'],
  ];
  for (const [file, openAction, recheckAction] of recoverySteps) {
    const markdown = fs.readFileSync(path.join(root, file), 'utf8');
    assert.ok(markdown.split('\n').some(line => {
      const open = line.indexOf(openAction);
      return open !== -1 && line.indexOf(recheckAction, open + openAction.length) !== -1;
    }), file);
  }
});

test('the preset instructions name the Add action and both tables use the option tabs', () => {
  for (const { file, extensionLocale } of readmes) {
    const markdown = fs.readFileSync(path.join(root, file), 'utf8');
    const messages = JSON.parse(fs.readFileSync(path.join(root, 'extension/_locales', extensionLocale, 'messages.json'), 'utf8'));
    const line = markdown.split('\n').find(line => line.includes(`[${messages.ext_d_editor_addBlank.message}]`));
    assert.ok(line?.includes(`[${messages.ext_d_editor_add.message}]`), file);
    const tabs = new Set(['pr', 'prList', 'issue', 'issueList', 'repo'].map(kind => messages[`ext_d_replica_page_${kind}`].message));
    const tables = markdown.slice(markdown.indexOf('<a name="pr-pages">'), markdown.indexOf('</details>', markdown.indexOf('<a name="pr-pages">')));
    const rows = [...tables.matchAll(/^\| ([^|]+) \|/gm)].map(match => match[1]).slice(1);
    assert.equal(rows.filter(name => tabs.has(name)).length, 18, file);
  }
});

// Chrome 159 locale.pak, checked on 2026-12-23.
const chromeInstallationLabels = {
  en: ['Developer mode', 'Load unpacked', 'Select'],
  ko: ['개발자 모드', '압축해제된 확장 프로그램 로드', '선택'],
  ja: ['デベロッパー モード', 'パッケージ化されていない拡張機能を読み込む', '選択'],
  'zh-Hans': ['开发者模式', '加载未打包的扩展程序', '选择'],
  'zh-Hant': ['開發人員模式', '載入未封裝項目', '選取'],
};

test('installation instructions use Chrome’s localized button names', () => {
  const failures = [];
  for (const [locale, [mode, load, select]] of Object.entries(chromeInstallationLabels)) {
    const messages = appCatalogue(locale);
    for (const [step, label] of Object.entries({
      developerMode: mode, keepMode: mode, loadUnpacked: load, filePicker: select,
    })) {
      if (!messages[`app.setup.install.chrome.step.${step}`]?.includes(label)) {
        failures.push(`${locale} app step ${step}: expected ${label}`);
      }
    }
  }
  for (const { file, appLocale } of readmes) {
    const markdown = fs.readFileSync(path.join(root, file), 'utf8');
    const setup = markdown.split('<a name="3-finish-in-the-setup-window"></a>')[1];
    const step = setup?.split(/\n#{2,3} /, 1)[0].split('\n').find(line =>
      /^\d+\. /.test(line) && line.includes('`chrome://extensions`') && line.includes('⇧⌘G'));
    for (const label of chromeInstallationLabels[appLocale]) {
      if (!step?.includes(label)) failures.push(`${file} installation step: expected ${label}`);
    }
  }
  assert.deepEqual(failures, [], failures.join('\n'));
});
