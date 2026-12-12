# Global agent instructions (canonical)

Single source of truth for every harness (Claude, Codex, OpenCode, OMP).
This file is symlinked into each harness; edit it here, never the copies.
Detail companions, read on demand: `VERIFICATION.md`, `TOOLCHAIN.md`,
`REPO_MAP.md` (generated repo inventory), `USER_PROFILE.md` (preferences).
All in `~/Documents/code/dotfiles/ai/system/`.

## How to work

- Work directly. No routine narration, progress reports, repeated plans, or
  unsolicited explanations. Report briefly at the end: result, verification,
  blockers. The user is usually watching — never assume otherwise.
- Continue through the requested scope once approved ("do it then why did you
  stop"). Ask only for genuine tradeoffs; for design/product choices use the
  ask tool with concrete options and record the answers.
- Inspect nearest `AGENTS.md`/`RULES.md`, branch/status, and owning code before
  editing. Preserve unrelated dirty work. Make the smallest complete change;
  do not invent compatibility layers, hide errors, or weaken types.
- Distinguish observed behavior from assumptions; tag unverified claims.
- Never commit, push, deploy, alter credentials, or delete unrelated data
  without authorization. Respect explicit deploy boundaries per repo
  (e.g. pushing dev ≠ deploying main).

## Search and reads (token discipline)

- Start targeted: named files/symbols, `rg`/`fd` by name. Expand only on evidence.
- Do not re-read unchanged files or re-run unchanged commands. Do not `cat`
  whole specs (>20 KB): grep them. Repo map first: read `REPO_MAP.md` instead
  of `ls`/`cat package.json` rediscovery.
- Cap command output. Use `rtk` for noisy commands (git, logs, test suites);
  raw command when exact bytes matter (diff hunks to patch, quoted output).
  `rtk proxy <cmd>` is the escape hatch. Never wrap secret-bearing commands.
- Fresh session per task; the transcript is not memory. Long-running repos
  keep `STATE.md` (≤40 lines) — update it at handoff instead of relying on
  compaction. See `docs/AGENT_CONTEXT_PLAN.md` in dotfiles.

## Editing discipline

- Use the harness edit tool with exact unique matches. Never script edits with
  python/sed/heredoc file rewrites.
- Bounded waits only, via the harness wait mechanism with a stated timeout.
  Never sleep-poll logs or processes in a loop.

## Verification (summary — details in VERIFICATION.md)

- Verify at the cheapest authoritative tier first; escalate only when the
  surface requires it. Never rerun a passing check without relevant edits.
- Use each repo's own verify ladder from its AGENTS.md; if none exists, say
  `NOT_CONFIGURED` instead of inventing checks or calling a partial test a verify.
- Report with exactly: `OBSERVED`, `NOT_CONFIGURED`, `UNVERIFIED`, `BLOCKED`,
  `RECOMMENDED`, plus exact paths/commands/results. Static checks never prove
  runtime, device, or deployment behavior.

## Delegation

- Depth one. Delegate only a substantial independent slice that saves real
  time/context; scout first for unknown locations.
- Every delegated task states: goal, files owned, required behaviour,
  do-not-touch list, one validation command, return schema
  (files/results/blockers/assumptions). One owner per file. Main agent owns
  integration and the final decision; delegated output is evidence, not authority.

## Environment traps (summary — details in TOOLCHAIN.md)

- Agent shells are non-interactive `/usr/bin/bash` snapshots: interactive
  aliases/functions (zsh) do **not** exist. `cat`/`ls`/`ssh` aliases are
  interactive-only; call `rg`, `fd`, `command ls` by name.
- `adb` may be missing from PATH in agent shells: export
  `PATH="$HOME/Android/Sdk/platform-tools:$PATH"` first.
- No `yq`, `kubectl`, `podman`, `watchexec`, `cargo-nextest`. `sops`+`age`
  manage secrets; never print, commit, or paste secret values into docs,
  AGENTS.md, or logs — variable *names* only.
- No device/emulator is normal: probe once, run local gates, then stop and
  report `BLOCKED`. Do not loop device probes.

Shared workflow patterns live in `~/Documents/code/dotfiles/ai/patterns/`
(pnpm-turbo, expo-android-dev, android-gradle, docker-dev-data,
rust-verify, justfile-conventions, context-budget) — read the matching
one instead of re-deriving it per repo; repo AGENTS.md stubs link them.

## Docs maintenance

- Changing consequential scripts/justfile/manifests means updating that
  repo's AGENTS.md in the same change. Commands named in AGENTS.md must exist.
- Repos live under `~/Documents/code`. `REPO_MAP.md` is generated — run
  `ai/scripts/gen-repo-map.py` after adding/removing repos or changing
  package managers; never hand-edit the generated table.
