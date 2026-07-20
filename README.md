# Desktop Collections

Desktop Collections is a minimal macOS menu-bar utility for cycling coordinated desktop collections across multiple displays.

## Build

```sh
./build.sh
open "build/Desktop Collections.app"
```

The build only needs the Apple command line tools. It creates `build/Desktop Collections.app`.

The first renamed launch moves existing settings, usage statistics, and diagnostics from the previous application data directories. Because the bundle identifier changed, macOS may require one final Accessibility approval and Login Item confirmation for Desktop Collections.

Run the lightweight logic checks with:

```sh
sh scripts/run_logic_tests.sh
```

Run the full local quality gate with:

```sh
sh scripts/check_quality.sh
```

That gate checks for Swift extension declarations, enforces the 500-line Swift file limit with `HammerspoonSpaces.swift` as the only current exception, runs `git diff --check`, runs the logic tests, and builds the app.

### Stable Accessibility Permission During Development

macOS Accessibility permission is tied to the app's code-signing identity. If Desktop Collections is rebuilt with an ad-hoc signature, macOS can treat it as a different app and ask for Accessibility permission again.

To avoid that, create a stable local code-signing certificate once:

1. Open Keychain Access.
2. Choose Keychain Access > Certificate Assistant > Create a Certificate.
3. Name it `Desktop Collections Local Code Signing`.
4. Set Certificate Type to `Code Signing`.
5. Enable `Let me override defaults`, continue through the defaults, and create it in the login keychain.

After that, `./build.sh` signs with `Desktop Collections Local Code Signing` automatically. Existing development installations may continue using the previous product's local certificate; the build detects it as a migration fallback. You will likely need to grant Accessibility one more time after the bundle rename, but rebuilds after that should keep the same permission. To use a different signing identity, set `DESKTOP_COLLECTIONS_CODESIGN_IDENTITY` or put the identity name in `.desktop-collections-codesign-identity`.

The build fails when the configured identity is unavailable instead of silently creating an ad-hoc signature. This protects the stable identity macOS uses for Accessibility permission. Sandboxed tools such as Codex may need to run `./build.sh` outside the sandbox to access the login Keychain. For an intentionally disposable build, opt in explicitly:

```sh
DESKTOP_COLLECTIONS_ALLOW_ADHOC=1 ./build.sh
```

## Collections

Desktop Collections defaults to macOS's monitor-owned desktop numbering. With three displays and three desktops per display, the generated collections are:

```text
Collection 1: 1+4+7
Collection 2: 2+5+8
Collection 3: 3+6+9
```

Desktop Collections hides in the menu bar by default and automatically registers itself as a Login Item on launch. The default desktop collection shortcuts are:

- Control+Option+Left: previous collection.
- Control+Option+Right: next collection.
- Control+Option+Up: show or hide the Desktop Collections window.
- Control+Option+Down: restore the currently selected collection's desktop assignments.
- Control+Option+1 through Control+Option+9: switch directly to Collections 1 through 9.
- Control+Option+0: switch directly to Collection 10.

The Previous, Next, and Apply buttons use the same collection paths. To change a shortcut, click its shortcut field and press the replacement key combination.

## Collection-Aware Web Links

Open the **Links** tab and turn on **Route Web Links by Collection** to make Desktop Collections the HTTP and HTTPS handler. macOS may ask for confirmation. Desktop Collections remembers the previous default browser so turning the setting off restores it.

**Default Browser Family** sets the browser family used across all collections, such as Firefox, Safari, or Chrome. Leaving it on the previous macOS default uses the family that handled links before Desktop Collections. Automatic routing first looks for that family among apps assigned to the active collection or Every Collection. By default, **Use Another Browser Assigned to the Collection** then allows any assigned browser to win when the preferred family is unavailable there. Turn that switch off to stay with the preferred family even when its browser is outside the active collection.

The **Collection Browsers** section provides an exact override for every collection. Choose a specific app such as Firefox Work or leave the collection on Automatic. An exact override always wins over the global family and fallback behavior.

Browser references include their exact application path. This keeps separately installed and Parall-created Firefox variants distinct when a link is opened. A stopped variant is launched from that path; a running variant receives the URL through its exact process without a second launch. If the selected app is missing or cannot open the URL, Desktop Collections falls back to the remembered browser.

## VS Code and Application Links

**Route VS Code Links by Collection** is enabled by default and makes Desktop Collections the `vscode://` handler. Each collection can use an exact VS Code, VSCodium, Cursor, or Parall shortcut override. Automatic routing prefers an assigned editor for the active collection, then Quick Access, and finally the previous macOS `vscode://` handler. Turning routing off restores that previous handler.

With sanitization enabled, Desktop Collections accepts standard VS Code file, settings, and Remote SSH forms:

```text
vscode://file/project/File.swift:10:2
vscode://settings/editor.wordWrap
vscode://vscode-remote/ssh-remote+server/srv/projects/sample
```

When a VSCodium or Cursor app is selected, Desktop Collections preserves the link payload and changes only the outer URL scheme to the editor's declared scheme.

The **Application Links** section creates an allowlist for the custom `desktop-collections://` scheme. Use the copy button beside an allowed app to get its stable route link:

```text
desktop-collections://open/<route-uuid>
desktop-collections://open/<route-uuid>?collection=<collection-uuid>
desktop-collections://open/<route-uuid>?url=<percent-encoded-absolute-url>
```

When `collection` is omitted, the current collection is used. When `url` is omitted, the app is only opened or focused. Incoming app links are sanitized by default. Disabling sanitization permits extension-defined or otherwise undeclared URL payloads, but links can never provide shell commands, executable paths, environment variables, or process arguments. App and collection identities must still already exist in Desktop Collections.

Use Option+Tab to open the Desktop Collections app switcher. It shows apps grouped by desktop collection: the active collection is centered, the previous collection is dimmed above it, and the next collection is dimmed below it. Unknown apps appear in Collection 1 by default, and manually assigned apps may appear in multiple collections. Quick Access is an independent membership: an app can appear there and in one or more normal collection rows at the same time. Quick Access can be hidden, merged into collection rows, or shown as a separate top row.

App switcher controls:

- Tab, Left, Right, or the mouse wheel: move within the selected row.
- Up and Down: select another collection row.
- Command: jump into the Quick Access row when that row is enabled.
- Option: return from the Quick Access row to the previous collection row.
- Number keys 1 through 9 and 0: quick-select app positions 1 through 10, without activating yet.
- Command+number: jump to the Quick Access row and quick-select that app.
- Return or icon click: activate the selected app.
- Esc or a click outside the switcher: abort and restore focus.

Optional auto-highlight previews the selected app behind the selector while keeping the selector order stable. Mouse hover selects apps only after recent mouse movement, so a resting pointer does not unexpectedly steer keyboard selection. Hide unwanted apps from the switcher with the Hidden Switcher Apps blocklist in the Desktop Collections window.

Selecting Finder for a collection that has no Finder window first applies that collection and then opens the home folder, creating a Finder window on the newly selected desktop.

Use Restart Desktop Collections from the menu bar item while developing or testing a fresh build.

The collection table shows each collection's desktop numbers at a glance. Edit a collection name directly in the table, drag rows to reorder the cycle, and edit the selected collection's per-display desktop numbers on the right. Reusing a desktop number across displays is allowed for shared/custom layouts.

Before using Desktop Collections:

1. Turn on "Displays have separate Spaces" in macOS Desktop & Dock settings.
2. Enable the "Switch to Desktop 1" through "Switch to Desktop 10" shortcuts, plus the Control+Option desktop shortcuts for desktops 11 through 20, in Keyboard Shortcuts > Mission Control.
3. Grant Desktop Collections Accessibility permission when macOS prompts.
4. If macOS asks, approve Desktop Collections in System Settings > General > Login Items.

Desktop Collections tracks the currently selected collection internally. If you switch Spaces outside Desktop Collections, select or apply the matching collection to sync that state again.

The built-in switch method supports Desktops 1 through 20. Desktops 1 through 10 use Control+number, with Desktop 10 on Control+0. Desktops 11 through 20 use Control+Option+number, with Desktop 20 on Control+Option+0. Physical Control+Option+number presses select a matching collection; Desktop Collections marks its own generated desktop-switch events so macOS still receives them. macOS does not provide a public API for directly assigning Spaces to displays.

## Notes

- Desktop Collections stores its presets in `~/Library/Application Support/Desktop Collections/settings.json`.
