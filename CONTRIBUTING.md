# Contributing

Bug reports, ideas and pull requests are welcome. For anything larger than a fix, open an issue first, so that nobody works for nothing.

## How a change gets in

1. Create a branch from `dev`.
2. Read [`AGENTS.md`](AGENTS.md). It has a map of the repository and the few rules, for people as well as for coding agents.
3. Make the change and add a test that fails without it.
4. Describe what users will notice under `## [Unreleased]` in the changelog of the platform.
5. Run the checks and open a pull request into `dev`.

```sh
sh scripts/check_repository.sh        # always
sh macos/scripts/check_quality.sh     # if you touched macos/ or shared/
bash linux/scripts/check_quality.sh   # if you touched linux/ or shared/
```

GitHub runs the same checks. `main` only receives finished [releases](docs/releasing.md).

## macOS

You need a Mac with Apple silicon and the command line tools from Apple (`xcode-select --install`). Create a free signing certificate once:

```sh
sh macos/scripts/create_signing_certificate.sh
```

macOS ties the Accessibility permission to this certificate. Without it, you would have to allow the app again after every build. To use a different certificate, write its name into the file `macos/.desktop-collections-codesign-identity`, which Git ignores.

```sh
sh macos/scripts/run_logic_tests.sh   # unit tests
sh install.sh --from-source           # build, install into Applications and start
```

[How the macOS app works](macos/docs/architecture.md)

## Linux

How to build the app and try it without touching your own desktop is described under [Build and test](linux/docs/architecture.md#build-and-test).

## Good to know

- Pictures in the README come from the real switcher code. If you change how it looks, run `sh macos/scripts/generate_screenshots.sh` and commit the result.
- If a change could affect speed, compare `python3 scripts/update_benchmarks.py` before and after.
- Security problems: please use the [private way](SECURITY.md), not an issue.
