# Shortcut Guide and Finder Quick Actions

Two built-in additions for Vorssaint. Neither changes Finder's own menu items and neither writes files.

## Shortcut Guide

Settings → Keyboard Shortcuts → Shortcut guide.

- Off by default. Turn it on, then grant Accessibility; while the permission is missing the guide does not monitor input.
- Hold Command, Option, or Control (optionally with Shift) for the configured delay (default 220 ms). The non-activating sheet lists shortcuts for the front app and the focused text field.
- **Overview mode** (on by default; Settings → Keyboard Shortcuts → *Overview mode — list every combination at once*): one sheet lists every combination that has items, grouped by modifier combination, with the held combination moved to the top, tagged “Held now” and highlighted. If the held combination has no bindings, it still gets a first section with a short note instead of pointing “Held now” at nothing. Groups are ordered Command-first (⌘, ⇧⌘, ⌥⌘, ⌃⌘, …) followed by the Option/Control families, and a fixed combination index above the scroll area shows every combo with its count (the held one highlighted). The sheet scrolls with the scroll wheel while staying click-through and non-activating, so holding ⌘ to click items underneath still works. With overview off, the sheet goes back to the held combination only and shows other combinations as count chips.
- **Finding it later**: Settings has a dedicated “Shortcut guide / 快捷键速查” sidebar row under App; the Shortcuts page and the guide section carry search keywords so searching “快捷键速查”, “shortcut guide” or “hotkey” in Settings search or the Command Bar lands on the section (anchor `.shortcutGuide`). The settings page also prints the path in its caption.
- Every menu command that carries a shortcut is read, including commands the app currently marks as disabled (e.g. Copy with nothing selected). Disabled ones are shown dimmed with an “Unavailable” badge and sorted after the enabled ones, so a context-dependent command never disappears from the cheat sheet. The Apple menu is included.
- macOS window-tiling commands are read as well: their private Fn modifier bit becomes a separate “fn” keycap, so `fn⌃←` stays distinct from the plain `⌃←` space switch. Fn combined with Command is skipped because it has no public meaning.
- Offline rules are layered and labelled by source: macOS system shortcuts and AppKit conventions (`General`), text-field/Emacs bindings (`General`, text fields only), and per-app common shortcuts (`App`) for Finder, Chromium-family browsers/Safari/Edge/Brave/Opera/Vivaldi/Arc, and common terminals (Terminal, iTerm2, Warp, kitty, Ghostty). A live menu item always wins over an offline rule on the same chord.
- When the sheet has room, it lists the other modifier combinations and their counts so the rest of the app's shortcuts are discoverable without guessing; empty combinations show the same counts as chips.
- Light taps and key combinations never trigger it. Any non-modifier key or releasing all triggers hides it; events are never swallowed and the original shortcut still runs.
- The sheet reads only focused-control roles, never text values, and stays hidden for secure input. The same App's menu is cached per bundle ID, app version and language; prefetches are refreshed at most every 2 seconds.
- Preview in Settings shows the sheet without Accessibility. The preview closes on any key, modifier change or after 12 seconds.
- Developer build helpers: `--open-shortcuts` opens this page; `ShortcutGuideSettings.swift` holds the controls.

## Finder quick actions

Settings → Files → Finder quick actions. The shared Finder extension is `VorssaintFinderNewFile.appex`; the existing System Settings extension switch controls both this and New File. When the extension is off, the page shows the same warning and link as New File.

- **Open in Terminal**: folder → itself; file or package → enclosing folder; window/sidebar background → current folder; multiple resolved folders → submenu. The host opens Terminal with the folder URL through `NSWorkspace`; paths never pass through a shell.
- **Copy Absolute Path**: background → current folder; selected items → one POSIX path per line (selection order, no trailing newline); a non-selected context target wins over stale selection. Symlinks/aliases are not resolved. Paths are written directly to `NSPasteboard.general` by the sandboxed extension, so copying works while the host is not running.
- Menu presentation lives in a separate `quickActionsSnapshot` key in the existing read-only shared-preference domain. Terminal requests use the existing `vorssaint-new-file` / `vorssaint-dev-new-file` scheme and the existing sender audit-token check in `FinderNewFileSender`; requests expire after 60 seconds and are replay-protected.
- Both toggles default on (`finderTerminalEnabled`, `finderCopyPathEnabled`). Turning them off updates the extension menu on its next request, independent of the New File toggle.
- Developer build helpers: `--open-finder-quick-actions` opens the page.

## Build and test notes

- Use the project's `./build.sh` (or `./build.sh --dev --install` for the isolated Developer variant). The manual script compiles the Finder extension with `FinderQuickActionsSupport.swift` and `FinderQuickActionsStrings.swift`.
- The host test suite (`./build.sh --test-suite=utilities`) currently compiles unchanged in-progress `MenuPanel`/Notch edits in this checkout; the new Finder-extension files are included in its source list.
- Local ad-hoc builds use the existing read-only shared-preference entitlement. A future Developer ID/App Group migration can move snapshots without changing the extension's path-resolution logic.
