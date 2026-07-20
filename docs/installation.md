# Installation

## Requirements

- An Apple Silicon Mac running macOS 13 or newer.
- **Displays have separate Spaces** enabled in System Settings > Desktop & Dock.
- Accessibility permission for Desktop Collections.
- Mission Control desktop shortcuts configured for every desktop you use.

Desktop Collections supports desktop numbers 1 through 20. Desktops 1 through 10 use Control+number, with Desktop 10 on Control+0. Desktops 11 through 20 use Control+Option+number, with Desktop 20 on Control+Option+0.

## Install a Release

Download the arm64 ZIP from the GitHub Releases page, extract it, and move `Desktop Collections.app` to Applications. Published releases are Developer ID signed and notarized.

## Build and Run

Building from source additionally requires the Apple command line tools.

From the repository checkout:

```sh
./build.sh
open "build/Desktop Collections.app"
```

The app bundle is created at `build/Desktop Collections.app`. Move that bundle to Applications if you want to run it from a stable installed location.

On first launch:

1. Review the local-data and system-integration choices on the consent screen.
2. Continue with the desired options enabled.
3. Grant Accessibility permission if you selected global shortcuts and app switching.
4. Approve Desktop Collections under System Settings > General > Login Items if macOS requests approval.
5. Confirm that the menu-bar item appears.

The first-run choices default to enabling the normal Desktop Collections experience. They can be changed later in General and Link Routing settings.

## Stable Development Signing

Accessibility permission is tied to the app's signing identity. Rebuilding with an ad-hoc signature can make macOS treat the build as a different app.

The permanent app identifier is `io.github.konermann.desktopcollections`. Changing it would make macOS treat the app as a different application and invalidate permissions and URL-handler associations.

Create a stable local certificate once:

1. Open Keychain Access.
2. Choose Keychain Access > Certificate Assistant > Create a Certificate.
3. Name it `Desktop Collections Local Code Signing`.
4. Set Certificate Type to `Code Signing`.
5. Enable **Let me override defaults**, continue through the remaining defaults, and create it in the login keychain.

`./build.sh` uses that identity automatically. To select another identity, set `DESKTOP_COLLECTIONS_CODESIGN_IDENTITY` or put its name on the first line of the ignored `.desktop-collections-codesign-identity` file.

The build fails when the configured identity is unavailable instead of silently changing the app identity. For a disposable build, opt into ad-hoc signing explicitly:

```sh
DESKTOP_COLLECTIONS_ALLOW_ADHOC=1 ./build.sh
```

Sandboxed development tools may need permission to run the build outside their sandbox so `codesign` can access the login Keychain.

## Verify a Checkout

Run the fast logic suite:

```sh
sh scripts/run_logic_tests.sh
```

Run the complete local quality gate, including a signed app build:

```sh
sh scripts/check_quality.sh
```

For CI or another intentionally ad-hoc environment:

```sh
DESKTOP_COLLECTIONS_ALLOW_ADHOC=1 sh scripts/check_quality.sh
```

Release maintainers should also read [Releasing](releasing.md).
