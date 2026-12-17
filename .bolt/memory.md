# Project memory

## Product intent & audience

- Game application with a cross-shaped grid-based board (Spielfeld) and piece movement logic.
- Tutorial/onboarding text exists, instructs players on movement rules.
- Language: German (UI, tutorial, assistant communication).
- Online play with user authentication: GitHub OAuth via Supabase; login button „Mit GitHub anmelden" redirects to GitHub and returns to an online lobby.
- Deployed to GitHub Pages at `faslnoel.github.io/fuchs-und-henne`.

## Brand personality & voice

- Helpful, methodical assistant voice: explains steps before executing, reads code before changing it.
- Asks clarifying questions when changes may have unintended side effects.

## Visual design & UX direction

- Board renders lines between adjacent cells (horizontal + vertical).
- Diagonal lines exist within the arms of the cross; diagonal lines at the inner corners (Einbuchtungen) removed per user request — purely cosmetic, no gameplay rule change.
- Responsive build verification is part of the workflow.

## Decisions, constraints & rationale

- Diagonal corner lines removed visually only; movement rules unchanged (pieces can still move diagonally without a visual line, e.g. fox jumping across corners).
- GitHub auth: Supabase credentials live in project environment variables (`VITE_SUPABASE_URL`, publishable key, `VITE_GITHUB_OAUTH_ENABLED=true`) — secrets/keys must never be stored in memory; reference secure env storage only.
- GitHub OAuth requires external setup once: GitHub OAuth app (callback = Supabase `/auth/v1/github/callback`) and enabling the GitHub provider in Supabase with client ID/secret; cannot be done from the assistant.
- Fixed „request url too long" OAuth error: redirect URL was built from the current page address, accumulating stale query params/fragments on each failed attempt until GitHub rejected it. Now the redirect is set to a minimal clean URL (only the online-lobby marker) and the flow explicitly uses PKCE.
- Required OAuth configuration on the external side: GitHub OAuth app callback = Supabase `/auth/v1/github/callback`; Supabase allowed redirect URLs must include both the GitHub Pages URL and the local preview address.
- Build confirmed error-free after auth/env/redirect fixes.

## Open questions & assumptions

- Unresolved: Should diagonal movement be blocked where diagonal lines were removed, or keep movement independent of visual lines?
- Tutorial states „Es gibt keine Diagonalzüge" — misleading given remaining visual diagonals and actual diagonal movement; needs reconciliation.
- Pending on user: completing GitHub OAuth app + Supabase provider/redirect URL configuration before login works end-to-end.
- Framework tag `DEFAULT_TO_DEV` observed; assumed relevant to dev/build workflow.