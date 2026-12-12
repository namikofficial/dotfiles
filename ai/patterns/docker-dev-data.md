# Pattern: Docker dev data (Postgres/Redis)

Applies to: noxorigin, seo-marketing-automation, noxplay, ai,
threadhawk, trackMe (local), nox-tickets.

## Canonical commands

```sh
docker compose up -d            # or the repo just recipe (just up/db-up)
docker compose ps               # identify the ACTUAL containers first
pnpm db:migrate                 # repo-specific name — check AGENTS.md
psql "$DATABASE_URL" -c '\dt'   # inspect, don't assume
```

## The collision (read this)

Several repos **reuse the same containers**:
`noxorigin-postgres-1` + `noxorigin-redis-1` are started by both
noxorigin and seo-marketing-automation (`just up` in seo literally
checks for and starts them). Migrations/seeds from one repo land in a
database another repo may also use. Before migrating or seeding:

1. `docker compose ps` / `docker inspect` — confirm container + DB name.
2. Confirm the target DB (`growth_os` for seo, product DBs elsewhere).
3. State multi-repo impact in your report if the container is shared.

## Networking trap

Inside a bridge-networked container, `127.0.0.1` is the container, not
the host. For host services use
`extra_hosts: ["host.docker.internal:host-gateway"]` (trackMe AGENTS
documents this). Ports per repo are in `REPO_MAP.md` (compose column).

## Stub

```markdown
DB: <compose file>, container <name>, DB <dbname>, port <n>.
Migrate: <cmd>. Shared-container risk: <yes/no>.
```
