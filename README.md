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

Each variant is a tiny proxy app with its own `CFBundleIdentifier`. The proxy keeps its Dock identity alive and launches the original app bundle unchanged, similar to how Parallels exposes per-app Dock items while the real work is handled by another application. Firefox, VS Code, and other source apps keep their original bundle, profile data, signatures, helpers, and update path.

This means the variant Dock items remain separate, but the real app may also appear as a running Dock item because the real app is still the process that owns its windows. For Firefox, this is intentional: changing Firefox's bundle identity breaks profile selection and content-process sandboxing.

Example arguments:

```text
-no-remote -P Work
--user-data-dir /Users/you/Library/Application Support/Code-Space-A
```

After creating a variant, open it once, keep it in the Dock, and use the variant Dock item's Options menu to assign it to the desired Desktop.

## Notes

- Variants made by older SpaceSets builds were full copies, APFS clones, open-forwarding wrappers, or symlinked bundles. Delete those and recreate them to get persistent proxy wrappers.
- A proxy wrapper can influence where a launch starts because clicking an assigned Dock item switches Spaces before it opens the source app. It cannot make Firefox-owned windows become windows of the proxy app.
- If you want a Firefox variant to always open a new window, use Firefox command-line arguments such as `--new-window about:blank`.
