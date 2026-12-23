#!/bin/bash
set -euo pipefail

# Builds Pull Tab.app, installs it into ~/Applications, and launches it.
# Native Host registration, extension installation, and terminal permissions are all
# handled from inside the app once it is running.
# No sudo required, idempotent, fully non-interactive.

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="Pull Tab.app"
# The former bundle shares our bundle ID, so both must not remain installed.
FORMER_APP_NAME="Terminal Checkout.app"
BUNDLE_ID="com.dazebug.terminal-checkout"
INSTALL_DIR="$HOME/Applications"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister"

echo "=== Installing Pull Tab ==="
echo ""

# [1/3] Dependency preflight check
MISSING=()
command -v swift >/dev/null 2>&1 || MISSING+=("Swift toolchain (Xcode or Command Line Tools)")
[ -d "/Applications/Google Chrome.app" ] || MISSING+=("Google Chrome (/Applications/Google Chrome.app)")

DETECTED_TERMINALS=()
[ -d "/Applications/iTerm.app" ] && DETECTED_TERMINALS+=("iTerm2")
[ -d "/Applications/WezTerm.app" ] && DETECTED_TERMINALS+=("WezTerm")
# For Warp, look in the same two locations as the app's findWarpAppBundle() — if the two
# detection rules diverge, the install passes but the app reports it as "not installed", or vice versa
{ [ -d "/Applications/Warp.app" ] || [ -d "$HOME/Applications/Warp.app" ]; } && DETECTED_TERMINALS+=("Warp")

# Keep this candidate order in lockstep with Core's findCmuxCLI() — if the two detection rules
# diverge, the install passes but the app reports cmux as "not installed", or vice versa.
find_cmux_cli() {
    local candidate path_entry
    local -a candidates=(
        "/Applications/cmux.app/Contents/Resources/bin/cmux"
        "$HOME/Applications/cmux.app/Contents/Resources/bin/cmux"
        "/opt/homebrew/bin/cmux"
        "/usr/local/bin/cmux"
    )
    local -a path_entries=()
    IFS=: read -r -a path_entries <<< "${PATH:-}"
    for path_entry in "${path_entries[@]}"; do
        [ -n "$path_entry" ] && candidates+=("$path_entry/cmux")
    done
    for candidate in "${candidates[@]}"; do
        if [ -f "$candidate" ] && [ -x "$candidate" ]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

CMUX_CLI="$(find_cmux_cli || true)"
[ -n "$CMUX_CLI" ] && DETECTED_TERMINALS+=("cmux")
# NIGHTLY has its own bundle and channel, so do not fall back to a stable CLI or PATH entry here.
find_cmux_nightly_cli() {
    local candidate
    local -a candidates=(
        "/Applications/cmux NIGHTLY.app/Contents/Resources/bin/cmux"
        "$HOME/Applications/cmux NIGHTLY.app/Contents/Resources/bin/cmux"
    )
    for candidate in "${candidates[@]}"; do
        if [ -f "$candidate" ] && [ -x "$candidate" ]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

CMUX_NIGHTLY_CLI="$(find_cmux_nightly_cli || true)"
[ -n "$CMUX_NIGHTLY_CLI" ] && DETECTED_TERMINALS+=("cmux NIGHTLY")

# Keep this fixed candidate order in lockstep with Core's Rex CLI discovery — the app also
# checks the bundle found by LaunchServices.
find_rex_cli() {
    local candidate
    local -a candidates=(
        "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"
        "$HOME/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"
        "$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"
    )
    for candidate in "${candidates[@]}"; do
        if [ -f "$candidate" ] && [ -x "$candidate" ]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}

REX_CLI="$(find_rex_cli || true)"
[ -n "$REX_CLI" ] && DETECTED_TERMINALS+=("Rex")
if [ ${#DETECTED_TERMINALS[@]} -eq 0 ]; then
    MISSING+=("at least one of iTerm2, WezTerm, Warp, cmux, cmux NIGHTLY, or Rex")
fi

if [ ${#MISSING[@]} -gt 0 ]; then
    echo "[1/3] Dependency preflight check — missing dependencies ✗"
    for dep in "${MISSING[@]}"; do
        echo "      - $dep"
    done
    exit 1
fi
echo "[1/3] Dependency preflight check ✓"
echo "      Detected terminals: ${DETECTED_TERMINALS[*]}"
if ! command -v zoxide >/dev/null 2>&1; then
    echo "      Note: zoxide not found. Commands jump to your repository with zoxide first (z.sh doesn't count) —"
    echo "            either install it (brew install zoxide), or set a repository base folder in the GitHub pane,"
    echo "            which is used whenever the jump fails and clones the repository when it isn't there yet"
fi

# [2/3] Build the app
echo "[2/3] Building the app..."
"$SCRIPT_DIR/app/build.sh"

# [3/3] Install & launch
source "$SCRIPT_DIR/tools/install-app.sh"
install_app
