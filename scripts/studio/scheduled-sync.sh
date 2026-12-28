#!/usr/bin/env bash
set -euo pipefail
umask 077

log() {
  printf '%s %s\n' "$(date -Is)" "$*"
}

website="${NOXORIGIN_WEBSITE_DIR:-$HOME/Documents/code/noxorigin/noxorigin-website}"
noxctl="${NOXCTL_BIN:-$HOME/.local/bin/noxctl}"

if ! git -C "$website" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  log "Website checkout not found at $website. Scheduled sync skipped."
  exit 0
fi

if [[ -n "$(git -C "$website" status --porcelain)" ]]; then
  log "Website worktree has local edits. Scheduled sync deferred."
  exit 0
fi

if [[ ! -x "$noxctl" ]] && ! command -v "$noxctl" >/dev/null 2>&1; then
  printf 'Scheduled sync failed: noxctl is unavailable at %s\n' "$noxctl" >&2
  exit 1
fi
if ! command -v node >/dev/null 2>&1; then
  printf '%s\n' 'Scheduled sync failed: node is unavailable' >&2
  exit 1
fi

generator="$website/scripts/generate-changelog.mjs"
if [[ ! -f "$generator" ]]; then
  printf 'Scheduled sync failed: missing %s\n' "$generator" >&2
  exit 1
fi

"$noxctl" studio sync-truth
node "$generator"

if [[ "${NOX_STUDIO_STAGING_DEPLOY:-0}" != 1 ]]; then
  exit 0
fi
if [[ "$(git -C "$website" branch --show-current)" != dev ]]; then
  log "Website checkout is not on dev. Staging deploy skipped."
  exit 0
fi
if [[ -n "$(git -C "$website" status --porcelain)" ]]; then
  log "Website worktree changed during sync. Staging deploy deferred."
  exit 0
fi
if ! command -v just >/dev/null 2>&1; then
  printf '%s\n' 'Scheduled sync failed: just is unavailable for staging deploy' >&2
  exit 1
fi

cd "$website"
exec just deploy-dev
