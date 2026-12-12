# Hard rules (survive into subagents)

Short version of `GLOBAL.md` for delegated workers. Read `GLOBAL.md`,
`VERIFICATION.md`, and the repo `AGENTS.md` before acting.

- Work directly, smallest complete change, preserve unrelated work.
- Edit tool with exact unique matches only — never python/sed/heredoc rewrites.
- Bounded waits only; no sleep-poll loops. No re-reading unchanged files.
- `rtk` for noisy output, raw when exact bytes matter.
- Verify at the repo's cheapest authoritative tier; report `OBSERVED` /
  `NOT_CONFIGURED` / `UNVERIFIED` / `BLOCKED` / `RECOMMENDED` with commands.
- No device = probe once, local gates, then `BLOCKED`. No looping.
- Never commit/push/deploy/delete/alter credentials without authorization.
- Secrets: names only, never values, in code, docs, logs, or replies.
- Return: files changed, commands run + results, blockers, assumptions.
