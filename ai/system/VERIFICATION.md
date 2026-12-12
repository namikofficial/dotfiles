# Verification policy (canonical detail)

Companion to `GLOBAL.md` §Verification. Read before claiming anything verified.

## Vocabulary (use exactly these)

- `OBSERVED` — ran it, saw the result; state command + exit/result.
- `NOT_CONFIGURED` — repo has no such check/script; name the missing gate.
- `UNVERIFIED` — exists but was not run; say why.
- `BLOCKED` — attempted, prevented by a named external state (no device,
  service down, permission); state the exact failed operation.
- `RECOMMENDED` — suggested next check/action, not performed.

## Tier rule

1. Cheapest authoritative tier first: changed-file checks, unit tests,
   typecheck/lint for touched packages.
2. Escalate only when the changed surface requires it (integration, browser,
   device, release). State the tier chosen and why.
3. Never rerun a passing check without relevant edits. Never call a partial
   test (e.g. `gradlew test` alone) a full verify.
4. Report expected duration when a suite is slow; use the repo's fast tier
   during implementation and the full gate once at integration.

## Per-surface rules

- **Code change:** run the repo AGENTS.md verify ladder for the touched area.
  If AGENTS.md names no ladder, run the manifest's closest existing
  lint/typecheck/test and report the gap as `NOT_CONFIGURED` for the rest.
- **Web/UI:** build first (stale `dist/` mimics code bugs), then focused
  tests, then one browser pass on the changed journey if available.
- **Android/device:** host-side gates first (unit/lint/screenshot). One
  device/emulator probe; if unavailable, stop at `BLOCKED` — do not loop.
  Real hardware/lab verification is opt-in unless the task says so.
- **Database/infra:** `docker compose config` plus the repo's migrate/doctor
  recipe where one exists; check container identity before assuming a fresh DB.
- **Docs/config-only change:** run the relevant checker (e.g.
  `setup/check-ai-config.sh`, `setup/test-ai-config.sh` in dotfiles) and
  `git diff --check`. That is the whole verification — do not invent suites.

## Evidence rules

- A build/startup passing proves build/startup only — not runtime behaviour.
- Quote exact commands and results; separate observed facts from assumptions.
- Failed checks: follow to cause, change hypothesis, retry deliberately.
  Blind retries of the same failing command are prohibited.
