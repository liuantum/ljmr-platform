# LJMR — notes for Claude

Lalitha JMR Transport Services: vehicle document tracking and renewals.

- `backend/` — Node 22 + Express 5 + PostgreSQL (TypeScript run with tsx). Entry `src/index.ts`. Plain-SQL migrations in `migrations/`, applied by `src/migrate.ts` and recorded in `schema_migrations`. Never edit a migration that has run; add a new numbered file.
- `app/` — Flutter 3.50+ (uses `package:material_ui`, not `flutter/material.dart`). Web = public site + customer/staff/admin portals. Android/iOS = customer only (server rejects admin/staff sign-in from mobile).
- Sessions: web uses an HttpOnly cookie; mobile sends `X-Client-Platform: mobile` and `Authorization: Bearer <token>`.
- Roles are enforced on the server (`requireRole`, staff limited to `assigned_staff_id`). Never rely on the app to hide data.
- Downloaded PDFs come from two admin-editable JMR templates in `src/document-templates.ts` (RC Card and Licence Card; shared branding in `src/vehicle-summary.ts`). They are JMR's own design with a fixed, non-editable "not a government document" notice. Do not copy government DL/RC/certificate layouts, emblems or DigiLocker/MoRTH marks.
- Payments: hosted payment links (`src/payment-links.ts`); status is only ever read from the provider. No server push (FCM was removed): expiry reminders are local notifications scheduled by the app (`app/lib/src/core/reminders.dart`); other customer messages go to the in-app inbox (`src/notify.ts`).

## Code memory (Graphify)
Graphify runs locally (CLI `~/.local/bin/graphify`, graph in `graphify-out/`); this project is not indexed in the hosted Graphify service. Use the `graphify` CLI as described in the graphify section below, not the hosted `graphify_*` MCP tools.
Re-read the file itself when the result may be stale; `graphify update .` refreshes the graph.

## Checks before finishing a change
- `cd backend && npm run check` (types) and exercise changed endpoints against the local database (`npm run db:start`).
- `cd app && flutter analyze` (should report no issues).

## graphify

This project has a knowledge graph at graphify-out/ with god nodes, community structure, and cross-file relationships.

Rules:
- When graphify-out/graph.json exists, run `graphify query "<question>"` before your first grep, search or source-file read for a codebase question, and put this rule in every subagent prompt that explores code. Read raw files only for lines the graph or an earlier read already located. Use `graphify path "<A>" "<B>"` for relationships and `graphify explain "<concept>"` for focused concepts. These return a scoped subgraph, usually much smaller than GRAPH_REPORT.md or raw grep output.
- If graphify-out/wiki/index.md exists, use it for broad navigation instead of raw source browsing.
- Read graphify-out/GRAPH_REPORT.md only for broad architecture review or when query/path/explain do not surface enough context.
- After modifying code, run `graphify update .` to keep the graph current (AST-only, no API cost).
- A committed graphify-out/graph.json is rewritten whole on every build, so a large diff to it in a pull request is expected. Do not flag it as churn or suggest skipping the graph rebuild or its hooks.
