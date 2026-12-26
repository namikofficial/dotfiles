# NoxOrigin Studio — Collision-Free Local Port Map

> **Canonical Reference:** Locked by `/home/namik/Documents/code/FOUNDER_PLAN_2026-12-12.md` (Section 2, rev `2026-12-26`).
> All local services bind to `127.0.0.1` only. Do not allocate overlapping ports across studio repositories or `.env.example` files.

## Reserved Local Ports

| Service | Local Bind | Staging / Prod Host |
|---|---|---|
| `noxorigin` Core API (`auth` + `gaming` + core) — Unified NoxOrigin Account IdP | `127.0.0.1:3001` | `auth-dev.noxorigin.com` / `auth.noxorigin.com` |
| `noxorigin` `apps/accounts` (Hosted Login & Portal) | `127.0.0.1:3002` | `accounts-dev.noxorigin.com` / `accounts.noxorigin.com` |
| `noxorigin` `apps/admin` | `127.0.0.1:5173` | `admin.noxorigin.com` |
| `noxorigin-website` | `127.0.0.1:3000` | CF Pages `dev` preview / `noxorigin.com` |
| `nox-tickets` API / Web | `127.0.0.1:3011` / `:3012` | `noxtickets-api[-staging].noxorigin.com` / `noxtickets[-staging].noxorigin.com` |
| `@noxorigin/growth-os` (Unified Growth + Sales CRM, absorbed `nox-namik-sales`) | `127.0.0.1:4311` | Local systemd `noxorigin-growth-os.service` |
| Local Verdaccio Registry (`verdaccio-local.service`, `@noxorigin/*` `1.0.0`) | `127.0.0.1:4873` | CI mirror: `https://npm.pkg.github.com` |
| Local `llama-router.service` (Offline `omp` fallback) | `127.0.0.1:8080` | Local only (`/health` 2s probe) |

## Port Allocation Rules

1. **Loopback-only binding:** Local studio services MUST bind to `127.0.0.1` (never `0.0.0.0`) unless explicitly required for mobile LAN testing.
2. **No silent collisions:** Before adding a new local service or dev port, register it here and verify no overlap with the table above.
3. **Health probes:**
   - `verdaccio-local.service`: `http://127.0.0.1:4873/-/ping`
   - `noxorigin-growth-os.service`: `http://127.0.0.1:4311/api/health`
   - `llama-router.service`: `http://127.0.0.1:8080/health` (2s probe timeout)
4. **Scope exemptions:** FROZEN Tier-3 repos and CLIENT repos (`pmtc/pmtc-website`, `trackMe`, `healing-tuch`) are outside the studio port allocation, Unified Account SSO, and studio hook scope — do not add studio services or change their ports without explicit founder direction.
5. **Toolchain context:** Active studio Node/TS repos run Node 24 LTS + `pnpm@11.20.0` + Biome (`@noxorigin/biome-config`), resolving `@noxorigin/*` `1.0.0` from the local Verdaccio on `:4873` (`@noxorigin:registry=http://127.0.0.1:4873`, CI mirror `https://npm.pkg.github.com`).
