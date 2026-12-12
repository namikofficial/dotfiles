# Agent Context Plan — docs, AGENTS.md files, skills, and session hygiene

Status: **PROPOSAL — not implemented.** Written 2026-12-12 after a read-only audit
(scripted counts over saved sessions + per-repo doc inspection). Nothing in this
plan has been applied yet; each phase needs approval before it runs.

Extends `AGENT_HARNESS_AUDIT.md` (2026-09-22), which measured Codex/OpenCode and
fixed output caps there. That audit predates OMP (first sessions 2026-12-10) and
did not cover Claude, per-repo AGENTS.md quality, or cross-harness alignment.
This plan closes those gaps. Do not re-run the September fixes.

---

## 1. Decision summary

The recurring mistakes are mostly **not model mistakes**. They are missing-context
mistakes: facts that exist somewhere (a Codex memory note, a justfile, a README)
but are not in the layer the current harness actually loads. The fix is a
3-layer context system, each layer loaded only when relevant:

1. **Global bundle** (one canonical copy in `dotfiles/ai/system/`, symlinked into
   Claude, Codex, OpenCode, and OMP): user preferences, toolchain traps,
   verification vocabulary, repo map. Loaded every session, kept tiny.
2. **Per-repo `AGENTS.md` as a thin router** (≤120 lines): stack, exact commands,
   env-var *names*, ports, top gotchas, verify ladder, do-not-touch list, and
   pointers to deeper docs. Repos currently missing one get one; bloated ones shrink.
3. **Shared pattern docs** (`dotfiles/ai/patterns/`, linked — not loaded by
   default): the handful of workflows repeated across repos (pnpm/turbo,
   Expo+Android device loop, Docker databases, Rust verify). One copy, 3–6 line
   stubs per repo.

Plus two guards so it does not rot again: a **generated repo map** (built from
manifests, not hand-written) and a **drift checker** (every command named in an
AGENTS.md must exist in that repo's manifest).

Expected effect (estimate, to be measured per §13): ~3–5k fewer tokens per
session per repo from command/prose dedupe, plus elimination of the
rediscovery calls listed in §3. Identical intent to the September audit's pass
criterion: ≥25% fewer median tool calls with no increase in user corrections.

---

## 2. Evidence base

Counts below are from scripted streaming over session stores (no transcripts
reproduced). Regex/file-hit counts are directional, as in the September audit.

| Store | Sessions mined | Headline numbers |
|---|---|---|
| Codex (Sep audit, still the baseline) | 841 rollouts, 3.32 GB | Median 2.66M telemetry tokens/session; 553 compactions; 5,128 exact repeated commands; worst session 4,312 tool calls / 1,165 polls |
| Claude `~/.claude/projects` | 183 sessions, 1,876 user messages | 15,860 Bash calls vs 1,972 Reads; **510 tool errors in 106/183 sessions** (max 34 in one); 752 within-session exact repeated commands |
| OMP `~/.omp/agent/sessions` | 21 sessions (noxorigin 11, seo-marketing-automation 5, dotfiles 2, tmp 3) | Every sampled session opens with structure rediscovery; model-fallback churn re-sends full context per attempt |
| Codex Dec sample | newest 120 rollouts (Nov–Dec) | cwd mentions dominated by `noxorigin/noxorigin`, then `nox-rings`, `dotfiles`; also Antigravity swarm *worktrees* under `~/.gemini/...` — agents working in copies they did not choose |

Correction-shaped user messages in Claude (message count / sessions): "don't/stop/never" 328/108,
wrong/broken/error language 328/101, "again/already told you" 90/47, "always/remember" 76/42.
Many are the user re-stating standing preferences because the harness in use cannot see them (§3, M2).

Tool-error categories in Claude (of 510 errors): file/path not found 111, build/type/test
failure text 91, screenshot/browser timeout 29, adb/device 19, killed 9, command-not-found 7.

---

## 3. Mistake taxonomy — what goes wrong, why, and the exact fix

Each row names the missing layer. "Fix" is the artifact that should have prevented it.

| # | Mistake pattern | Evidence | Root cause | Fix |
|---|---|---|---|---|
| M1 | **Invented or wrong verification** — agent runs `gradlew test` and calls it verify, re-runs a 20–40 min suite, or recreates test suites deleted by decree | noxorigin AGENTS: "suites deleted 2026-10-30, do not recreate"; noxloops has no `lint`/`check` recipe so agents guess | No verify ladder in the loaded layer | Per-repo verify ladder with expected duration (§7 template); global tier rule |
| M2 | **Standing preferences restated every session** — "no narrations, just work", "never assume you are not being watched", "default always free" routing | 328 don't/stop messages / 108 sessions; sample prompts repeat the same SESSION_PROMPT preamble verbatim across sessions | Preferences live only in Codex memory (`memory_summary.md`, 32 KB); Claude/OMP/OpenCode see none of it | Canonical `USER_PROFILE.md` in global bundle (§5), symlinked everywhere |
| M3 | **Wrong repo root / wrong copy** — nested `noxorigin-website` vs sibling `noxorigin-docs`; two Gradle roots in noxloops (`android/` vs `.ai-studio/`); Antigravity swarm worktrees | OMP sessions probing `readlink -f`, searching for the website repo; Codex cwd in `~/.gemini/antigravity/worktrees/...` | No repo map in any loaded layer | Generated `REPO_MAP.md` (§6) + umbrella `noxorigin/AGENTS.md` |
| M4 | **Toolchain guessing** — pnpm 10 vs 11 across 6 repos, npm vs pnpm in trackMe, `adb: command not found` in non-login shells (7×; the 13× repeated `export PATH=.../Android/Sdk/platform-tools` workaround), emulator envs re-exported every session | Claude error categories; repeated-command table | Package-manager/version and shell-PATH traps documented nowhere shared | `ai/patterns/pnpm-turbo-monorepo.md`, `expo-android-dev.md` with exact exports; toolchain section in global bundle |
| M5 | **Stale-artifact debugging** — "form submit does nothing" because studio serves stale `dist/web`; diagnosing a build-age problem as a code bug | OMP seo sessions 2026-12-11 18:00 and 22:45 re-derive this same day twice | Runbook fact trapped in session memory | One gotcha line in seo `AGENTS.md`: "UI changes require `just build:web`; stale `dist/` looks like a code bug" |
| M6 | **Port/process re-derivation** — `EADDRINUSE` 3001/4311 re-solved per session; user asked to start services manually ("why do i have to start it please make it on demand") | 12 Codex rollouts carry the identical port fix note | Facts in Codex memory only, invisible to OMP/Claude | Port-owner table in `REPO_MAP.md`; per-repo "start/stop yourself, on demand" line |
| M7 | **Ad-hoc python-heredoc editing** — top repeated command in Claude is a python `edit()` heredoc (25×), plus variants per repo | Repeated-command table | No editing discipline in loaded instructions; heredocs fail silently on count mismatches | Global rule: use the harness edit tool with exact matches; never python/sed scripted edits |
| M8 | **Polling loops** — `until rg …; do sleep 5; done` repeated 52× across sessions; September worst case 1,165 polls | Claude repeated commands; Sep audit | No bounded-wait rule loaded in Claude/OMP | Global rule: bounded wait via harness wait mechanism, one check, stated timeout; never sleep-poll logs |
| M9 | **State loss on compaction** — 553 compactions (Sep); state lives in transcript, summary drops discovered facts, next turn re-reads | Sep audit; ≥2 compactions in single Claude sessions | No written handoff artifact | `STATE.md` ≤40 lines for long repos (§11); new session per task is cheaper than compaction |
| M10 | **Contradictory docs believed** — trackMe `CLAUDE.md` says sidebar nav, `AGENTS.md` says Stack/no sidebar; pmtc `package.json` description is pre-redesign fiction vs its AGENTS | RepoDocsAudit findings | Duplicate docs with no canonical-truth order; manifests not checked against AGENTS | Canonical-truth ordering line per repo; drift checker (§12); merge trackMe CLAUDE→AGENTS |
| M11 | **Env/secret rediscovery** — `.env` greps for `LOCAL_LLM_*`, `DATABASE_URL` defaults etc. every few sessions | OMP seo sessions | Var names not listed anywhere loaded; `.env.example` exists (noxorigin: 403 lines) but unreferenced | Names-only env table per repo AGENTS + `.env.example` pointer. Never values |
| M12 | **Device-loop waste** — `adb devices` empty → BLOCKED → next session repeats 5–15 probes; screenshot timeouts 29× | Claude errors; Sep audit (Maestro 9 ok / 36 fail lifetime) | "No device is normal" policy exists only as thrice-reworded memory prose | One canonical line: local gates first; one device probe; then stop and report BLOCKED |
| M13 | **Delegation/model churn** — subagents spawned with overlapping scope, fallback chains re-send full context on 400/429 | OMP subagent attempts today (3/3 hit fallback); Sep audit: 46 spawns in one Codex session | Four different delegation policies across harnesses | One global delegation rule (depth 1, scout-first, explicit file ownership); pin working models in OMP config instead of long fallback chains |

Cross-cutting observation: **the September audit's fixes (output caps, depth-1) were
applied to Codex/OpenCode only.** Claude and OMP never got them. Phase 1 (§13)
extends the same discipline to all four harnesses instead of inventing new rules.

---

## 4. Target architecture

```
dotfiles/ai/
├── system/            # GLOBAL layer — loaded every session, total budget < ~250 lines
│   ├── GLOBAL.md      # behaviour, edit/wait discipline, delegation, RTK stance
│   ├── VERIFICATION.md# one vocabulary + tier rules (replaces 3 divergent copies)
│   ├── TOOLCHAIN.md   # shell traps: PATH, absent tools, aliases, package managers
│   ├── REPO_MAP.md    # GENERATED (§6): path -> stack, commands, ports, env names
│   └── USER_PROFILE.md# stable preferences distilled from Codex memory_summary
├── patterns/          # SHARED layer — linked from repo AGENTS, loaded on demand
│   ├── pnpm-turbo-monorepo.md
│   ├── expo-android-dev.md
│   ├── android-gradle.md
│   ├── docker-dev-data.md
│   ├── rust-verify.md
│   ├── justfile-conventions.md
│   └── context-budget.md
└── skills/*.md        # flat notes -> promoted to real SKILL.md dirs (§9), else deleted

Per repo:  AGENTS.md  # ROUTER layer, <=120 lines, pointers only (§7)
           STATE.md   # long-running repos only, <=40 lines (§11)
```

Size budgets (enforced by §12 checker):

- Global bundle: ≤ ~250 lines total across the 5 files. Codex already caps
  combined project docs at 16 KiB (`project_doc_max_bytes`); stay well under.
- Per-repo AGENTS.md: ≤120 lines. Current offenders: noxorigin-website 328,
  trackMe CLAUDE 344 (duplicate), dotfiles README 605 (history, move out).
- Skill descriptions: one line each; the always-loaded description tax is real
  (~3k tokens for Claude's 61 skills). Curate, don't accumulate.

---

## 5. Global bundle specification (Phase 1)

One canonical home: `dotfiles/ai/system/`. Today that directory holds
`GLOBAL_SYSTEM.md`, `USER_PROFILE.md` (stale, 12 lines, mentions only NoxCRM),
`NOXORIGIN_SYSTEM.md` (OpenCode `/ui` only), and two templates — 1 of 5 wired
to anything. This plan replaces it with the five files in §4.

Decisions baked in (change before implementing if you disagree):

- **RTK stance, stated once:** use `rtk` for noisy command output (git status,
  logs, test suites); raw commands when exact bytes matter. This resolves the
  current contradiction (mandatory in Claude's CLAUDE.md, "optional" in Codex
  AGENTS, mandatory in the orphaned `~/.codex/RTK.md` which nothing loads —
  fold it in or delete it; do not leave it as a landmine).
- **Verification vocabulary, stated once:** `OBSERVED / NOT_CONFIGURED /
  UNVERIFIED / BLOCKED / RECOMMENDED` (Claude's set — the most expressive) with
  OpenCode's tier idea (cheap → full) as the selection rule.
- **Edit/wait discipline (M7/M8):** harness edit tool only, no python/sed
  scripted edits; bounded waits only, no sleep-poll loops; batch independent
  reads; cap output.
- **Delegation:** depth 1; scout first for unknown locations; one owner per
  file; never spawn to announce or duplicate.
- **Preferences:** distil the *stable* half of `~/.codex/memories/memory_summary.md`
  (32 KB) into `USER_PROFILE.md` (~1 page). Episodic memory stays per-harness (§10).

Wiring (reversible, all links point into dotfiles git):

| Harness | Mechanism | Notes |
|---|---|---|
| Claude | `~/.claude/CLAUDE.md` → bundle entry (already a dotfiles symlink via `setup/bootstrap.sh`) | Avoid `@import` — `hasClaudeMdExternalIncludesApproved:false` prompts |
| Codex | `~/.codex/AGENTS.md` → symlink to bundle (mirror bootstrap pattern); fold/delete `RTK.md` | Currently an untracked hand-written file — biggest drift risk today |
| OpenCode | `instructions[]` already reads dotfiles paths; point it at the bundle (2 files not 4); delete/replace 0-byte `~/.config/opencode/AGENTS.md` | |
| OMP | `~/.omp/agent/AGENTS.md` → bundle (main sessions); `~/.omp/agent/RULES.md` → short hard-rules file (survives into subagents, which drop AGENTS.md) | OMP today has **zero** user-authored global instructions |

Guard: extend `setup/test-ai-config.sh` (or add `setup/check-ai-config.sh`) to
assert all symlinks resolve and bundle size is under budget. A bad global edit
then fails loudly instead of silently degrading all four harnesses.

Secrets hygiene is **separate and optional**: one plaintext API key currently
sits in `~/.claude/settings.json:env` outside sops. Move to sops/`environment.d`
and rotate. Not recorded in this doc, by design.

---

## 6. Generated repo map (the anti-rot core)

`REPO_MAP.md` is the single highest-value artifact: it kills M3/M4/M6/M11-class
rediscovery in every harness. It must be **generated from manifests**, because a
hand-written map is stale within a month (Claude's CLAUDE.md lists 4 project
roots; Codex `config.toml` trusts 33 paths; noxorigin has 17 subrepos).

Generator: `dotfiles/ai/scripts/gen-repo-map.py` (stdlib only, read-only).
For each repo under `~/Documents/code` (depth ≤3, has `.git` or manifest):

- path, stack (from manifest types: package.json / Cargo.toml / gradle / Godot),
  package manager **and pinned version** (`packageManager`, `.nvmrc`, corepack),
- canonical commands if present (`dev/build/test/lint/typecheck/check` from
  package.json scripts, else justfile/Makefile recipe names),
- ports referenced in compose/justfile (names/numbers only),
- env file names present (`.env`, `.env.example`) — names only, never values,
- AGENTS.md present? lines? docs/ present?

Output: one markdown table, ~60 lines for current repo count. Regenerate:
on demand, and after adding/removing a repo or changing a manifest. The global
bundle links to it; per-repo AGENTS.md files do **not** copy it.

Known rows the generator must surface (from audit): pnpm 10.33.2 vs pnpm 11.5.1/11.20
split, `nox-origin` umbrella subrepos without AGENTS (7), repos with no
verification script at all (`healing-tuch`, `nox-factory`, `nox-browser-bridge`
lint/typecheck, `seo` lint, `dotfiles` clippy, `nox-rings` lint).

---

## 7. Per-repo AGENTS.md standard

Target: a **router**, not documentation. ≤120 lines, pointers to truth, never
copies of README/docs prose. Template in Appendix A. Required sections:

1. One-line stack + canonical-truth order ("PRODUCT.md → DESIGN.md → …; grep
   big docs, never cat them whole" where specs are huge — noxloops PROJECT.md
   is 116 KB, noxplay SPEC.md 64 KB).
2. Exact commands (verified against manifest/justfile): install, dev, build,
   test, lint, typecheck, and the repo's **verify ladder with expected duration**.
3. Env contract: names only + `.env.example` pointer + which keys are required
   to boot.
4. Ports & processes: who owns which port, start/stop commands, on-demand rule.
5. Top-5 gotchas (the M5/M6/M12 class facts for that repo).
6. Do-not-touch / do-not-run: deleted suites, destructive recipes, generated dirs.
7. Device/browser policy for that repo (probe once, then BLOCKED).

Per-repo actions from the audit (P0 = create, P1 = expand, P2 = trim/dedupe,
— = leave alone):

| Repo | AGENTS today | Action | Biggest missing fact |
|---|---|---|---|
| `noxorigin/` (umbrella, 17 subrepos) | none, zero markdown | **P0 create** | Which dirs are independent git repos; shared conventions |
| `noxorigin/seo-marketing-automation` | none (README 30 lines) | **P0 create** | `just check` is the gate; stale `dist/web`; studio port 4311 on-demand; LLM env names |
| `noxorigin/noxorigin-docs` | none (README 13) | **P0 create** | Content is generated: `pnpm sync` before any PR, never author here |
| `noxorigin/nox-game-kit` | none, no README | **P0 create** (+README stub) | Only `spec.md` + `studio.toml` exist; no run path known |
| `ai` | none (README 174) | **P0 create** | `lint` = biome; `test:fast` vs `test:integration`; most of 19 docs are proposals, not state |
| `noxorigin/noxorigin` | 43 lines, no README | **P1 expand to ~120** | Stack map, boot path (`just up` control plane), which of 403 `.env.example` keys are required, deploy via SOPS envs |
| `threadhawk` | 44 lines | **P1 expand** | `.env.example` key groups (JWT/AI), `db:migrate`, `docker:dev` |
| `healing-tuch` | none (README ok) | **P1 stub** | PLAN §1 baseline numbers are the only permitted source for copy |
| `noxorigin-website` | 328 lines + README dup | **P2 trim to ~120** | Move registries to `docs/agent/`; AGENTS keeps rules + command order only |
| `trackMe` | AGENTS 129 + CLAUDE 344, contradictory | **P2 merge** | Delete CLAUDE.md (or generate from AGENTS); document `just up` (DB+tunnel), not just npm scripts |
| `dotfiles` | AGENTS 69 + nested, README 605 | **P2 trim README** | Split shell-redesign history into existing `docs/`; name `zshrc`/`aliases.zsh` entry points in AGENTS |
| `author-clipboard` | 144 lines | **P2 fix** | `verify` uses `fmt-check`, not `fmt` (mutating) — wording trap |
| `pmtc/pmtc-website` | 70 lines | **P2 fix manifest** | `package.json` description is pre-redesign fiction contradicting AGENTS:8 |
| `noxloops` | 147 lines, verified accurate | — leave | Add env section when convenient; warn about two Gradle roots |
| `noxplay` | 100 lines, verified | — leave | Add one line: root `pnpm check` exists |
| `nox-browser-bridge` | 63 lines, verified, docs split ×4 | — leave | Add one line: `pnpm build` before daemon/extension |

Subrepos under `noxorigin/` also lacking AGENTS: `nox-rings`, `nox-namik-sales`,
`noxorigin-echo-vault`, `noxorigin-molt` — P0/P1 by activity, or one line each
in the umbrella map if dormant. Decide per repo; do not boilerplate all 17.

---

## 8. Shared pattern docs (`dotfiles/ai/patterns/`)

Plain markdown, linked from the global bundle and repo stubs — **not skills**,
so they cost zero tokens until opened. Each ≤~120 lines, commands copied from
real manifests (verify before writing):

| Doc | Covers | Repos |
|---|---|---|
| `pnpm-turbo-monorepo.md` | frozen install, filter syntax, turbo tasks, **pnpm 10 vs 11 table + corepack note** | noxorigin, noxplay, seo, ai, threadhawk, website |
| `expo-android-dev.md` | Metro **once** on :8081, `EXPO_NO_METRO_WORKSPACE_ROOT=1`, `adb reverse`, PATH export for non-login shells, AVD/port table, "no device = stop at local gates" | noxorigin app, noxplay mobile, trackMe frontend |
| `android-gradle.md` | `ANDROID_HOME` derivation, assemble/test/connected commands, module layout | noxloops, nox-rings, noxorigin android |
| `docker-dev-data.md` | compose up, migrate, **shared container-name collision** (`noxorigin-postgres-1` across repos) | seo, noxorigin, noxplay, ai |
| `rust-verify.md` | `fmt --check`, clippy `-D warnings`, test — plus the missing-recipe gaps to add | author-clipboard, dotfiles, noxloops/engine |
| `justfile-conventions.md` | `just --list` first, `set dotenv-load`, recipe groups | 8+ repos use just as the human interface |
| `context-budget.md` | load ≤2 canonical files, grep the rest, never cat a spec; STATE.md rule | all large-spec repos |

Also fix actual gaps the audit found, not just docs: add `lint`/`check` recipes
where missing (`dotfiles` clippy, `noxloops` check, `seo` lint, `bridge`
lint/typecheck). An AGENTS.md cannot document a command that does not exist.

---

## 9. Skills policy

Current state: ~1,500 skills in `~/.config/opencode/skill-libraries` loaded by
**nothing** and ~3 months stale; ~50 marketing skills duplicated in
`~/.claude/skills` (61) and `~/.codex/skills` (59); 7 shared in `~/.agents/skills`
(6 Expo + find-skills — the only working shared root); 8 flat notes in
`dotfiles/ai/skills/*.md` linked to a path no harness reads.

Policy:

1. **One shared root:** `~/.agents/skills/` (already symlinked by
   `dotfiles/setup/normalize-links.sh`). Curate into it; delete per-harness
   duplicates. Codex `.system/` skills stay untouched (managed).
2. **Promote the flat notes** that match real stacks into proper `SKILL.md`
   dirs: android-release, react-native-debug, postgres-query-debug,
   hyprland-debug. One-line descriptions (description tokens are per-session tax).
3. **Salvage then prune** `skill-libraries`: promote the 10–15 relevant ones
   (rust-pro, typescript-pro, mobile…) into the shared root, then delete/archive
   the rest. Do not leave 1,500 unreferenced skills as a false sense of coverage.
4. **New skills only for repeatable procedures** with a trigger phrase:
   candidates are `expo-android-device-loop` and `session-handoff`. Everything
   else belongs in pattern docs (§8) or repo AGENTS (§7).
5. Zero skills today for Rust workspace, just, Hyprland, NoxOrigin itself —
   that gap is filled by §7/§8, not by inventing a skill per repo.

---

## 10. Memory policy

Do **not** try to unify the stores — SQLite vs markdown with different lifecycles
is a proven swamp. Use one-way flow:

- **Stable preferences** → `USER_PROFILE.md` (global bundle, §5). Source: Codex
  `memory_summary.md`. This is the only memory every harness must share.
- **Episodic/project facts** → stay per-harness/per-project (OMP mnemopi banks
  per project already exist; Codex memories likewise). Claude's AutoMem prose
  blocks — the same facts reworded 3× across 152/183 sessions — should be
  deleted and replaced by one pointer line to the repo AGENTS/pattern doc.
- **Promote, don't recall:** any fact an agent has needed 3+ times (port owners,
  stale-dist, adb PATH) gets promoted into AGENTS/patterns, where it loads cheap
  and identically everywhere, instead of living in a recalled memory blob.

---

## 11. Session hygiene + STATE.md

From M7/M8/M9 and the September baseline:

- Fresh session per task. A long transcript re-sends accumulated context every
  step; compaction is not a checkpoint, it is where state goes to be lost.
- Long-running repos (noxorigin/noxorigin, seo, noxloops, noxplay) keep
  `STATE.md` ≤40 lines: goal, branch, done, next, blockers, last verification +
  date, ports/processes left running. Update at handoff and whenever a session
  passes ~60k tokens. This replaces re-reading 1,093-line progress ledgers.
- Bounded waits only (M8); batch independent reads/searches in one block;
  never re-read a file whose state has not changed (5,128 exact repeated
  commands in the Sep baseline are exactly this).
- Stop at BLOCKED after one honest device/browser probe (M12); report, don't loop.

---

## 12. Drift checker (so this plan does not rot)

`dotfiles/ai/scripts/check-agent-docs.py` (or extend `setup/test-ai-config.sh`):

1. Symlinks in §5 resolve; global bundle under size budget; repo AGENTS ≤120 lines.
2. Every `pnpm <script>`, `just <recipe>`, `cargo <cmd>` named in an AGENTS.md
   exists in that repo's `package.json` scripts / justfile / Makefile. (Catches
   the author-clipboard `fmt` trap and pmtc-class contradictions mechanically.)
3. Manifest `packageManager`/engines match what REPO_MAP generated last run.
4. No secret-shaped strings (`KEY=`, `token`, age keys) in AGENTS.md/global files.

Plus one global rule in `GLOBAL.md`: *changing scripts/justfile/manifests means
updating that repo's AGENTS.md in the same change.* Docs drift is a process
failure; the checker makes it visible, the rule makes it someone's job.

---

## 13. Phased rollout (each phase independently revertible)

| Phase | Work | Touches | Risk | Verify |
|---|---|---|---|---|
| 0 | Capture baselines: re-run §2 counts as scripts saved in dotfiles; record median tool calls/session per repo from OMP `stats.db` + Codex telemetry | new scripts only | none | numbers match §2 |
| 1 | Global bundle + symlinks all 4 harnesses + `check-ai-config` guard (§5) | dotfiles, `~/.codex/AGENTS.md`, OMP agent dir | medium — one bad edit hits all harnesses; mitigated by git in dotfiles + checker | fresh session in each harness shows same rules; checker passes |
| 2 | P0/P1 repo AGENTS (§7) + umbrella map | 8 repos | low | checker §12 passes; 1 test task per repo |
| 3 | Dedupe: trackMe merge, website trim, dotfiles README split, pmtc/author-clipboard fixes | 4 repos | low-medium — move, don't delete, normative text | diff review; commands still resolve |
| 4 | Pattern docs (§8) + missing lint/check recipes + skills curation (§9) | dotfiles, several repos | low | each pattern command exists in ≥1 real manifest |
| 5 | STATE.md for 4 long repos (§11) + drift checker wired into bootstrap tests (§12) | dotfiles + 4 repos | low | checker in `test-ai-config.sh` |

Pause point after Phase 1+2 for review is recommended: harness wiring is the
only step that can break sessions globally, and it should be eyeballed in a
real session per harness before repo docs multiply.

**Secrets note:** Phase 1 optionally includes moving the plaintext key out of
`~/.claude/settings.json` (§5). Separate commit, your call.

---

## 14. Measurement

Re-run the September experiment design on the next 20 completed tasks per
harness and compare by task class: tool calls, steps, failed calls, child
sessions, large outputs, compactions, user corrections reopened. Pass = ≥25%
fewer median tool/step calls, no increase in corrections or missing
risk-appropriate validation. Baselines: Sep audit (Codex/OpenCode) and §2
counts here (Claude/OMP). Save the mining scripts from Phase 0 so the
before/after comparison is apples-to-apples — the September numbers came from
scripts that were not kept.

---

## 15. Explicit non-goals

- No unified memory store across harnesses (§10).
- No secret values in AGENTS.md, patterns, REPO_MAP, or STATE.md — names only.
- No skill per repo; no loading whole specs (116 KB PROJECT.md class files are
  grep sources, not context).
- No new docs/ sprawl per repo beyond pointers from AGENTS.md.
- No touching Codex `.system/` skills or harness-managed config.

## 16. Open decisions (needed before Phase 1)

1. RTK stance as in §5 (prefer-for-noisy, raw-for-exact) — or mandatory/optional?
2. Symlink-global acceptable, given one bad edit degrades all harnesses
   (mitigation: checker + git revert)? Alternative: copy per harness + checker
   diffing the copies (more maintenance, safer blast radius).
3. Delete/archive `skill-libraries` after salvage (§9.3)?
4. Split `dotfiles/README.md` (605 lines) history into `docs/` (Phase 3)?
5. Rotate/move the plaintext key in Claude settings (§5)?

---

## Appendix A — AGENTS.md template (per repo)

```markdown
# <Repo> — agent guide
<one line: stack + what it is>

Canonical truth, in order: <file1> (what), <file2> (design), <file3> (state).
Big docs are grep sources — never cat whole: <path> (<N> KB).

## Commands (verified against <manifest/justfile>)
- Install: …   Dev: …   Build: …   Test: …   Lint: …   Typecheck: …
- Verify ladder: <cheap> (<1 min>) -> <full> (~<N> min). <gate name> is the gate.

## Env (names only)
Required to boot: <KEYS…> — see .env.example. <gotcha>

## Ports & processes
<port: owner, start/stop command, on-demand rule>

## Gotchas (top 5)
1. …

## Do not touch / do not run
- …

## Device/browser
<probe-once policy for this repo>
Progress lives in STATE.md — read it first, update it at handoff.
```

## Appendix B — Audit trail

- Session mining: Claude 183 files scripted (tool-use/error/repeat/correction
  counts, §2–§3); Codex newest 120 rollouts sampled by cwd + error lines;
  OMP 21 sessions read (structure + first prompts). Regex counts are
  directional; duplicates from re-injected prompts inflate some correction
  counts — treat as lower-bound signals, not exact rates.
- Repo audit: 16 targets read (AGENTS/README/docs line counts, commands
  cross-checked against package.json/justfile/Makefile/turbo.json).
- Global audit: Claude/Codex/OpenCode/OMP config instruction files, skill
  stores, memory stores inventoried; secret values not recorded.
- Prior baseline: `docs/AGENT_HARNESS_AUDIT.md` (2026-09-22) — Codex/OpenCode
  telemetry quoted in §2/§3 belongs to that audit.
