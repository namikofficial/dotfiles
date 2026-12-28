---
name: omp-offload
description: >-
  Use this skill to offload bounded coding, exploration, refactoring, test-fixing,
  code review, or parallel subtasks to the local `omp` CLI (`omp -p`) so work runs
  on the user's free-first model roles and fallback chains instead of consuming
  main-agent context and quota.
---

# Offload Tasks to `omp` CLI

Delegate well-scoped work to `omp` (Oh My Pi) in non-interactive print mode (`-p`).
The global config (`~/.omp/agent/config.yml`) starts `default` on Gemini 4
Helium and `plan` and `slow` on OpenCode Go. Task, vision, and helper roles
use Gemini or anonymous Kilo. Text fallback chains try OpenCode Go before
local `llama-cpp` (`127.0.0.1:8080`).

## When to Offload vs. Keep Local

Offload to `omp` when:
- A task is bounded and self-contained (e.g., implement a module/test, refactor a
  set of files, fix lint/typecheck errors, summarize or audit a directory, or run
  parallel independent file edits).
- You want a cheap/free second opinion or code review.

Do **not** offload when:
- The task is a trivial 1-file read or 2-line edit (faster to do directly).
- The task requires Antigravity-only MCP tools (e.g., `nox-browser-bridge`) or
  interactive user clarification.

## Privacy & Project Overrides

- A private/client repo can set `disabledProviders: [freeflow, google, kilo-anonymous]`
  in `<project>/.omp/config.yml` when its approved routes are OpenCode Go and
  local `llama-cpp`.
- Pass `--cwd "<project-dir>"` so OMP resolves the project's provider policy.

## Core Invocation Patterns

### 1. Standard Edit / Implementation Task

```bash
omp -p --no-session --cwd "<dir>" --auto-approve --max-time 10m \
  "<clear task with exact file paths, constraints, and verification command>"
```

- `-p` (`--print`): Non-interactive mode; processes the prompt and exits.
- `--no-session`: Ephemeral run; avoids writing one-off sessions to disk.
- `--auto-approve`: Skips interactive tool-approval prompts.
- `--max-time 10m`: Prevents hung runs (also supports `--max-cost <usd>`).
- Omit `--model` to use the configured `default` role and its fallbacks. Use
  `--model task` to start an offload on the free coding route.

### 2. Read-Only Exploration / Audit / Review

Restrict tools so `omp` cannot modify files:

```bash
omp -p --no-session --cwd "<dir>" \
  --no-lsp --tools "read,grep,glob,bash" \
  "<exploration or review prompt>"
```

Note: `--tools` accepts built-in tool names only; `find` is not a valid built-in
name, and on omp v19.8.14 pass `--no-lsp` alongside the restricted tool list for
compatibility (LSP stays disabled on offloaded runs).

For pure text/code generation with zero workspace access, pass `--no-tools`.

### 3. Model & Mode Selection

- **Fast / boilerplate**: `--thinking low` (or `--model smol`)
- **Deep debugging / architecture**: `--model slow` (or `--thinking max`)
- **Plan then cheap execute**: `--plan-yolo` (plans read-only, auto-approves,
  then switches to `smol` to implement)
- **Local model**: `--model llama-cpp/qwen35-4b-224k:low`. Add `--offline`
  and set `retry.modelFallback: false` in a config overlay to keep inference
  and its fallbacks on the local provider at `127.0.0.1:8080`.
- **Structured JSON result**: `--output-schema '<json-schema-or-path>'`

### 4. Parallel Subtasks

Two options:
1. **Inside `omp`**: `omp` has its own `task` tool (`maxConcurrency: 4` with
   isolation enabled in `config.yml`). Tell `omp` to split independent work
   across parallel subagents.
2. **Multiple `omp` processes**: Launch separate `omp -p --no-session` commands
   in parallel only when each targets **disjoint files** so edits do not collide.

### 5. Pass Context Files

Attach files directly with `@path/to/file` in the message arguments:

```bash
omp -p --no-session --cwd "<dir>" --auto-approve \
  @src/target.ts "Refactor ... and run pnpm typecheck"
```

## Verification Checklist (Mandatory)

1. Include the exact verification command (e.g., `pnpm typecheck`, `pytest`) in
   the `omp` prompt so `omp` self-verifies before exiting.
2. Check the exit code (`0` = success, `3` = `--max-cost` hit, `4` = schema
   violation).
3. After `omp` finishes, inspect `git status` / `git diff` and run final checks
   yourself before reporting results to the user.
