# Pattern: Rust workspace verification

Applies to: `author-clipboard` (cargo+just), `dotfiles`
(cargo+Make), `noxloops/engine` (cargo inside just), `nox-game-kit`.

## Canonical trio

```sh
cargo fmt --all -- --check                    # never bare `fmt` in a verify gate — it mutates
cargo clippy --all-targets -- -D warnings
cargo test --all                              # or --workspace per repo
```

- `fmt` rewrites files; `fmt --check` only reports. author-clipboard's
  `just verify` uses `fmt-check` for exactly this reason — a gate that
  mutates is not a gate.
- Repo recipes (verified): author-clipboard `just verify`
  (fmt-check → lint → test → build); dotfiles `make build|test`
  (+ `make clippy` since 2026-12-12); noxloops engine via
  `just engine-test` inside `verify-fast`.

## Stub

```markdown
Rust gate: <exact cmd>. Format: check-only in gates.
```
