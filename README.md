# Desktop Collections

Desktop Collections coordinates native virtual desktops across connected displays, groups apps into named collections with a fast collection-aware app switcher, and routes web, editor, and allowlisted application links to the active collection's targets—all locally with no accounts or telemetry.

## Platforms

Desktop Collections is a cross-platform monorepo with independent native implementations:

| Platform | Directory | Stack | Version & Tag | Documentation |
| --- | --- | --- | --- | --- |
| **macOS** (Apple Silicon, macOS 13+) | [`macos/`](macos/) | Swift, AppKit, SwiftUI | [`macos/VERSION`](macos/VERSION) · `macos-vX.Y.Z` | [Install](macos/docs/installation.md) · [User Guide](macos/docs/documentation.md) · [Changelog](macos/CHANGELOG.md) |
| **Linux** (KDE Plasma Wayland / Fedora) | [`linux/`](linux/) | C++/Qt/KF6 companion + Rust/GPUI frontend (Qt fallback) | [`linux/VERSION`](linux/VERSION) · `linux-vX.Y.Z` | [GPUI Guide](linux/docs/linux-gpui.md) · [Qt Guide](linux/docs/linux.md) · [Changelog](linux/CHANGELOG.md) |

## Highlights

- **Named, reorderable desktop collections** coordinated across every connected monitor, with optional automatic native desktop management and **Restore**.
- **Collection-aware app switcher** (`Option+Tab` on macOS, `Meta+Tab` on Linux) with active and neighboring collection rows, independent Quick Access (`separate`, `merged`, `hidden`), Search Only apps, blocklists, diacritic-folded ranked search, and placement indicators.
- **Window per Collection** and exact app/profile identity matching.
- **Collection-aware link routing** for Web (`http`/`https`), VS Code/VSCodium/Cursor, and allowlisted `desktop-collections://` links with incoming URL sanitization.
- **Local-only privacy**: salted/fingerprinted usage statistics for optional adaptive icon sizing, zero network services. See [Privacy](PRIVACY.md).

## Repository Layout

- [`macos/`](macos/) — Native macOS app, logic tests, resources, build/quality scripts, and macOS docs.
- [`linux/`](linux/) — Native KDE Plasma Wayland companion, Rust/GPUI frontend, Qt fallback UI, unit tests, installer (`linux/setup.py`), packaging/quality scripts, and Linux docs.
- [`shared/`](shared/) — Shared behavioral specifications ([`shared/specs/`](shared/specs/)), language-neutral test fixtures ([`shared/fixtures/`](shared/fixtures/)), and shared brand icon ([`shared/assets/icon.svg`](shared/assets/icon.svg)).
- [`scripts/`](scripts/) — Cross-platform repo validation, SemVer bumping/checking, and release-notes generation.
- [`docs/`](docs/) — Cross-platform [Architecture](docs/architecture.md), [Development](docs/development.md), and [Releasing](docs/releasing.md) guides.

## Start Here

- [Architecture overview](docs/architecture.md)
- [Development & testing guide](docs/development.md)
- [Contributing & branch workflow](CONTRIBUTING.md)
- [Versioning & release process](docs/releasing.md)
- [Privacy](PRIVACY.md) · [Third-Party Notices](THIRD_PARTY_NOTICES.md)

Desktop Collections is available under the [MIT License](LICENSE), Copyright (c) 2026 Henning Konermann.
