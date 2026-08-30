# Web asset source library

`avenix-web-pms-assets/` preserves the complete project-lead-supplied web asset package inside the app that owns it.

Only the reviewed production selections under `src/assets/` and `src/app/` are imported or served by the current PMS. Keeping the source library here does not make the remaining files shipped product behavior or approved UI. The selection and usage decisions are recorded in `docs/06_DESIGN_REFERENCE_LOCK.md`.

The external origin and licensing of these supplied files have not been independently verified; do not make provenance or licensing claims without evidence.
