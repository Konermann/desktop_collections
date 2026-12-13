# Behavioral Spec: Local Activity and Privacy

## Local-Only Guarantee
- Desktop Collections has no accounts, network telemetry, analytics, or remote services.
- All settings and usage statistics stay strictly on the local machine under owner-only permissions.

## Usage Tracking & Adaptive Sizing
- Activations increment bounded per-app counters (capped below 1000 per app, bounded total tracked apps) and record per-day activity counts for a 7-day rolling summary.
- Stored app identifiers in usage files are salted and hashed/fingerprinted so raw app paths and bundle/desktop IDs are not persisted in plaintext usage logs.
- Adaptive icon sizing maps normalized usage counts linearly within the configured `usageMin`..`usageMax` multiplier bounds and `iconMin`..`iconMax` pixel bounds, returning `1.0` when there is no tracked usage.
- Users can disable tracking, remove a single app's history, or clear all usage data at any time.
