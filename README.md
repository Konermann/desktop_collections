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

Each variant is an APFS copy-on-write clone with its own `CFBundleIdentifier`. It looks like a normal app bundle to macOS, Firefox, VS Code, and helper processes, but the file data is cloned instead of eagerly copied. This gives macOS a distinct Dock app identity without immediately duplicating a 500 MB app bundle on disk.

For Firefox variants, SpaceSets adds `MOZ_LEGACY_PROFILES=1` to the app's launch environment so Firefox does not create a new profile just because the variant has a different app path. The generated app has its own Dock identity, so each variant can be kept in the Dock and assigned to a different Desktop.

Example arguments:

```text
-no-remote -P Work
--user-data-dir /Users/you/Library/Application Support/Code-Space-A
```

If you leave arguments empty, SpaceSets leaves the original executable untouched inside the clone. This is the most compatible mode for browsers. If you enter arguments, SpaceSets inserts its tiny launcher under the original executable name and moves the real executable aside inside the cloned bundle.

After creating a variant, open it once, keep it in the Dock, and use the variant Dock item's Options menu to assign it to the desired Desktop.

## Notes

- Variants made by older SpaceSets builds were full copies, open-forwarding wrappers, or symlinked bundles. Delete those and recreate them to get the APFS clone format.
- Finder and `du` may show the logical app size for APFS clones even when storage blocks are shared copy-on-write.
- If Firefox still opens the wrong profile, put an explicit profile argument in the variant, such as `-P default-release` or `--profile /Users/you/Library/Application Support/Firefox/Profiles/example.default-release`.
- Recreate variants after updating the source app so the cloned app bundle matches the new version.
