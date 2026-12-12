# Pattern: context budget & where truth lives

Applies everywhere; load-bearing in repos with huge specs:
noxloops `PROJECT.md` (116 KB), noxplay `SPEC.md` (64 KB),
noxorigin product trackers (90 KB+ class), trackMe docs sprawl.

## Rules

1. Load **at most 2 canonical files** per task (the repo AGENTS.md names
   them and their order). Everything else is grep-on-demand.
2. **Never cat a spec whole.** Search headings/keywords (`rg -n`),
   read the matched ranges. A 29k-token spec read rarely changes the diff.
3. History ≠ truth: dated audits, old plans, and deleted-direction docs
   (trackMe former CLAUDE.md, website historical docs) describe what
   *was*, registries/source describe what *is*. AGENTS.md states which
   files are canonical per repo — follow that order.
4. Long-running work keeps `STATE.md` (≤40 lines): goal, branch, done,
   next, blockers, last verification + date. Read it at session start
   instead of re-reading ledgers or relying on compaction summaries.
5. New session per task beats a compacted old one: accumulated context
   is re-sent every step, and compaction drops discovered state.

## Stub (3 lines in repo AGENTS.md)

```markdown
Canonical truth: <file1> → <file2>. Big docs (grep, don't cat): <paths>.
Progress: STATE.md.
```
