# Desktop Collections

Desktop Collections keeps native macOS Spaces coordinated across every display. Group one desktop from each monitor into a named collection, move between whole work contexts with one shortcut, and use a collection-aware app switcher without replacing macOS Spaces.

It also routes web, VS Code, and allowlisted application links to the app variant assigned to the active collection. Everything is configured locally from a menu-bar app.

## Highlights

- Named, reorderable desktop collections across multiple monitors.
- Global shortcuts for cycling, restoring, and directly selecting collections.
- An Option+Tab switcher grouped by collection and Quick Access.
- Exact handling of normal apps, Parall shortcuts, and window-per-collection apps.
- Collection-aware browser, VS Code, and secure application-link routing.
- Local-only usage statistics with optional adaptive icon sizing.

Desktop Collections is an early-stage personal macOS utility. It requires Accessibility permission and uses configured Mission Control shortcuts to switch native Spaces.

## Fedora KDE

The Plasma Wayland port provides the collection switcher, desktop and display assignments, local usage controls, and opt-in link routing. See the [Fedora KDE build, setup, and verification guide](docs/linux.md).

## Known Limitations

- Native-Space window movement is currently unavailable. Recent macOS changes broke the private movement interfaces, so Desktop Collections reports incorrect placement and suggests a target desktop instead of moving the window.
- Spaces diagnostics use undocumented macOS interfaces that may change between system releases.
- Release builds currently target Apple Silicon Macs only.

## Start Here

- [Installation](docs/installation.md)
- [User documentation](docs/documentation.md)
- [Privacy](PRIVACY.md)
- [Release process](docs/releasing.md)
- [Code quality and development notes](docs/code-quality.md)

Desktop Collections is available under the [MIT License](LICENSE), Copyright (c) 2026 Henning Konermann. Its native Spaces API is adapted from Hammerspoon; see [Third-Party Notices](THIRD_PARTY_NOTICES.md).
