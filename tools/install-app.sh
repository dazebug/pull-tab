# Sourced by install.sh after the build. Tests source it with their own paths and process hooks.

# TCC keys its rows by the code's designated requirement, and for an ad-hoc signed bundle that
# requirement *is* the code hash (`codesign -d --requirements -` prints `cdhash H"..."`). So a
# build whose code changed has a new identity, and an Accessibility grant given to the old one
# becomes a dead row: System Settings still lists the app with its switch on, turning it off and
# on again does not revive it, and only a reset followed by a fresh grant does (observed
# 2026-08-21). Empty output means the hash could not be read — the caller treats that as unknown
# and leaves the permission alone rather than guessing.
cdhash_of() {
    codesign -d --verbose=4 "$1" 2>&1 | awk -F= '/^CDHash=/{print $2}' || true
}

find_running_apps() {
    pgrep -u "$UID" -x TerminalCheckout
}

open_app() {
    open "$@"
}

wait_for_app_exit() {
    local limit="${INSTALL_WAIT_SECONDS:-300}" running pid status
    local started="$SECONDS" elapsed signalled=" " announced=false
    while :; do
        status=0
        running="$(find_running_apps)" || status=$?
        case "$status" in
            0|1) ;;
            *) echo "Could not check for running Pull Tab processes." >&2; return 1 ;;
        esac
        [ -n "$running" ] || return 0
        elapsed=$((SECONDS - started))
        if [ "$elapsed" -ge 1 ] && ! "$announced"; then
            echo "Waiting up to $limit seconds for Pull Tab to finish its work and exit ($1)."
            announced=true
        fi
        [ "$elapsed" -lt "$limit" ] || return 1
        while IFS= read -r pid; do
            case "$signalled" in
                *" $pid "*) ;;
                *)
                    kill -TERM "$pid" 2>/dev/null || continue
                    signalled="$signalled$pid "
                    ;;
            esac
        done <<< "$running"
        sleep 0.1
    done
}

swap_app_bundle() {
    local STAGING="$1" PREVIOUS="$2" FORMER_APP_PATH="$3"
    # Two same-directory renames keep the install path vacant only during the swap.
    if [ -d "$INSTALL_DIR/$APP_NAME" ]; then
        mv "$INSTALL_DIR/$APP_NAME" "$PREVIOUS" || return 1
    fi
    if ! mv "$STAGING" "$INSTALL_DIR/$APP_NAME"; then
        if [ -d "$PREVIOUS" ]; then
            if mv "$PREVIOUS" "$INSTALL_DIR/$APP_NAME"; then
                rm -rf "$STAGING"
                echo "Install failed while swapping the new app in; the previous one is back in place." >&2
            else
                echo "Install failed while swapping the new app in, and the previous app could not be" >&2
                echo "restored. The new build is at $STAGING and the old one at $PREVIOUS." >&2
            fi
        else
            echo "Install failed while swapping the new app in. The new build is at $STAGING." >&2
            if [ -d "$FORMER_APP_PATH" ]; then
                echo "The former app is still at $FORMER_APP_PATH." >&2
            fi
        fi
        return 1
    fi
}

finish_app_install() {
    local FORMER_APP_PATH="$1" PREVIOUS_CDHASH="$2"
    local NEW_CDHASH MANIFEST_PATH RELAY_PATH REGISTERED_RELAY
    "$LSREGISTER" -f "$INSTALL_DIR/$APP_NAME" 2>/dev/null || true
    echo "[3/3] Installed: $INSTALL_DIR/$APP_NAME"

    # Clear the dead Accessibility row, but only when the identity actually changed: resetting a
    # grant that still matches would make the user re-approve for nothing. A first install has no row
    # to clear, and an unreadable hash on either side means we do not know, so we do not touch it.
    NEW_CDHASH="$(cdhash_of "$INSTALL_DIR/$APP_NAME")"
    if [ -n "$PREVIOUS_CDHASH" ] && [ -n "$NEW_CDHASH" ] && [ "$PREVIOUS_CDHASH" != "$NEW_CDHASH" ]; then
        if tccutil reset Accessibility "$BUNDLE_ID" >/dev/null 2>&1; then
            echo "      The app's code signature changed, so its Accessibility permission was reset."
            echo "      Only Warp claude input uses it — follow the shared Warp Accessibility problem if you need it again."
        else
            # Keep the script non-interactive: never prompt or escalate, just say what to run.
            echo "      Note: the app's code signature changed, so a previously granted Accessibility"
            echo "      permission is now a dead entry that toggling in System Settings will not revive."
            echo "      If Warp claude input stops working, run this once and grant it again:"
            echo "        tccutil reset Accessibility $BUNDLE_ID"
        fi
    fi

    # Keep the former bundle until the permission check finishes so an interrupted install
    # can read its cdhash and repeat the comparison on the next run.
    if [ -d "$FORMER_APP_PATH" ]; then
        # Keep Chrome's buttons working if launch fails: Chrome starts the relay by this absolute
        # path, and the app only corrects the path when it starts.
        MANIFEST_PATH="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.dazebug.terminal_checkout.json"
        RELAY_PATH="Contents/MacOS/terminal-checkout-relay"
        if [ -f "$MANIFEST_PATH" ] &&
            REGISTERED_RELAY="$(plutil -extract path raw -o - "$MANIFEST_PATH" 2>/dev/null)" &&
            [ "$REGISTERED_RELAY" = "$FORMER_APP_PATH/$RELAY_PATH" ]; then
            plutil -replace path -string "$INSTALL_DIR/$APP_NAME/$RELAY_PATH" "$MANIFEST_PATH" || true
        fi
        "$LSREGISTER" -u "$FORMER_APP_PATH" 2>/dev/null || true
        if rm -rf "$FORMER_APP_PATH"; then
            echo "      Removed the former app at $FORMER_APP_PATH. Your settings were kept."
            echo "      If the app opened at login before, check [Open Pull Tab at login] in the Slack pane: macOS may not carry that setting over."
        else
            echo "      Could not remove the former app at $FORMER_APP_PATH. Delete it yourself: it shares this app's bundle ID, so macOS may open it instead." >&2
        fi
    fi
}

setup_folder_candidate() (
    local checkout parent physical_home child count=0
    checkout=$(cd -P -- "$1" >/dev/null 2>&1 && pwd -P && printf .) || return 1
    checkout=${checkout%$'\n.'}
    parent=${checkout%/*}
    [ -n "$parent" ] && [[ "$parent" != *$'\n'* ]] || return 1
    physical_home=$(cd -P -- "${HOME:-/}" >/dev/null 2>&1 && pwd -P && printf .) || return 1
    physical_home=${physical_home%$'\n.'}
    [ "$parent" != "$physical_home" ] || return 1
    [ "$(git -C "$parent" rev-parse --is-inside-work-tree 2>/dev/null || true)" != true ] || return 1

    shopt -s nullglob dotglob
    for child in "$parent"/*; do
        if [ -d "$child" ] && [ -r "$child" ] && [ -x "$child" ] && [ -d "$child/.git" ]; then
            count=$((count + 1))
        fi
    done
    [ "$count" -ge 2 ] || return 1
    printf '%s\n%s\n' "$count" "$parent"
)

launch_installed_app() {
    local attempt proposal
    local arguments=("$INSTALL_DIR/$APP_NAME")
    if proposal=$(setup_folder_candidate "$SCRIPT_DIR"); then
        arguments+=(--args -setupFolderCandidate "${proposal#*$'\n'}" -setupFolderRepositoryCount "${proposal%%$'\n'*}")
    fi
    for attempt in 1 2 3; do
        if open_app "${arguments[@]}" >/dev/null 2>&1; then return 0; fi
        if [ "$attempt" -lt 3 ]; then sleep 0.2; fi
    done
    echo "Installation complete. Open Pull Tab manually from $INSTALL_DIR." >&2
}

install_app() {
    local lock="$INSTALL_DIR/.$APP_NAME.lock" owner="" status=0
    mkdir -p "$INSTALL_DIR" || return 1
    # macOS 13 ships shlock but lacks lockf, even though shlock's manual recommends lockf.
    if ! shlock -f "$lock" -p "$$"; then
        if [ -f "$lock" ]; then
            read -r owner < "$lock" || true
            echo "Another installation (process $owner) is running. Nothing was changed." >&2
            echo "Run ./install.sh again after it finishes. If no installation is running, delete $lock first." >&2
        fi
        return 1
    fi
    install_app_locked || status=$?
    rm -f "$lock" || return 1
    return "$status"
}

install_app_locked() {
    local STAGING="$INSTALL_DIR/.$APP_NAME.staging"
    local PREVIOUS="$INSTALL_DIR/.$APP_NAME.previous"
    local FORMER_APP_PATH="$INSTALL_DIR/$FORMER_APP_NAME"
    local PREVIOUS_CDHASH
    if [ ! -e "$INSTALL_DIR/$APP_NAME" ] && [ -d "$PREVIOUS" ]; then
        mv "$PREVIOUS" "$INSTALL_DIR/$APP_NAME" || return 1
    fi
    rm -rf "$STAGING" || return 1
    if ! ditto "$SCRIPT_DIR/app/build/$APP_NAME" "$STAGING"; then
        rm -rf "$STAGING"
        return 1
    fi
    if ! wait_for_app_exit "before replacing the app"; then
        rm -rf "$STAGING"
        echo "Pull Tab is still working. The installed app was not changed." >&2
        echo "Pull Tab is rejecting new requests and will exit when its work finishes." >&2
        echo "Then run ./install.sh again. If it seems stuck, run pkill -KILL -x TerminalCheckout and then run ./install.sh again." >&2
        return 1
    fi
    PREVIOUS_CDHASH=""
    # Compare with the former bundle if it is still here: an earlier upgrade may have stopped
    # before the permission check, and the bundle under the new name is then already the new build.
    if [ -d "$FORMER_APP_PATH" ]; then
        PREVIOUS_CDHASH="$(cdhash_of "$FORMER_APP_PATH")"
    fi
    if [ -z "$PREVIOUS_CDHASH" ] && [ -d "$INSTALL_DIR/$APP_NAME" ]; then
        PREVIOUS_CDHASH="$(cdhash_of "$INSTALL_DIR/$APP_NAME")"
    fi
    rm -rf "$PREVIOUS" || return 1
    swap_app_bundle "$STAGING" "$PREVIOUS" "$FORMER_APP_PATH" || return 1
    finish_app_install "$FORMER_APP_PATH" "$PREVIOUS_CDHASH"
    if ! wait_for_app_exit "before opening the updated app"; then
        echo "The new version is already installed, but the app that opened during installation is still working." >&2
        echo "Open Pull Tab manually after that app exits." >&2
        return 1
    fi
    # LaunchServices can still deliver a pending open after the final process check.
    rm -rf "$PREVIOUS" || return 1
    echo ""
    echo "=== Installation complete! Launching the app ==="
    echo ""
    echo "The app's General pane includes a first-install checklist; Native Host registration is automatic and checked whenever the app starts:"
    echo "  Step 1: [Install in Chrome] → follow the checklist's four steps in chrome://extensions"
    echo "  Step 2: On a GitHub pull-request page, press a Pull Tab button that runs a command to confirm the extension reached the app. The orange can only opens the button editor."
    echo "  Step 3: Choose a terminal in General, open Help if needed, then verify it with [Open test tab] or [Open test workspace]"
    echo "  Step 4: Set Repository folder in the GitHub pane or configure Slack in the Slack pane if you use those workflows"
    echo ""
    launch_installed_app
}
