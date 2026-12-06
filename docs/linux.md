# Desktop Collections on Plasma Wayland

For the Rust switcher and Settings interface, use the [GPUI build and rollback guide](linux-gpui.md). This guide documents the Qt edition.

## Architecture

Desktop Collections runs as a per-user Qt Quick application. A LayerShellQt overlay gets keyboard focus from KWin only while the switcher is open. KDE Global Accelerator registers the optional switcher and collection actions. Desktop entries are indexed through KService and launched through KIO. KWin supplies individual window UUIDs and the current desktop on each output. The port keeps its own settings, collection IDs and usage data under the user's XDG directories.

| Approach | Workstation findings and tradeoffs |
| --- | --- |
| KWin TabBox package | Native input grab, focus chain and compositor rendering. The installed QML layout consumes KWin's flat client model. KWin owns shortcut handling, filtered window selection and acceptance on modifier release. A layout alone cannot provide independent collection rows, stopped apps, or the requested explicit-confirmation workflow. A KWin fork would put application policy in the compositor and require packaging against matching internals. |
| Qt Quick with Plasma Wayland protocols | In the isolated KWin 6.8.4 session, window management v21 supplied separate UUIDs for duplicate titles in the same process, XWayland and native app IDs, frame geometry, active state and desktop/activity membership. Desktop management v4 switched both outputs in shared mode and only the named output in independent mode. Layer shell delivered keyboard focus and the registered shortcut while the overlay was visible. The client can expose Qt accessibility and be restarted independently. |
| Qt Quick with a KWin script | The documented workspace API could fill gaps in output identity or movement. Its JavaScript D-Bus integration makes outbound calls. A general command bridge would require an additional transport/lifecycle and an explicitly enabled compositor package. The observed Wayland interfaces cover desktop movement and focus without that bridge. |
| Rust backend | Rust would provide stronger memory and lifetime guarantees for app state. The installed Qt and KDE libraries already supply the renderer, accessibility, launcher and shortcut integration in C++. A Rust/Qt interop layer would add build and packaging dependencies. C++ is confined to the client with generated protocol bindings, RAII and independently tested model functions. |

The KDE XML describes window and desktop management as desktop-environment interfaces with compatibility caveats. This app acts as an explicitly user-installed desktop component and binds only the versions it uses. A missing interface is surfaced in Settings. Production input comes from KDE's registered shortcuts and the focused Wayland layer surface. The Global Shortcuts portal v2 is available, but it does not supply window inventory, exact activation or the overlay's keyboard focus. KGlobalAccel integrates directly with Plasma's shortcut registry and detects conflicts there.

The prototype used a private D-Bus bus and temporary XDG directories with two virtual outputs on the NVIDIA renderer. Separate native and XWayland windows moved by entering the target UUID before leaving previous desktops. Requesting the window's active state selected the exact UUID on its new desktop. The v21 active-state request selected the exact window. Pinning worked by removing the window's named desktop memberships. Desktop output events reflected the configured KWin mode. A fractional 1.25 output delivered an input-focused Qt Quick frame after 71 ms in the cold prototype. The default switcher shortcut was delivered twice with the surface open after the first press, and KGlobalAccel reported Alt+Tab as occupied.

- [KWin TabBox in 6.8.4](https://github.com/KDE/kwin/blob/v6.8.4/src/tabbox/tabbox.cpp)
- [KWin scripting API](https://develop.kde.org/docs/plasma/kwin/api/)
- [Plasma window management](https://github.com/KDE/plasma-wayland-protocols/blob/master/src/protocols/plasma-window-management.xml)
- [Plasma virtual desktop management](https://github.com/KDE/plasma-wayland-protocols/blob/master/src/protocols/org-kde-plasma-virtual-desktop.xml)
- [Global Shortcuts portal](https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.GlobalShortcuts.html)
- [Desktop entry specification](https://specifications.freedesktop.org/desktop-entry/latest/)

## Build and run

The release build was made in the rootless Fedora 45 Toolbx named `desktop-collections-dev`. Start in the repository root.

```bash
toolbox run --container desktop-collections-dev cmake -S linux -B build/linux -G Ninja -DCMAKE_BUILD_TYPE=Release
toolbox run --container desktop-collections-dev cmake --build build/linux
toolbox run --container desktop-collections-dev ctest --test-dir build/linux --output-on-failure
```

The build uses CMake, Ninja, GCC, Qt Quick and Wayland development packages, `wayland-devel`, `plasma-wayland-protocols-devel`, `layer-shell-qt-devel`, `kf6-kconfig-devel`, `kf6-kglobalaccel-devel`, `kf6-kio-devel`, `kf6-kservice-devel`, and `kf6-kwindowsystem-devel`. If needed, verify `podman info --format '{{.Host.Security.Rootless}}'` returns `true` and install the signed packages with `podman exec --user 0 desktop-collections-dev dnf install …`.

Run the binary from a terminal in the host Plasma Wayland session. The first command opens Settings. Use the second to open the switcher directly.

```bash
build/linux/desktop-collections --settings
build/linux/desktop-collections --switcher
```

Use **Collections** to set names, order, desktops, and the optional switcher display. Use **Applications** to assign desktop entries, set Quick Access or Search Only, hide an app, choose a New Window action, or override its name. **Switcher** holds display, sizing and local activity preferences. **Shortcuts** enables bindings and accepts a single key with modifiers per action.

KWin's shared desktop mode applies the default desktop across outputs. With independent desktops enabled in Plasma, a collection can override the native desktop on each connected output. The switcher opens on the preferred display, the previously focused window's display, or the primary display. Display overrides are keyed by KWin output name, and native desktops are keyed by UUID. When **Automatically Manage Virtual Desktops** is enabled (default), adding or removing collections creates or removes KWin virtual desktops via `org_kde_plasma_virtual_desktop_management`; you can also match desktops, reset assignments, or open Plasma's Virtual Desktops settings directly. Use **Restore** to reapply a collection after manual desktop changes.

## Per-user setup and rollback

Run these commands from the host KDE session. Installation places the binary under `${XDG_DATA_HOME:-~/.local/share}/desktop-collections/bin` and adds **Desktop Collections** to the application menu.

```bash
python3 linux/setup.py install build/linux/desktop-collections
python3 linux/setup.py shortcuts on
python3 linux/setup.py autostart on
```

Shortcut registration and startup at login are separate opt-ins. The default switcher shortcut is **Meta+Tab**. KDE retains its own **Alt+Tab** binding. The collection shortcuts use **Ctrl+Meta** with **F5/F6** for previous/next, **Home** for Restore, **Up** for Settings, and **1–9, 0** for direct selection. A conflicting KDE binding (such as KWin's default `Meta+Tab` or `Ctrl+Meta+Up`) is reported inline rather than overwritten and can be freed in Plasma's Shortcuts settings or rebound in Desktop Collections.

Optional handler groups can be enabled individually after configuring routing targets in **Links**.

```bash
python3 linux/setup.py links-enable web editor application
```

The setup command records the prior KDE MIME associations for the selected schemes. It restores each saved entry when its managed value is still present in the KDE MIME file. Remove the executable, autostart entry, app shortcuts and installed handlers with the last command below. Settings and usage remain in `${XDG_CONFIG_HOME:-~/.config}/desktop-collections`.

```bash
python3 linux/setup.py links-disable
python3 linux/setup.py shortcuts off
python3 linux/setup.py autostart off
python3 linux/setup.py uninstall
```

## Switcher controls

| Input | Result |
| --- | --- |
| Global switcher shortcut | Open on the selected collection, or advance through its items |
| Tab, Shift+Tab, Left, Right, wheel | Step through the focused row |
| Up and Down | Browse collections |
| Alt and Alt+1–9, 0 | Enter the separate Quick Access row or select an item in it |
| Ctrl | Return from Quick Access |
| 1–9, 0 | Select items 1 through 10 |
| Letters and Backspace | Filter and edit the ranked search |
| Enter or click | Focus the selected window or launch its desktop entry |
| Esc or click outside | Dismiss and restore prior focus when the window is still available |
| Ctrl+M and Ctrl+P | Move the selected window to the indicated desktop or pin it to All Desktops |

## Observed parity

| Workflow | Fedora KDE result |
| --- | --- |
| Collections and desktop switching | Named, ordered collections with previous, next, direct and restore actions. Changed from shared to independent and back in one running app, with KWin confirming both output assignments. Also verified Settings rename and persistence, shortcut navigation and Restore after manual drift. The independent mode uses KWin's desktop pool across outputs. |
| Rows, Quick Access and assignments | Active and neighboring collections, independent Quick Access, hidden, merged and separate row modes, Search Only, blocklist, display labels, grouping and unassigned windows. Open Search Only windows appear where present. Duplicates shared with Quick Access use a visual marker. |
| Input and focus | Repeated global shortcut, Tab and Shift+Tab, arrows, numeric and Quick Access navigation, typed search, Enter, click, wheel and Escape. Pointer movement gates hover. An outside click on the second output dismissed the switcher and restored the original UUID. Native Alt+Tab separately changed focus. A compositor focus change closed the overlay, and Alt+2 selected the second Quick Access item. |
| Search and identity | Prefix, word-prefix, substring and subsequence ranking with case and diacritic folding. Search preserves the collection target and exact live window UUID. The test switched to Research and activated the second of two equal-title windows from one Wayland process. An XWayland target also activated on its exact desktop. Closing a highlighted window left Enter inert until a fresh selection was made. |
| Applications and profiles | KService indexes desktop-entry IDs and unique startup/window identities. Profile launchers can have distinct desktop entries and declare an unambiguous app ID or StartupWMClass. Settings also accepts an explicit window-identity override. Shared ambiguous aliases remain unresolved. Window grouping exposes distinct live UUIDs. |
| Window per Collection | Reuses a matching live window. Otherwise it launches the entry or a declared New Window desktop action. A test created a second UUID while retaining the original window on Review. The launcher can supply application-specific startup flags. KDE can only confirm placement after a window maps. The app reports an unconfirmed placement if the launcher reuses an existing window or never maps a matching one. |
| Placement and All Desktops | KWin confirmed moving a native window and an XWayland window between desktops. Explicit pin/unpin also worked. The configured All Desktops display policy shows the app across collections, and the placement text follows the actual KWin state. KWin v21 supplied window geometry for output inference and desktop movement within that output. Sending an existing window to another output needs a newer protocol or compositor integration. |
| Activities | Each window's activity membership is evaluated against the current KActivities ID. A window assigned to the alternate activity stayed excluded until that activity was activated. The same XWayland UUID then received focus. Collections manage desktops within the active activity. |
| Local activity and sizing | Salted, bounded per-app selection counts, per-app removal, clear-all and opt-out. Usage and layout ranges control icon sizing. Qt Quick uses logical dimensions and the actual compositor scale. |
| Web links | Collection overrides, browser-family selection, fallback selection and explicit MIME enable/restore. KDE dispatched a synthetic HTTPS URL to the configured browser entry. |
| Editor links | KDE dispatched a file URI to a configured VSCodium-style entry and rewrote its scheme. A second collection selected a separate editor entry for a settings URI. Sanitization accepts file, settings and Remote SSH forms. |
| Application links | Allowlisted desktop-entry routes accept an optional collection and a validated absolute URL. An HTTPS payload reached the exact allowlisted launcher in the test. KDE desktop entries and their applications control delivery within a running process, including which window consumes a URL. |
| Platform-specific settings | The port uses native KDE desktop controls and per-user XDG configuration. The Swift app's Parall markers, Mission Control automation, private Spaces diagnostics, and macOS settings import are specific to the Swift implementation. |

## Hardware verification

The host reported Fedora 45 x86_64, Plasma/KWin 6.8.4, Qt 6.11.2, Frameworks 6.32, Global Shortcuts portal v2, and SELinux enforcing. The production session was locked and KWin reported zero active outputs during the read-only check. Its compositor reported EGL/OpenGL ES on the RTX 3070 Ti with NVIDIA 620.73.04. A Radeon 610M using amdgpu was also present.

GUI acceptance ran on that workstation in a private KWin Wayland session with XWayland, disposable XDG paths, and synthetic windows. The outputs were 60 Hz. `Virtual-0` was 1800 × 1125 logical pixels at 1×. `Virtual-1` was 1440 × 900 logical pixels at 1.25×. KWin and the app's OpenGL Qt Quick scene graph both reported the RTX 3070 Ti. The port recreated the native layer surface when changing outputs and confirmed the expected device-pixel ratios after the switch. [Preview from the private session](linux-switcher-preview.png).

| Measure | Observed |
| --- | --- |
| First frame from shortcut receipt | 119.1 ms with a fresh shader cache. Eleven warm opens measured 4.8–18.7 ms, with 5.6 ms median. |
| Key to highlight frame | Across 86 interaction samples, median 1.0 ms and 95th percentile 1.4 ms. |
| Frame pacing | During 60 alternating arrow events at about 60 Hz, the 59 inter-frame intervals had a 16.75 ms median and 17.71 ms 95th percentile. |
| Existing window activation | 15.4 ms from Enter to confirmed remote Wayland activation and 2.9 ms to the XWayland focus case. The KWin focus acknowledgment took about 1.6 ms in each. |
| Launch and placement | A new synthetic collection window was observed and focused in 117.7 ms. |
| Idle after closing overlay | Zero CPU ticks over 15 seconds at 100 ticks/sec. 314 MiB RSS and 157 MiB proportional set size with the Qt/NVIDIA graphics context retained. |

Per-user install and uninstall were exercised with disposable XDG paths. The test confirmed the switcher key was released, KDE's Alt+Tab remained registered, a later HTTPS-handler choice survived rollback, and the saved collections and usage were retained.

Frame measurements use Qt Quick `frameSwapped` and activation uses the compositor's active-state event. These measurements reflect the private compositor and display configuration. Physical-output validation, the live shortcut while the workstation is unlocked, and an interactive screen reader pass remain to be checked. The isolated accessibility bus could not start. The implementation supplies accessible names, selection states and keyboard actions.

The Linux QtTest suite exercises identity, row membership, ranked search, stale window selection, desktop/output mapping, navigation, URL validation and local usage. The 141-test Swift gate and signed macOS bundle verification are the supplied reference baseline. Run the Linux build and CTest commands above to repeat the portable regressions. Use `--metrics` for local timing output and `--capture-overlay PATH` with disposable windows to capture the overlay alone.
