# OMP (Oh My Pi) configuration

Canonical user config for `omp`, linked into `~/.omp/agent/` by
`setup/normalize-links.sh` (same pattern as `configs/opencode/` and
`configs/pi/models.json`):

| Canonical (this repo) | Live path |
|---|---|
| `config.yml` | `~/.omp/agent/config.yml` |
| `models.yml` | `~/.omp/agent/models.yml` |
| `mcp.json` | `~/.omp/agent/mcp.json` |

Skills are not stored here: `setup/sync-skills.sh` links the canonical
`ai/skills/<name>` catalog into `~/.omp/agent/skills`.

Edit the files here, not through the symlinks (same file either way).

Routing lives in `config.yml`: `modelRoles` (functional role → model:effort)
plus native `retry.fallbackChains` per role. Chain order is proven-$0
OpenCode/freeflow lanes first, unknown-retention free lanes after, local
llama.cpp next, paid OpenCode Go last. Agent/role names are functional,
never model names. There is no MiniMax in either harness config.

Not tracked (runtime state / secrets, stays in `~/.omp/agent/`):
`auth.json`, `agent.db`, `models.db`, `history.db`, `sessions/`,
`blobs/`, `memories/`, `*.bak.*`, `config.yml.lock`.

Note: if OMP ever rewrites one of these files via rename and replaces the
symlink with a regular file, re-run `setup/normalize-links.sh` to restore
the link (it backs up the displaced file as `*.bak.<stamp>`, which is
gitignored).
