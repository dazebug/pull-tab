#!/bin/bash
# The e2e regression test: Chrome framing → relay → unix socket → app server → response round trip.
# It uses failure paths only, so no terminal is actually opened. Precondition: ./build.sh has run.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$SCRIPT_DIR/build/Pull Tab.app"
RELAY="$APP_DIR/Contents/MacOS/terminal-checkout-relay"

read_evidence_default() {
  local value
  if value=$(defaults read com.dazebug.terminal-checkout "$1" 2>/dev/null); then
    printf 'present:%s' "$value"
  else
    printf 'absent'
  fi
}

last_request_before=$(read_evidence_default lastRequestAt)
extension_version_before=$(read_evidence_default extensionVersionEvidence)

# The unix socket path has a 104-byte limit, so a short path is mandatory
export TERMINAL_CHECKOUT_SOCKET="/tmp/tc-e2e-$$.sock"

rm -f "$TERMINAL_CHECKOUT_SOCKET"
"$APP_DIR/Contents/MacOS/TerminalCheckout" --headless-server &
SERVER_PID=$!
trap 'kill $SERVER_PID 2>/dev/null || true; rm -f "$TERMINAL_CHECKOUT_SOCKET"' EXIT

for _ in $(seq 1 50); do
  [ -S "$TERMINAL_CHECKOUT_SOCKET" ] && break
  sleep 0.1
done
[ -S "$TERMINAL_CHECKOUT_SOCKET" ] || { echo "FAIL: the server socket was never created"; exit 1; }

frame() {
  python3 -c 'import struct,sys; p=sys.argv[1].encode(); sys.stdout.buffer.write(struct.pack("=I",len(p))+p)' "$1"
}
unframe() {
  python3 -c 'import struct,sys; raw=sys.stdin.buffer.read(4); n=struct.unpack("=I",raw)[0]; sys.stdout.write(sys.stdin.buffer.read(n).decode())'
}

run_case() {
  local name="$1" payload="$2" expect="$3"
  local out
  out=$(frame "$payload" | "$RELAY" | unframe)
  if echo "$out" | grep -qF "$expect"; then
    echo "PASS: $name"
  else
    echo "FAIL: $name — got: $out"
    exit 1
  fi
}

# Batch cases inspect the decoded response fields in Python and use its exit status as the verdict;
# the response text is printed only when a case fails.
assert_batch_response() {
  local kind="$1" response="$2"
  BATCH_RESPONSE="$response" python3 - "$kind" <<'PY'
import json
import os
import sys

kind = sys.argv[1]

try:
    response = json.loads(os.environ["BATCH_RESPONSE"])
except (KeyError, json.JSONDecodeError) as error:
    print(f"invalid JSON response: {error}", file=sys.stderr)
    raise SystemExit(1)


def fail(message):
    print(message, file=sys.stderr)
    raise SystemExit(1)


if response.get("success") is not False:
    fail(f"expected success=false, got {response!r}")

expected_errors = {
    "cap": "items must contain at most 25 item(s)",
    "empty": "items must not be empty",
    "ambiguous": "ambiguous batch request: items cannot be combined with command_template",
}
terminal = response.get("terminal_name")
if terminal not in {"iTerm2", "WezTerm", "Warp", "cmux", "cmux NIGHTLY", "Rex"}:
    fail(f"missing selected terminal: {response!r}")
if response.get("command_not_sent") is not True:
    fail(f"missing non-send proof: {response!r}")
if kind in expected_errors:
    if response.get("failure_code") != "invalid_request":
        fail(f"unexpected structural failure code: {response!r}")
    if response.get("error") != expected_errors[kind]:
        fail(f"unexpected error: {response!r}")
    if "items" in response:
        fail(f"structural failure unexpectedly carried items: {response!r}")
elif kind == "content":
    expected_items = [
        {"success": False, "error": "Variable {repo} not provided",
         "failure_code": "variable_missing", "command_not_sent": True,
         "terminal_name": terminal, "variable_name": "repo"},
        {"success": False, "error": "not launched — batch rejected during validation",
         "failure_code": "batch_rejected", "command_not_sent": True, "terminal_name": terminal},
    ]
    if (response.get("error") != expected_items[0]["error"]
            or response.get("failure_code") != expected_items[0]["failure_code"]):
        fail(f"unexpected validation summary: {response!r}")
    if response.get("items") != expected_items:
        fail(f"unexpected per-item validation results: {response!r}")
else:
    fail(f"unknown batch assertion kind: {kind}")
PY
}

run_batch_case() {
  local name="$1" payload="$2" kind="$3" out=""
  if out=$(frame "$payload" | "$RELAY" | unframe) && assert_batch_response "$kind" "$out"; then
    echo "PASS: $name"
  else
    echo "FAIL: $name — got: $out"
    exit 1
  fi
}

run_case "unknown variable" \
  '{"command_template":"z {repo}","variables":{"evil":"x"},"terminal":"iterm"}' \
  'Unknown variable: {evil}'

run_case "invalid characters" \
  '{"command_template":"z {repo}","variables":{"repo":"a;rm -rf /"}}' \
  'Invalid characters'

run_case "missing command_template" \
  '{"unrelated":1}' \
  'command_template is required'

run_case "unprovided template variable" \
  '{"command_template":"git checkout {main}","variables":{"repo":"r"}}' \
  'Variable {main} not provided'

# Checks that claude_inputs reach the app's resolver through the relay (a variable inside an input gets the same validation as one in the command)
run_case "claude_inputs unprovided variable" \
  '{"command_template":"z {repo} && claude","variables":{"repo":"r"},"claude_inputs":["fix {nope}"]}' \
  'Variable {nope} not provided'

run_case "claude_inputs must be array" \
  '{"command_template":"z {repo}","variables":{"repo":"r"},"claude_inputs":"x"}' \
  'claude_inputs must be an array'

# The issue/PR number and the owner also go into the shell as they are, so they get the same whitelist validation
run_case "issue number injection" \
  '{"command_template":"gh issue view {number}","variables":{"number":"1; rm -rf /"}}' \
  'Invalid characters'

run_case "owner injection" \
  '{"command_template":"gh api repos/{owner}/{repo}","variables":{"owner":"a`whoami`","repo":"r"}}' \
  'Invalid characters'

# {cd} (the repository entry clause) is a shell fragment the app assembles from its base directory
# setting. A value the extension sends under that same name is rejected, not merged — allowing the
# merge would let the extension run an arbitrary shell fragment. The verdict is the same whatever
# the app's base directory holds, so this case does not depend on machine state.
run_case "app-provided variable cannot come from the extension" \
  '{"command_template":"{cd}","variables":{"cd":"rm -rf /"}}' \
  'Unknown variable: {cd}'

# These batch validation failures all reject before the run closure, so they do not open a terminal.
run_batch_case "batch cap exceeds twenty-five items" \
  '{"command":"echo cap","items":[{"variables":{"repo":"r1"}},{"variables":{"repo":"r2"}},{"variables":{"repo":"r3"}},{"variables":{"repo":"r4"}},{"variables":{"repo":"r5"}},{"variables":{"repo":"r6"}},{"variables":{"repo":"r7"}},{"variables":{"repo":"r8"}},{"variables":{"repo":"r9"}},{"variables":{"repo":"r10"}},{"variables":{"repo":"r11"}},{"variables":{"repo":"r12"}},{"variables":{"repo":"r13"}},{"variables":{"repo":"r14"}},{"variables":{"repo":"r15"}},{"variables":{"repo":"r16"}},{"variables":{"repo":"r17"}},{"variables":{"repo":"r18"}},{"variables":{"repo":"r19"}},{"variables":{"repo":"r20"}},{"variables":{"repo":"r21"}},{"variables":{"repo":"r22"}},{"variables":{"repo":"r23"}},{"variables":{"repo":"r24"}},{"variables":{"repo":"r25"}},{"variables":{"repo":"r26"}}]}' \
  cap

run_batch_case "batch items cannot be empty" \
  '{"command":"echo empty","items":[]}' \
  empty

run_batch_case "batch shape cannot be ambiguous" \
  '{"command":"echo ambiguous","command_template":"echo legacy","items":[{"variables":{}}]}' \
  ambiguous

run_batch_case "batch content validation launches no items" \
  '{"command":"echo {repo}","items":[{"variables":{}},{"variables":{"repo":"good"}}]}' \
  content

out=$(frame '{"action":"open_settings","failure_code":"repo_directory_unusable"}' | "$RELAY" | unframe)
python3 - "$out" <<'PYTEST'
import json
import sys

response = json.loads(sys.argv[1])
if set(response) != {"success", "error"} or response["success"] is not False or not response["error"]:
    raise SystemExit(f"FAIL: headless settings request — got: {response!r}")
PYTEST
echo "PASS: headless settings request"
# Exercise hello too before comparing the installed app’s request evidence.
out=$(frame '{"action":"hello","extension_version":"2.0.0 (1a2b3c4d)"}' | "$RELAY" | unframe)
python3 -c 'import json, sys; assert json.loads(sys.argv[1]) == {"success": True}' "$out"

python3 - "$TERMINAL_CHECKOUT_SOCKET" <<'PYTEST'
from contextlib import contextmanager
import json
import socket
import struct
import sys
import time

path = sys.argv[1]
payload = b'{"action":"open_settings","failure_code":"repo_directory_unusable"}'
request = struct.pack("=I", len(payload)) + payload

@contextmanager
def connect():
    deadline = time.monotonic() + 5
    while True:
        with socket.socket(socket.AF_UNIX) as sock:
            sock.settimeout(max(0.001, deadline - time.monotonic()))
            try:
                sock.connect(path)
            except ConnectionRefusedError:
                # A full accept queue also returns ECONNREFUSED on macOS, so persistent refusal fails at the deadline.
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise
                time.sleep(min(0.002, remaining))
                continue
            sock.settimeout(5)
            yield sock
            return

for _ in range(200):
    with connect() as sock:
        sock.shutdown(socket.SHUT_RD)
        sock.sendall(request)

with connect() as sock:
    sock.sendall(request)
    with sock.makefile("rb") as reply:
        length, = struct.unpack("=I", reply.read(4))
        response = json.loads(reply.read(length))
    assert response == {"success": False, "error": "Settings window is unavailable"}, response
PYTEST
echo "PASS: abandoned replies leave the server available"

python3 - "$SERVER_PID" "$TERMINAL_CHECKOUT_SOCKET" <<'PYTEST'
import os
import signal
import sys
import time

os.kill(int(sys.argv[1]), signal.SIGTERM)
deadline = time.monotonic() + 5
while os.path.exists(sys.argv[2]) and time.monotonic() < deadline:
    time.sleep(0.02)
assert not os.path.exists(sys.argv[2]), "idle shutdown left the socket behind"
PYTEST
wait "$SERVER_PID"
trap 'rm -f "$TERMINAL_CHECKOUT_SOCKET"' EXIT
echo "PASS: idle SIGTERM exits cleanly"

python3 - "$APP_DIR/Contents/MacOS/TerminalCheckout" <<'PYTEST'
import json
import os
import select
import signal
import socket
import struct
import subprocess
import sys
import time

path = os.environ["TERMINAL_CHECKOUT_SOCKET"]

def line(server, expected):
    assert select.select([server.stdout], [], [], 5)[0], f"timed out waiting for {expected}"
    assert server.stdout.readline().startswith(expected)

def connect(request):
    sock = socket.socket(socket.AF_UNIX)
    sock.settimeout(5)
    sock.connect(path)
    payload = json.dumps(request).encode()
    sock.sendall(struct.pack("=I", len(payload)) + payload)
    return sock

def reply(sock):
    with sock.makefile("rb") as stream:
        length, = struct.unpack("=I", stream.read(4))
        return json.loads(stream.read(length))

settings = {"action": "open_settings", "failure_code": "repo_directory_unusable"}
with subprocess.Popen(
    [sys.argv[1], "--headless-server", "--hold-first-request"],
    stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0,
) as server:
    try:
        line(server, b"listening ")
        with connect({"command_template": "git checkout {main}", "variables": {"repo": "r"}}) as first:
            line(server, b"request admitted")
            server.send_signal(signal.SIGTERM)
            deadline = time.monotonic() + 5
            while True:
                with connect(settings) as second:
                    rejection = reply(second)
                assert set(rejection) == {"success", "error"} and rejection["success"] is False
                if rejection["error"] != "Settings window is unavailable":
                    break
                assert time.monotonic() < deadline, "shutdown never closed admission"
                time.sleep(0.02)
            for request in ({"command": "echo never"}, {"items": [], "command": "echo never"}):
                with connect(request) as second:
                    rejection = reply(second)
                assert rejection["success"] is False
                assert rejection["failure_code"] == "app_shutting_down"
                assert rejection["command_not_sent"] is True
                assert rejection["terminal_name"]
            server.send_signal(signal.SIGTERM)
            server.stdin.write(b"release\n")
            response = reply(first)
            assert response["failure_code"] == "variable_missing", response
        assert server.wait(timeout=5) == 0
        assert not os.path.exists(path)
    finally:
        if server.poll() is None:
            server.kill()
        server.wait()
PYTEST
echo "PASS: busy SIGTERM drains the reply and rejects new requests"
if [[ "$(read_evidence_default lastRequestAt)" != "$last_request_before" ||
      "$(read_evidence_default extensionVersionEvidence)" != "$extension_version_before" ]]; then
  echo "FAIL: headless server changed the installed app's request evidence" >&2
  exit 1
fi
echo "PASS: headless server preserves installed app request evidence"
echo "e2e: all 18 cases passed"
