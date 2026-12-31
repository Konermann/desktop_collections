# Security

## Report a problem

Please report security problems privately: on GitHub, open the **Security** tab and choose **Report a vulnerability**. Do not open a public issue.

Describe what an attacker could do, how to reproduce it, and the version you use. You will get an answer in the same place.

Fixes are made for the newest version of each platform.

## What deserves a close look

| Area | What must hold | Code |
| --- | --- | --- |
| Links | A link never runs a command and only reaches apps that the user has allowed. | [Rules](shared/specs/link-routing.md) · `macos/Sources/DesktopCollections/Links/` · `linux/src/backend/links.rs` |
| Updates | The app installs only versions with the right checksum, and on macOS only from the same author. | `macos/Sources/DesktopCollections/Updates/` · `linux/setup.py` |
| Installers | They work without administrator rights and leave a working app behind if they are interrupted. | `install.sh` · `linux/src/bin/installer.rs` · `macos/Sources/DesktopCollections/System/Relocation.swift` |
| Local files | Only the user can read settings, statistics and logs. | `macos/Sources/DesktopCollections/Shared/SecureLocalStorage.swift` · `linux/src/backend/preferences.rs` |

On macOS the app needs the Accessibility permission, which lets it see key presses and control windows. It uses this for its shortcuts, the switcher and Mission Control. Key presses are not stored or sent.
