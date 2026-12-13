# Behavioral Spec: Link Routing and Sanitization

## Supported Link Classes
1. **Web links (`http`, `https`)**: Routed to the active collection's browser override, preferred browser family, optional fallback browser, or remembered system default browser.
2. **Editor links (`vscode`, `vscodium`, `cursor`)**: Routed to the active collection's editor override or preferred editor, rewriting only the outer URI scheme to match the selected editor fork while preserving the payload.
3. **Application links (`desktop-collections://open/<route-uuid>`)**: Routed strictly to explicitly allowlisted applications identified by a valid UUID route token, with optional `collection=<uuid>` and `url=<percent-encoded-absolute-url>` query parameters.

## Security & Sanitization Rules
- Link handlers are opt-in and reversible: enabling records prior OS default handlers and disabling restores them whenever Desktop Collections is still the registered handler.
- Incoming links are parsed strictly as URLs—never executed as shell commands, raw executables, environment variables, or arbitrary CLI arguments.
- Under default **sanitization enabled**:
  - Reject control characters (`\r`, `\n`, NUL) and excessive lengths.
  - Reject recursive `desktop-collections://` payloads inside `url=`.
  - Reject duplicate/unknown query parameters and non-UUID route or collection IDs.
  - For editor URLs, allow only `file` (no `..` path traversal segments), `settings`, and `vscode-remote` `ssh-remote+...` forms; reject unsafe remote forms such as `dev-container+...`.
  - For application links, require payload URLs to use an absolute URI whose scheme is declared/supported by the allowlisted target application.
- Shared test vectors live in `shared/fixtures/link-routing-cases.json`.
