## Summary
-

## Platform Scope
- [ ] `macos/`
- [ ] `linux/`
- [ ] `shared/`
- [ ] Repository tooling / CI / docs

## Verification
- [ ] Repo checks (`sh scripts/check_sensitive_data.sh`, `python3 scripts/check_versions.py`, `python3 scripts/validate_shared_fixtures.py`)
- [ ] macOS checks (`sh macos/scripts/check_quality.sh`) — if `macos/` or `shared/` touched
- [ ] Linux checks (`bash linux/scripts/check_quality.sh`) — if `linux/` or `shared/` touched
- [ ] Updated platform `CHANGELOG.md` (`## [Unreleased]`) if user-visible behavior changed
