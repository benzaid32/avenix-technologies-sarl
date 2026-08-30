# Applications

User-facing clients live here. Applications never own the authoritative business rules or bypass the service authorization boundary.

## Applications

- `web` — first delivery target: desktop-first reception PWA and responsive owner summary.
- `mobile` — future owner/operations client using React Native and Expo Router. It is scaffolded now but not on the Release 1 critical path.

Both applications start with synthetic data. Neither may contain production secrets, service-role keys, raw identity images, or direct unrestricted database access.
