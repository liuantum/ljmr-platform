# LJMR API

Express + PostgreSQL. See the main README for setup. Useful commands:

| Command | What it does |
| --- | --- |
| `npm run db:init` | Create and start the local database, copy `.env`, apply migrations |
| `npm run db:start` / `db:stop` | Start or stop the local database |
| `npm run db:migrate` | Apply new files in `migrations/` (also runs on every container start) |
| `npm run admin:create` | Create the first admin (or set `ADMIN_EMAIL`/`ADMIN_PASSWORD`) |
| `npm run dev` | API with auto-reload |
| `npm run check` | Type-check |

Sessions: the web uses an HttpOnly cookie; the mobile apps send `X-Client-Platform: mobile`, receive a token at sign-in and
send it as `Authorization: Bearer <token>`. Admin and staff accounts cannot sign in from the mobile apps.

Migrations are plain SQL files applied in name order and recorded in `schema_migrations`. Add new changes as a new file
(e.g. `012_something.sql`); never edit one that has already run in production.
