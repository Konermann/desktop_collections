# SpaceSets

SpaceSets is a minimal macOS utility for two related workflows:

- Save named monitor-to-desktop presets, such as Desktop 1/2/3 on three displays for one set and Desktop 4/5/6 for another.
- Create Dock-visible app variants with unique bundle identifiers, so macOS can assign each variant to a different Desktop from the Dock menu.

## Build

```sh
./build.sh
open build/SpaceSets.app
```

The build only needs the Apple command line tools. It creates `build/SpaceSets.app`.

## Desktop Presets

SpaceSets applies a preset by moving the pointer to each display and posting the standard Control+number desktop shortcut for that display. This keeps the app small and avoids private Mission Control APIs.

Before using Apply:

1. Turn on "Displays have separate Spaces" in macOS Desktop & Dock settings.
2. Enable the "Switch to Desktop 1" through "Switch to Desktop 9" keyboard shortcuts in Keyboard Shortcuts > Mission Control.
3. Grant SpaceSets Accessibility permission when macOS prompts.

The built-in apply method supports Desktops 1 through 9. macOS does not provide a public API for directly assigning Spaces to displays.

## Dock App Variants

Choose an existing `.app`, enter a variant name, bundle ID, and optional launch arguments, then create a variant. Variants are written to:

```text
~/Applications/SpaceSets Wrappers
```

Each variant can be created in one of two launch modes:

- Dock Shortcut: creates a lightweight symlink app bundle whose executable path lives inside the shortcut. This is the Parall-style mode: compatible apps attach windows to the shortcut Dock icon. SpaceSets does not sign or clone these shortcut bundles.
- System Launch: creates a tiny persistent proxy app that launches the original app normally through macOS. Use this fallback when Dock Shortcut mode does not work for an app.

Firefox Dock Shortcut variants get `MOZ_LEGACY_PROFILES=1` in `LSEnvironment` to avoid Firefox's install-path profile switching. The original app bundle is not modified, cloned, or updated through SpaceSets.

Example arguments:

```text
-no-remote -P Work
--user-data-dir /Users/you/Library/Application Support/Code-Space-A
```

After creating a variant, open it once, keep it in the Dock, and use the variant Dock item's Options menu to assign it to the desired Desktop.

## Notes

- Variants made by older SpaceSets builds were full copies, APFS clones, or older wrappers. Delete those and recreate them.
- Dock Shortcut mode is closest to Parall's app-shortcut behavior. System Launch mode is closer to opening the app normally.
- If you want a Firefox variant to always open a new window, use Firefox command-line arguments such as `--new-window about:blank`.
