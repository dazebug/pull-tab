# Product name

## Pull Tab changes the display name and keeps the existing identifiers

**Type:** decision
**Status:** active
**Evidence:** confirmed
**Source:** maintainer decision, 2026-12-22
**Revisit when:** the extension moves to the Chrome Web Store or the app gains a stable signing identity (issues [#23](https://github.com/dazebug/pull-tab/issues/23) and [#33](https://github.com/dazebug/pull-tab/issues/33))

The app and the extension were called Terminal Checkout until December 2026. The maintainer wanted a name that is easy to understand and remember. Pull Tab says what the tool does, which is to pull a GitHub page into a terminal tab, and a can's pull tab gives the icon something to draw.

**Rejected alternative:** rename the identifiers as well. Keeping them lets existing installations and settings carry over:

- The bundle ID `com.dazebug.terminal-checkout` ties together app settings, macOS permission entries, and the relay's `open -b` lookup.
- Chrome loads the unpacked extension from `~/Library/Application Support/TerminalCheckout`. Moving that folder would require users to load the extension again on each machine.
- The Native Messaging host name `com.dazebug.terminal_checkout` lets the app and extension keep communicating when they update at different times.
- The manifest `key` pins the extension ID that owns the `storage.sync` settings.
- The executables `TerminalCheckout`, `terminal-checkout-relay`, and `terminal-checkout-warp-helper`, the variable `TERMINAL_CHECKOUT_SOCKET`, and the Warp Tab Config filenames and header are internal names. Keeping them preserves the names cleanup code uses to recognize files from earlier versions.

The installer stages the new bundle, then waits for the running app to finish its accepted work and exit so it can send pending replies and finish delivering Claude input. After putting the new bundle at `~/Applications/Pull Tab.app`, the installer compares its code signature with the former bundle's to decide whether to reset Accessibility, and only then unregisters `Terminal Checkout.app` from LaunchServices and deletes it. Just before that, if Chrome's manifest names the relay being deleted, it changes the path to the one in the new bundle, because the app corrects that path only when it starts, and a failed launch would leave Chrome with a path to a deleted file. A manifest that names a build somewhere else is left alone. The former bundle goes last because the comparison needs it: deleted any earlier, an interrupted install would leave nothing to compare with, and the next run would skip the reset ([signing and permissions](signing-and-permissions.md) describes what a stale permission row does). If placing the new bundle fails, the former app stays where it is. The two must not stay installed together: they share a bundle ID, the relay opens the app by that ID, and macOS decides which one answers. The build script removes the former build product for the same reason, and the uninstall script removes the app under either name. After registration and cleanup of the former name, the installer waits again for any app that started during the swap. If a queued LaunchServices request starts the app after this second check, it starts the new version because the installed path already points to the new bundle.

**Not verified:** whether macOS carries **Open Pull Tab at login** over to the renamed app. The installer does not unregister the former login item, because that would turn the setting off for certain; it prints a reminder to check the Slack pane instead.

## The toolbar and macOS app use separate icon artwork

**Type:** decision
**Status:** active
**Evidence:** confirmed
**Source:** maintainer decision, 2026-12-22
**Revisit when:** either icon needs to work at a different display size

The extension uses an orange can on its own. The macOS app puts the same can on a dark plum tile. The toolbar icons used to be cropped from the app icon, but a tile and its details are hard to tell apart at 16 px. The maintainer wanted the terminal connection to remain visible, so the design keeps the can, its pull tab, and the `>_` prompt.

The source artwork is `docs/assets/app-icon.svg` and `docs/assets/extension-icon.svg`. Render each PNG from its SVG at its own pixel size on a transparent background instead of scaling a larger PNG down; the current files were rendered with headless Chrome. `extension-icon.svg` gives the 16, 32, 48, and 128 px files in `extension/icons/`. `app-icon.svg` gives the 192 px `docs/assets/icon.png` and the ten iconset sizes that `iconutil -c icns` packs into `app/AppIcon.icns`.
