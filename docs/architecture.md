# Cross-Platform Monorepo Architecture

Desktop Collections maintains **native, independent implementations** for each desktop environment inside one repository rather than forcing a shared runtime or cross-platform UI abstraction layer.

## Why Native Implementations Stay Independent
Window management, virtual desktop coordination, global shortcuts, accessibility, and OS link routing rely on deeply platform-specific APIs:
- **macOS (`macos/`)** uses Swift, AppKit, SwiftUI, Carbon `EventHotKey`, `CGEvent`/`NSWorkspace`, `SMAppService`, Mission Control shortcuts, and private SkyLight/SLS diagnostics.
- **Linux (`linux/`)** targets KDE Plasma Wayland with a C++/Qt 6/KF6 companion (`KWin` Wayland window & virtual desktop management protocols, `KGlobalAccel`, `KService`, `KIO`, `LayerShellQt`) paired over private bounded JSON pipes with an accelerated Rust/GPUI switcher and Settings frontend (plus a selectable Qt Quick fallback UI).

Sharing a compiled runtime between Swift/AppKit and C++/Qt/Rust/Wayland would add brittle abstraction overhead without simplifying either platform.

## What Is Centralized (`shared/`)
To keep behavior, visual identity, and security guarantees aligned across both apps:
- **`shared/specs/`** defines platform-neutral behavioral contracts (collections, switcher/search ranking, link routing & sanitization, local activity/privacy).
- **`shared/fixtures/`** stores language-neutral JSON test vectors verified directly in CI and platform tests.
- **`shared/assets/`** holds shared vector brand artwork (`icon.svg`).

## Platform Architecture References
- **macOS**: [`macos/docs/architecture/module-connections.md`](../macos/docs/architecture/module-connections.md), [`macos/docs/architecture/app-window-identity-flow.md`](../macos/docs/architecture/app-window-identity-flow.md)
- **Linux**: [`linux/docs/linux-gpui.md`](../linux/docs/linux-gpui.md), [`linux/docs/linux.md`](../linux/docs/linux.md)
