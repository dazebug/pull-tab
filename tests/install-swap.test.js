const { test } = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');

const helper = path.resolve(__dirname, '../tools/install-app.sh');

function install(scenario) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'install-swap-'));
  try {
    const result = spawnSync('/bin/bash', ['-c', `
set -eu -o pipefail
source "$1"
ROOT="$2"
SCENARIO="$3"
INSTALL_DIR="$ROOT/apps"
APP_NAME="Pull Tab.app"
FORMER_APP_NAME="Terminal Checkout.app"
SCRIPT_DIR="$ROOT"
INSTALL_WAIT_SECONDS=2
BUNDLE_ID=test.bundle
LSREGISTER=register
installed="$INSTALL_DIR/$APP_NAME"
previous="$INSTALL_DIR/.$APP_NAME.previous"
mkdir -p "$installed"
echo old > "$installed/marker"
pids=()
cleanup() {
    for pid in "\${pids[@]+"\${pids[@]}"}"; do kill -KILL "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; done
}
trap cleanup EXIT
trap 'exit 124' TERM
fake_app() {
    (
        trap 'if [ -e "$ROOT/block-$1" ]; then echo "$1" >> "$ROOT/signals"; else echo "$1" >> "$ROOT/signals"; sleep .25; cat "$installed/marker" >> "$ROOT/observed"; exit 0; fi' TERM
        touch "$ROOT/ready-$1"
        while :; do sleep .05; done
    ) &
    pids+=("$!")
    while [ ! -f "$ROOT/ready-$1" ]; do sleep .01; done
}
find_running_apps() {
    local i pid count=0
    for pid in "\${pids[@]+"\${pids[@]}"}"; do count=$((count+1)); done
    for ((i=0; i<count; i++)); do
        pid="\${pids[i]}"
        if [ "$SCENARIO" = new-process ] && [ "$i" -eq 1 ] && [ ! -s "$ROOT/signals" ]; then continue; fi
        if kill -0 "$pid" 2>/dev/null; then printf '%s\\n' "$pid"; fi
    done
    return 0
}
ditto() {
    [ "$SCENARIO" != recovery ] || return 1
    mkdir -p "$2"
    echo new > "$2/marker"
}
mv() {
    if [ "$SCENARIO" = rollback ] && [[ "$1" = *.staging ]]; then return 1; fi
    command mv "$@"
}
cdhash_of() { cat "$1/marker"; }
tccutil() { echo reset >> "$ROOT/events"; }
register() {
    echo register >> "$ROOT/events"
    case "$SCENARIO" in
        late-timeout) touch "$ROOT/block-late"; fake_app late ;;
        late) fake_app late ;;
    esac
}
open_app() {
    [ -z "$(find_running_apps)" ] || return 99
    echo open >> "$ROOT/events"
    case "$SCENARIO" in
        retry) [ "$(grep -c '^open$' "$ROOT/events")" -ge 3 ] ;;
    esac
}
case "$SCENARIO" in
    retry|late|late-timeout|rollback) ;;
    live-lock)
        fake_app first
        printf '%s\n' "\${pids[0]}" > "$INSTALL_DIR/.$APP_NAME.lock"
        mkdir "$INSTALL_DIR/.$APP_NAME.staging"
        echo untouched > "$INSTALL_DIR/.$APP_NAME.staging/marker"
        ;;
    stale-lock)
        /bin/bash -c 'echo "$$"' > "$INSTALL_DIR/.$APP_NAME.lock"
        # shlock leaves a lock modified in the same second as its own start alone.
        sleep 1.1
        ;;
    recovery) mv "$installed" "$previous" ;;
    timeout) touch "$ROOT/block-first"; fake_app first ;;
    delayed) fake_app first ;;
    new-process) fake_app first; fake_app second ;;
esac
install_app
`, 'fixture', helper, root, scenario], { encoding: 'utf8', timeout: 15000 });
    assert.ifError(result.error);
    const read = (name) => fs.existsSync(path.join(root, name))
      ? fs.readFileSync(path.join(root, name), 'utf8').trim() : undefined;
    return {
      ...result,
      current: read('apps/Pull Tab.app/marker'),
      previous: read('apps/.Pull Tab.app.previous/marker'),
      staged: read('apps/.Pull Tab.app.staging/marker'),
      lock: read('apps/.Pull Tab.app.lock'),
      signals: read('signals'),
      observed: read('observed'),
      events: read('events'),
    };
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
}

test('waits for the signalled app before replacing the installed bundle', () => {
  const result = install('delayed');
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.observed, 'old', result.stderr);
  assert.equal(result.current, 'new');
});

test('first timeout removes only staging and reports how to retry', () => {
  const result = install('timeout');
  assert.equal(result.status, 1);
  assert.equal(result.current, 'old');
  assert.equal(result.staged, undefined);
  assert.equal(result.lock, undefined);
  assert.equal(result.events, undefined);
  assert.match(result.stderr, /pkill -KILL -x TerminalCheckout/);
});

test('a process discovered during the wait also receives SIGTERM', () => {
  const result = install('new-process');
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.signals, 'first\nsecond');
  assert.equal(result.observed, 'old\nold');
});

test('after registration and reset a relaunched app exits before open', () => {
  const result = install('late');
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.signals, 'late');
  assert.equal(result.observed, 'new');
  assert.equal(result.events, 'register\nreset\nopen');
  assert.equal(result.previous, undefined);
});

test('second timeout retains both bundles and skips open after reset', () => {
  const result = install('late-timeout');
  assert.equal(result.status, 1);
  assert.equal(result.current, 'new');
  assert.equal(result.previous, 'old');
  assert.equal(result.events, 'register\nreset');
  assert.match(result.stderr, /already installed/);
});

test('a failed second rename restores the installed bundle', () => {
  const result = install('rollback');
  assert.equal(result.status, 1);
  assert.equal(result.current, 'old');
  assert.equal(result.previous, undefined);
  assert.equal(result.events, undefined);
});

test('a stranded previous bundle is restored even when staging fails', () => {
  const result = install('recovery');
  assert.equal(result.status, 1);
  assert.equal(result.current, 'old');
  assert.equal(result.previous, undefined);
});

test('open retries quietly until the app opens', () => {
  const retry = install('retry');
  assert.equal(retry.status, 0, retry.stderr);
  assert.equal(retry.events, 'register\nreset\nopen\nopen\nopen');
  assert.equal(retry.stderr, '');
});

test('a live installation lock prevents bundle changes, signals and launch', () => {
  const result = install('live-lock');
  assert.equal(result.status, 1, result.stderr);
  assert.equal(result.current, 'old');
  assert.equal(result.staged, 'untouched');
  assert.equal(result.signals, undefined);
  assert.equal(result.events, undefined);
  assert.match(result.lock, /^\d+$/);
  assert.ok(result.stderr.includes(`Another installation (process ${result.lock}) is running. Nothing was changed.`));
});

test('a stale installation lock is recovered and removed', () => {
  const result = install('stale-lock');
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.current, 'new');
  assert.equal(result.lock, undefined);
});
