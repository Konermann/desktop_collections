# Cross-Platform Monorepo Architecture

Desktop Collections maintains **native, independent implementations** for each desktop environment inside one repository rather than forcing a shared runtime or cross-platform UI abstraction layer.

## Why Native Implementations Stay Independent
Window management, virtual desktop coordination, global shortcuts, accessibility, and OS link routing rely on deeply platform-specific APIs:
- **macOS (`macos/`)** uses Swift, AppKit, SwiftUI, Carbon `EventHotKey`, `CGEvent`/`NSWorkspace`, `SMAppService`, Mission Control shortcuts, and private SkyLight/SLS diagnostics.
- **Linux (`linux/`)** targets KDE Plasma Wayland as a single-binary pure-Rust application built on standalone GPUI `0.3.0`, directly speaking native KWin/Plasma Wayland protocols (`org_kde_plasma_window_management` v21, `org_kde_plasma_virtual_desktop_management` v4, `kde_output_device_registry_v2`, `zxdg_output_manager_v1`, `zwlr_layer_shell_v1`, `zwp_keyboard_shortcuts_inhibit_manager_v1`) and D-Bus (`org.kde.kglobalaccel`, `org.kde.StatusNotifierItem`, `com.canonical.dbusmenu`, `org.freedesktop.portal.Settings`, `org.freedesktop.ScreenSaver`, `org.kde.ActivityManager`) with zero Qt, QML, C++, or KF6 dependencies.

Sharing a compiled runtime between Swift/AppKit and Rust/GPUI/Wayland would add brittle abstraction overhead without simplifying either platform.

## What Is Centralized (`shared/`)
To keep behavior, visual identity, and security guarantees aligned across both apps:
- **`shared/specs/`** defines platform-neutral behavioral contracts (collections, switcher/search ranking, link routing & sanitization, local activity/privacy).
- **`shared/fixtures/`** stores language-neutral JSON test vectors verified directly in CI and platform tests.
- **`shared/assets/`** holds shared vector brand artwork (`icon.svg`).

## Platform Architecture References
- **macOS**: [`macos/docs/architecture/module-connections.md`](../macos/docs/architecture/module-connections.md), [`macos/docs/architecture/app-window-identity-flow.md`](../macos/docs/architecture/app-window-identity-flow.md)
- **Linux**: [`linux/docs/linux.md`](../linux/docs/linux.md)
