# Releasing

The macOS app and the Linux app have separate versions. Each platform keeps its version in one file, `macos/VERSION` or `linux/VERSION`. A tag such as `macos-v1.2.0` starts the release on GitHub.

## Make a release

The example releases version 1.2.0 of the macOS app. For Linux, replace `macos` with `linux`.

1. **Prepare it on `dev`.** This sets the version everywhere and turns `## [Unreleased]` into the notes of this release. Read them as a user would.

   ```sh
   python3 scripts/bump_version.py macos 1.2.0
   ```

2. **Refresh the README.** Both commands need a Mac. For the Linux numbers, see [below](#benchmark-numbers).

   ```sh
   sh macos/scripts/generate_screenshots.sh
   python3 scripts/update_benchmarks.py
   ```

3. **Check everything** with the commands in [CONTRIBUTING.md](../CONTRIBUTING.md#how-a-change-gets-in), open a pull request from `dev` into `main` and merge it when all checks pass.

4. **Tag the merged commit.**

   ```sh
   git checkout main && git pull --ff-only
   git tag -a macos-v1.2.0 -m "Desktop Collections for macOS 1.2.0"
   git push origin macos-v1.2.0
   ```

5. **Try the published version** with the download and the one-line installer from the README.

6. **Update Homebrew** (macOS only). Homebrew reads the version and its checksum from the repository [homebrew-tap](https://github.com/Konermann/homebrew-tap).

   ```sh
   gh repo clone Konermann/homebrew-tap ../homebrew-tap  # only the first time
   python3 scripts/update_cask.py ../homebrew-tap
   git -C ../homebrew-tap add Casks
   git -C ../homebrew-tap commit -m "desktop-collections 1.2.0"
   git -C ../homebrew-tap push
   ```

   Then try the Homebrew command from the README.

For a test version, use a number like `1.2.0-rc.1`. GitHub marks it as a prerelease, and neither the installer nor the automatic updates offer it. To try it, run the installer with `sh -s -- --version 1.2.0-rc.1`.

## What gets published

| Platform | For people | For the one-line installer, automatic updates and Homebrew |
| --- | --- | --- |
| macOS | `Desktop-Collections-macos-<version>-arm64.dmg`, a disk image | `Desktop-Collections-macos-<version>-arm64.zip` |
| Linux | `desktop-collections-linux-<version>-x86_64.run`, which installs after a double-click | `desktop-collections-linux-<version>-x86_64.tar.gz` |

Each file comes with a `.sha256` file. The one-line installer, the automatic updates and Homebrew refuse a download that does not match it. The README links to the files for people, and `bump_version.py` changes these links.

## Sign the macOS app

The secrets in the repository settings on GitHub decide how a release is signed:

| Secrets | Result for users |
| --- | --- |
| none | The app loses its Accessibility permission with every update, and automatic updates only announce new versions. |
| `MACOS_CERTIFICATE`, `MACOS_CERTIFICATE_PASSWORD` | Permissions stay and automatic updates work. After a manual download, macOS asks people to allow the app once. |
| also `APPLE_ID`, `APPLE_TEAM_ID`, `APPLE_APP_SPECIFIC_PASSWORD` | Apple has checked the app, so macOS opens it without a question. |

**With a free certificate,** run this once. It creates the certificate and says how to store it on GitHub.

```sh
sh macos/scripts/create_signing_certificate.sh release.p12
```

Keep `release.p12` and its password in a password manager, not in this folder. GitHub does not give them back, and the app refuses updates signed with another certificate.

**With an Apple Developer account,** export a *Developer ID Application* certificate as `release.p12`, store it in the same two secrets and add the three Apple secrets. The app-specific password comes from [account.apple.com](https://account.apple.com). Then run `update_cask.py` with `--notarized`, and remove the hint about the first start from `macos/Tools/Screenshots/DiskImageScene.swift`, because the window of the disk image shows it.

A release stops if only some of the secrets are set.

## Sign the Linux app

This is optional. With the secrets `LINUX_GPG_PRIVATE_KEY` and, if the key has one, `LINUX_GPG_PASSPHRASE`, a release also contains signatures of the checksum files (`.sha256.asc`).

## Picture for shared links

Chats and other websites show `docs/images/social-preview.jpg` next to a link to the repository. The screenshot script draws it, but GitHub only takes it by hand, under **Settings > General > Social preview**.

## Benchmark numbers

`benchmarks/results.json` keeps one result per platform, always from the same kind of computer. Measure Linux on a computer with KDE Plasma, then copy the file over:

```sh
python3 linux/scripts/benchmark.py > linux.json
python3 scripts/update_benchmarks.py linux linux.json
```
