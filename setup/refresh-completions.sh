#!/usr/bin/env bash
set -euo pipefail

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/zsh/completions"
mkdir -p "$CACHE_DIR"

# Generate one completion script into the zsh fpath cache. Missing tools and
# failing generators are skipped so a minimal workstation still bootstraps.
generate_completion() {
  local name="$1"
  shift
  local tmp="$CACHE_DIR/._${name}.tmp.$$"
  if "$@" >"$tmp" 2>/dev/null && [[ -s "$tmp" ]]; then
    mv -f "$tmp" "$CACHE_DIR/_$name"
    return 0
  fi
  rm -f "$tmp"
  return 1
}

refresh_completion() {
  local name="$1"
  if generate_completion "$@"; then
    printf 'completion refreshed: %s\n' "$name"
  else
    printf 'completion skipped: %s\n' "$name"
  fi
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
if command -v noxctl >/dev/null 2>&1; then
  noxctl_bin="$(command -v noxctl)"
elif [[ -x "$HOME/.local/bin/noxctl" ]]; then
  noxctl_bin="$HOME/.local/bin/noxctl"
elif [[ -x "$REPO_DIR/target/release/noxctl" ]]; then
  noxctl_bin="$REPO_DIR/target/release/noxctl"
elif [[ -x "$REPO_DIR/target/debug/noxctl" ]]; then
  noxctl_bin="$REPO_DIR/target/debug/noxctl"
else
  noxctl_bin=""
fi
if [[ -n "$noxctl_bin" ]]; then
  if generate_completion noxctl env COMPLETE=zsh "$noxctl_bin" ||
    generate_completion noxctl "$noxctl_bin" completions zsh; then
    printf 'completion refreshed: noxctl\n'
  else
    printf 'completion skipped: noxctl\n'
  fi
else
  printf 'completion skipped: noxctl\n'
fi

if command -v gh >/dev/null 2>&1; then
  refresh_completion gh gh completion -s zsh
else
  printf 'completion skipped: gh\n'
fi

if command -v just >/dev/null 2>&1; then
  refresh_completion just just --completions zsh
else
  printf 'completion skipped: just\n'
fi

if command -v rustup >/dev/null 2>&1; then
  refresh_completion cargo rustup completions zsh cargo
  refresh_completion rustup rustup completions zsh rustup
else
  printf 'completion skipped: cargo\n'
  printf 'completion skipped: rustup\n'
fi

for name in pnpm docker kubectl tailscale omp mise; do
  if ! command -v "$name" >/dev/null 2>&1; then
    printf 'completion skipped: %s\n' "$name"
    continue
  fi
  case "$name" in
    pnpm) refresh_completion pnpm pnpm completion zsh ;;
    docker) refresh_completion docker docker completion zsh ;;
    kubectl) refresh_completion kubectl kubectl completion zsh ;;
    tailscale) refresh_completion tailscale tailscale completion zsh ;;
    omp) refresh_completion omp omp completions zsh ;;
    mise) refresh_completion mise mise completions zsh ;;
  esac
done

if command -v rg >/dev/null 2>&1; then
  refresh_completion rg rg --generate complete-zsh
else
  printf 'completion skipped: rg\n'
fi
