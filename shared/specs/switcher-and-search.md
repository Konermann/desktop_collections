# Behavioral Spec: Switcher, Layout, and Search

## Row Organization
- The switcher displays the active collection row centered, with neighboring collection rows above and below.
- **Quick Access** membership is independent of collection membership and supports three display modes: `separate`, `merged`, and `hidden`.
- **Search Only** apps remain hidden when the search query is empty and appear when the user types a filter query (unless already running on the current desktop or explicitly assigned to the active collection).
- **Hidden / Blocked** apps are excluded from both normal rows and search results.
- **Window per Collection** apps reuse a live window matching the target collection or create/launch a new window for that collection.
- **All Desktops** policy displays an app across collections while reflecting its actual OS placement state.

## Search Ranking
- Matching is case-insensitive and diacritic-folded (for example `cafe` matches `Café Notes`).
- Ranked tiers (highest to lowest):
  1. Prefix match at the start of the item name
  2. Word-prefix match at the start of any subsequent word
  3. Contiguous substring match
  4. Ordered character subsequence match
- Duplicate entries shared between collection and Quick Access rows are deduplicated in search results, preferring the current-collection representation.
- Global search across collections can be enabled (`searchAll`), preserving the exact target collection and live window identity.

## Placement Indicators & Controls
- Normal local windows render without warning accents; cross-collection/remote windows highlight red with target placement (`→ destination`), unexpected local windows highlight green, and open Quick Access items highlight blue/shared accent.
- Pointer hover only changes selection after real pointer motion, preventing a stationary cursor from hijacking keyboard selection.
- `Enter` or click activates the selected window/app; `Escape` or outside click dismisses the switcher and restores the previously focused window and (if browsing applied desktops) prior desktops.
- While the switcher overlay has exclusive focus, pressing modifier keys alone must not trigger external OS launcher menus.
