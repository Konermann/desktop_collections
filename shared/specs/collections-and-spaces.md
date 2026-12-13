# Behavioral Spec: Collections and Native Desktops

## Purpose
Desktop Collections coordinates native virtual desktops (macOS Spaces; KDE Plasma/KWin virtual desktops) across connected displays without replacing the OS desktop manager.

## Core Model
- A **collection** has a stable UUID, a non-empty user-visible name (trimmed, bounded), an ordered position, desktop assignments (shared desktop or per-output mapping keyed by display/output identifier), optional switcher display preference, and optional per-collection browser/editor overrides.
- Collections are reorderable and directly addressable (`1`–`9`, `0` for collection 10), plus `previous`, `next`, and `restore` actions.
- **Restore** reapplies the active collection's desktop assignment when manual OS desktop switches leave visible desktops out of sync.

## Native Desktop Automation
- Automatic desktop management is enabled by default and can be toggled off by the user.
- Adding or removing collections reconciles the native desktop count when auto-management is enabled.
- Users can explicitly equalize/match native desktops to collections and reset desktop assignments across connected displays.
- Platform mechanisms remain native:
  - **macOS**: Mission Control numbered shortcuts and optional Accessibility/Mission Control automation (`macos/`).
  - **Linux**: KWin `org_kde_plasma_virtual_desktop_management` in both shared and independent-output modes (`linux/`).

## Persistence & User Data Safety
- User configurations stay local in platform-standard paths (`~/Library/Application Support/Desktop Collections/settings.json` on macOS; `${XDG_CONFIG_HOME:-~/.config}/desktop-collections/settings.json` on Linux).
- Invalid or corrupted configuration files must never be silently overwritten; surface an error notice and preserve existing files on disk.
- Writes must be atomic with owner-only file permissions (`0600`).
