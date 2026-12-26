#!/usr/bin/env bash
set -euo pipefail

website="$HOME/Documents/code/noxorigin/noxorigin-website"
if [[ -n "$(git -C "$website" status --porcelain)" ]]; then
    printf '%s\n' 'Website worktree has local edits. Scheduled sync deferred.'
    exit 0
fi

"$HOME/.local/bin/noxctl" studio sync-truth
node "$website/scripts/generate-changelog.mjs"

if [[ "${NOX_STUDIO_STAGING_DEPLOY:-0}" == 1 ]] &&
    [[ "$(git -C "$website" branch --show-current)" == dev ]] &&
    [[ -z "$(git -C "$website" status --porcelain)" ]]; then
    cd "$website"
    exec just deploy-dev
fi
