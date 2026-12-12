# Pattern: justfile conventions

Used as the human interface in: noxorigin (+ most siblings), seo,
noxloops, trackMe, author-clipboard, nox-rings and other Godot repos.

## Rules for agents

- **First move in a just repo:** `just --list` (or bare `just` — the
  `default` recipe conventionally lists). Never invent commands that a
  recipe may already wrap.
- `set dotenv-load` is common: recipes implicitly load `.env`. Never
  print env from a recipe debugging session (`just --dry-run` shows
  commands without executing; values stay in the file).
- Recipes with `*flags` args (trackMe `just up -t`) — read the recipe
  body for accepted flags before passing any.
- Destructive recipes must be gated and stated in AGENTS.md
  (trackMe `db-sync-prod-to-staging` requires `--yes` +
  `ALLOW_DESTRUCTIVE_DB=1`). If a recipe can delete/publish/overwrite
  and AGENTS.md doesn't say so, read its body first and treat as gated.
- Adding a recipe: group/description comment style follows the file;
  name verbs plainly (`build`, `test`, `check`); a `check` recipe
  should run the repo's real fast gate, not alias `verify-full`.

## In dotfiles itself

The build system is **Make**, not just (`make build|test|clippy`).
Don't add justfiles to dotfiles; don't run `just` there expecting recipes.
