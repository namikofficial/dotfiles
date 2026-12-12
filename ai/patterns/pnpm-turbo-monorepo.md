# Pattern: pnpm + turbo monorepo

Applies to: `noxorigin/noxorigin`, `noxplay`, `threadhawk`,
`noxorigin-website`, `ai` (no turbo), `seo-marketing-automation` (no turbo).
Per-repo AGENTS.md overrides this file where they differ.

## Pins differ — always check first

| Pin | Repos (from REPO_MAP / packageManager) |
|---|---|
| `pnpm@10.33.2` | noxplay, threadhawk, noxorigin-website, ai, seo-marketing-automation |
| `pnpm@11.20.0` | noxorigin/noxorigin, pmtc-website, noxplate |
| `pnpm@11.5.1` | noxorigin-docs, archive nox-billings |
| `pnpm@10.11.0` | nox-tickets |

Use corepack/the repo pin (`corepack enable` or the pinned binary);
pnpm 10 vs 11 changes lockfile behaviour and will fail or rewrite
`pnpm-lock.yaml` wrongly. Node engines likewise per repo
(`>=24 <25` for noxorigin/docs, `>=24` threadhawk/noxplay,
Node 22 website/pmtc `>=22.22.0`). Read `packageManager` + `engines`
before installing — `REPO_MAP.md` lists them.

## Canonical commands

```sh
pnpm install --frozen-lockfile
pnpm <script>                 # root scripts
pnpm --filter <pkg> <script>  # one package: lint|typecheck|test|build
pnpm -r <script>              # recursive where the repo defines it
turbo run <task>              # only where turbo.json exists
```

- Root `check`/`check:all`/`verify:*` scripts are **repo-specific**:
  read the repo AGENTS.md ladder; never transplant a sibling's gate.
- Turbo `globalEnv`/`globalPassThroughEnv` allowlists matter: a var
  missing there silently disappears in turbo-run tasks (noxorigin
  `turbo.json` is the worked example).
- Pre-commit/pre-push hooks in some repos run the full gate — check
  root `package.json` `simple-git-hooks`/husky before bypassing.

## Stub (3–6 lines in repo AGENTS.md)

```markdown
pnpm: <pin> (corepack). Install --frozen-lockfile.
Gate: <exact ladder>. Turbo: <yes/no, config path>.
```
