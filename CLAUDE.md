# Claude Code Instructions (CLAUDE.md)

Follow [`AGENTS.md`](AGENTS.md) as the authoritative root specification for this repository.

## Quick Reference
- **Scope instructions:** Also read [`macos/CLAUDE.md`](macos/CLAUDE.md) for macOS work and [`linux/CLAUDE.md`](linux/CLAUDE.md) for Linux work.
- **Branch discipline:** Develop macOS features on `dev-mac-gemini` and Linux features on `dev-linux-gemini` (branched from `dev`), merge finished work into `dev`, and merge only complete, versioned releases from `dev` into `main` after validated CI passes. Never commit secrets, personal paths, or unverified changes directly to `main`.
- **Independent SemVer:** `macos/VERSION` (`macos-vX.Y.Z`) and `linux/VERSION` (`linux-vX.Y.Z`) evolve independently; keep changelogs and manifests in sync via `python3 scripts/bump_version.py` and verify via `python3 scripts/check_versions.py`.
- **Quality gates before handoff:**
  - Repo: `sh scripts/check_sensitive_data.sh && python3 scripts/check_versions.py --platform all && python3 scripts/validate_shared_fixtures.py && git diff --check`
  - macOS: `sh macos/scripts/check_quality.sh`
  - Linux: `bash linux/scripts/check_quality.sh`
