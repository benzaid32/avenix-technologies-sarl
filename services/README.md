# Services

Server-side trust boundaries and asynchronous work live here.

- `api` — authenticated API/BFF for validated, authorized, idempotent commands and read models.
- `worker` — durable background jobs such as versioned compliance exports and notifications after their legal/product gates pass.

The service layer remains intentionally thin until the domain model, role matrix, Supabase environment verification, and threat model are approved. The founder reports that Supabase is connected and it is the initial backend platform, but clients do not receive unrestricted sensitive-table CRUD.
