# AI configuration truth table

Canonical harness-neutral AI configuration for this workstation. Tracked
sources live in this repository; live harness paths are symlinks created by
`setup/bootstrap.sh` and `setup/normalize-links.sh` (or `setup/sync-skills.sh`
for skills). Never edit the live links directly.

| Surface | Canonical source | Live path | Synced by | Validated by |
| --- | --- | --- | --- | --- |
| OpenCode config | `configs/opencode/opencode.local-llamacpp.json` | `~/.config/opencode/opencode.json` | `setup/normalize-links.sh` | `setup/test-ai-config.sh`, `setup/check-ai-config.sh` |
| OpenCode TUI | `configs/opencode/cli.json` | `~/.config/opencode/cli.json` | `setup/normalize-links.sh` | `setup/test-ai-config.sh` |
| OpenCode global instructions | `ai/system/GLOBAL.md`, `ai/system/VERIFICATION.md` | referenced from the config via `~/.config/dotfiles/repo/` | `setup/normalize-links.sh` (`~/.config/dotfiles/repo`) | `setup/test-ai-config.sh` |
| OpenCode worker contract | `configs/opencode/instructions/worker_contract.md` | referenced by explorer/worker prompts | read on spawn (not global) | `setup/test-ai-config.sh` |
| OpenCode plugins | `configs/opencode/plugins/` | `~/.config/opencode/plugins/` | `setup/normalize-links.sh` | `setup/test-ai-config.sh` |
| OMP config | `configs/omp/config.yml` | `~/.omp/agent/config.yml` | `setup/normalize-links.sh` | `setup/test-ai-config.sh` |
| OMP model catalogue | `configs/omp/models.yml` | `~/.omp/agent/models.yml` | `setup/normalize-links.sh` | `setup/test-ai-config.sh` |
| OMP MCP | `configs/omp/mcp.json` | `~/.omp/agent/mcp.json` | `setup/normalize-links.sh` | `setup/test-ai-config.sh` |
| OMP instructions | `ai/system/GLOBAL.md`, `ai/system/RULES.md` | `~/.omp/agent/AGENTS.md`, `~/.omp/agent/RULES.md` | `setup/bootstrap.sh` | `setup/check-ai-config.sh` |
| Claude instructions | `ai/system/GLOBAL.md` via `configs/claude/CLAUDE.md` | `~/.claude/CLAUDE.md` | `setup/bootstrap.sh` | `setup/check-ai-config.sh` |
| Claude agents | `configs/claude/agents/` | `~/.claude/agents` | `setup/bootstrap.sh` | `setup/check-ai-config.sh` |
| pi model catalogue | `configs/pi/models.json` | `~/.pi/agent/models.json` | `setup/normalize-links.sh` | `setup/test-ai-config.sh` |
| llama.cpp router | `system/llama-router/models.ini.template`, `system/llama-router/render-preset.py` | `~/.config/llama-router/models.ini` (rendered) | `setup/install-llama-router.sh` | `setup/test-ai-config.sh`, `setup/test-llama-router-paths.sh` |
| Skills catalog | `ai/skills/<name>/SKILL.md` (flat) | `~/.agents/skills/<name>`, `~/.config/opencode/skills/<name>`, `~/.claude/skills/<name>`, `~/.omp/agent/skills/<name>` | `setup/sync-skills.sh` | `setup/test-ai-config.sh` |

## Invariants

- OpenCode stays mixed V1/V2 exactly as documented in
  `configs/opencode/AGENTS.md`: `mcp.servers`, `permissions`, `instructions`,
  `skills`, `commands`, `compaction`, and `share` use V2 shapes while `agent`
  and `provider` remain V1. Never mix a V2 member into an agent, provider,
  command, or model entry.
- Local llama.cpp lanes (`qwen35-4b-224k`, `qwen35-4b-288k`,
  `qwen35-9b-160k`, `qwen36-35b-400k`, `qwen36-35b-131k`) must carry the same
  context and output ceilings in
  `configs/opencode/opencode.local-llamacpp.json` (`provider.llama-cpp`),
  `configs/omp/models.yml`, `configs/pi/models.json`, and
  `system/llama-router/models.ini.template`.
- OMP role names are functional, never model names; fallback chains keep
  OpenCode Go ahead of local llama.cpp for text roles and keep vision lanes
  image-capable. No MiniMax in any harness file.
- Every skill is a flat directory `ai/skills/<skill-name>/SKILL.md` with
  frontmatter whose `name` matches the directory and whose `description` is
  non-empty. No loose `ai/skills/*.md` files and no symlinks inside the
  catalog.
- `setup/sync-skills.sh` is the only skill wiring step. It links each catalog
  entry into the four harness roots under `$HOME` and never writes into the
  repository checkout. Use `--dry-run` to preview and `--check` for drift.
- Retired locations that must not be recreated: `configs/claude/skills/`
  (deduplicated into `ai/skills/`), `configs/opencode/skills/` (old directory
  symlink), `.opencode/opencode.json` (stray project config), and the
  orphaned OpenCode `*_SPEC.md`/unreferenced instruction files.

## Shared patterns vs skills

`ai/patterns/` holds plain reference documents linked from repository guidance;
they are not skills and cost nothing until opened. `ai/templates/` holds
task/system templates. `ai/system/` is the global instruction bundle shared by
every harness. Runtime state and credentials (`~/.omp/agent/auth.json`,
`~/.omp/agent/*.db`, `~/.config/opencode/auth.json`, pi tokens) stay live and
are never tracked.
