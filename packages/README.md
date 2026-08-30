# Shared Packages

Small, platform-neutral packages shared by apps and services live here.

- `contracts` — stable identifiers, command/read-model types, and later runtime schemas.
- `design-tokens` — proposed semantic visual tokens that can later generate CSS and React Native mappings.

Do not put product-specific UI components or server secrets in shared packages. A shared contract becomes authoritative only after its domain decision and acceptance tests are approved.

Neither package is consumed by the current web/mobile prototypes. Their duplicated local view tokens remain provisional until a reviewed cross-platform mapping replaces them; do not describe this directory as the current UI source of truth.
