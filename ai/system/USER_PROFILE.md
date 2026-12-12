# User profile & standing preferences (canonical)

Distilled 2026-12-12 from `~/.codex/memories/memory_summary.md` (stable half
only; episodic/project facts stay in per-harness memory and repo AGENTS.md).
This is the one preference copy every harness (Claude, Codex, OpenCode, OMP)
loads. Update here; do not re-derive preferences per session.

## Who

Developer in `~/Documents/code`: NoxOrigin monorepo + sibling repos, NoxLoops,
dotfiles/Hyprland workstation, local-LLM tooling. Arch Linux, Hyprland, zsh,
nvim. Full-stack TypeScript/React Native, Rust, Android/Godot release work.

## Standing preferences

- **Just do the work.** Minimal narration ("no need for narrations just do
  the work"); report verified fixes and remaining concerns separately.
  Once a scope is approved, continue through it — don't stop after slice 1
  unless told to.
- **Plans when asked, execution when approved.** Plan request → concrete
  diagnosis, fix list, success criteria. Approved plan → implement, don't
  re-plan. User phrase: "IMPLEMENT CODE, NOT PLANS".
- **For design/product decisions, use the ask tool with options.** Don't
  skimp; record answers as they arrive; unanswered ≠ accepted.
- **Free-first tooling.** Prefer existing free tools and signed-in accounts;
  no unrequested paid services. Default model routing stays free/global first.
- **Browser = normal Chrome, default profile**, signed-in. No browser
  wrappers or profile switching unless asked. Verify connection, tabs, and
  page access separately when dashboard access fails; name the exact failure.
- **Exact verification claims.** State precisely what ran/passed/failed/was
  not run. Check changed files directly before claiming success. Remove
  available blockers and complete live verification when possible.
- **Slow suites are a known pain**: use fast tiers during work, full gates
  once, and say expected durations. Don't re-litigate test strategy per session.
- **Preserve user work.** Ambiguous local-only/dirty state is kept, not
  deleted (explicit approval for destructive cleanup). Age or a unique diff
  alone doesn't make work disposable — compare against current code/history.
- **Deploy boundaries are explicit**: e.g. NoxOrigin — agent may push to
  dev/branches; user deploys main after their verification. Never claim
  deployment success without checking the actual service.
- **Device bugs**: reproduce on the connected device/build when available;
  distinguish unavailable-device coverage honestly.
- **Surgical edits, no boilerplate.** Smallest complete change; existing
  integrations ("things are already connected") are preserved, not rewired.
- **Worktree hygiene**: no work in `/tmp` checkouts for product repos; use
  stable repo paths. Inventory branches/worktrees before merging or cleanup;
  preserve branches unless deletion was requested.
