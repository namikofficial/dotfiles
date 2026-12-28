#!/usr/bin/env bash
# Link the flat canonical skill catalog into every agent harness skill root.
#
# Canonical skills live in ai/skills/<name>/SKILL.md. This script writes only
# symlinks under $HOME and never mutates the repository checkout.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
CATALOG="$REPO_ROOT/ai/skills"
DRY_RUN=0
CHECK=0
TOTAL_CHANGED=0
TOTAL_DRIFT=0
TOTAL_FAILED=0
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP_BASE="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/skill-backups/$STAMP"

usage() {
  cat <<USAGE
Usage: setup/sync-skills.sh [--dry-run] [--check]

Link every ai/skills/<name> into:
  ~/.agents/skills
  ~/.config/opencode/skills
  ~/.claude/skills
  ~/.omp/agent/skills

  --dry-run  report planned changes without writing anything
  --check    exit non-zero when any link is missing or stale
USAGE
}

while (($#)); do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --check) CHECK=1 ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      printf 'unknown option: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

if ((DRY_RUN && CHECK)); then
  printf 'cannot combine --dry-run and --check\n' >&2
  exit 2
fi

inside_repo() {
  case "$1" in
    "$REPO_ROOT" | "$REPO_ROOT"/*) return 0 ;;
    *) return 1 ;;
  esac
}

guard_outside_repo() {
  local resolved
  resolved="$(realpath -m "$1")"
  if inside_repo "$resolved"; then
    printf 'refusing to write inside repository: %s\n' "$1" >&2
    exit 1
  fi
}

LC_ALL=C
shopt -s nullglob
declare -a skills=()
for path in "$CATALOG"/*/; do
  skill_dir="${path%/}"
  name="${skill_dir##*/}"
  if [[ -L "$skill_dir" || ! -f "$skill_dir/SKILL.md" ]]; then
    printf 'invalid skill %s: expected a real directory with SKILL.md\n' "$skill_dir" >&2
    exit 1
  fi
  skills+=("$name")
done
if ((${#skills[@]} == 0)); then
  printf 'no skills found in %s\n' "$CATALOG" >&2
  exit 1
fi

for root in \
  "$HOME/.agents/skills" \
  "$HOME/.config/opencode/skills" \
  "$HOME/.claude/skills" \
  "$HOME/.omp/agent/skills"; do
  label="${root#"$HOME"/}"
  label="${label//\//-}"
  guard_outside_repo "$(dirname "$root")"

  if [[ -L "$root" ]]; then
    if ((CHECK)); then
      printf 'drift %s: symlink root must be a directory of canonical links\n' "$root" >&2
      TOTAL_DRIFT=$((TOTAL_DRIFT + 1))
      continue
    fi
    if ((DRY_RUN)); then
      printf '[dry-run] replace symlink root %s with directory of %s links\n' "$root" "${#skills[@]}"
      TOTAL_CHANGED=$((TOTAL_CHANGED + 1))
      continue
    fi
    rm -f "$root"
    guard_outside_repo "$root"
    mkdir -p "$root"
    printf 'replace symlink root %s with directory\n' "$root"
    TOTAL_CHANGED=$((TOTAL_CHANGED + 1))
  elif [[ ! -e "$root" ]]; then
    guard_outside_repo "$root"
    if ((CHECK)); then
      printf 'drift %s: missing skill root (%s links)\n' "$root" "${#skills[@]}" >&2
      TOTAL_DRIFT=$((TOTAL_DRIFT + ${#skills[@]}))
      continue
    fi
    if ((DRY_RUN)); then
      printf '[dry-run] create %s with %s links\n' "$root" "${#skills[@]}"
      TOTAL_CHANGED=$((TOTAL_CHANGED + ${#skills[@]}))
      continue
    fi
    mkdir -p "$root"
  elif [[ ! -d "$root" ]]; then
    printf 'error %s exists and is not a directory\n' "$root" >&2
    TOTAL_FAILED=$((TOTAL_FAILED + 1))
    continue
  else
    guard_outside_repo "$root"
  fi

  for name in "${skills[@]}"; do
    src="$CATALOG/$name"
    dst="$root/$name"
    if [[ -L "$dst" ]]; then
      if [[ -e "$dst" && "$(readlink -f "$dst")" == "$(readlink -f "$src")" ]]; then
        continue
      fi
      if ((CHECK)); then
        printf 'drift %s: symlink must point to %s\n' "$dst" "$src" >&2
        TOTAL_DRIFT=$((TOTAL_DRIFT + 1))
      elif ((DRY_RUN)); then
        printf '[dry-run] relink %s -> %s\n' "$dst" "$src"
        TOTAL_CHANGED=$((TOTAL_CHANGED + 1))
      else
        ln -sfn "$src" "$dst"
        TOTAL_CHANGED=$((TOTAL_CHANGED + 1))
      fi
    elif [[ -e "$dst" ]]; then
      if ((CHECK)); then
        printf 'drift %s: existing non-symlink entry conflicts with catalog\n' "$dst" >&2
        TOTAL_DRIFT=$((TOTAL_DRIFT + 1))
      elif ((DRY_RUN)); then
        printf '[dry-run] backup %s and link -> %s\n' "$dst" "$src"
        TOTAL_CHANGED=$((TOTAL_CHANGED + 1))
      else
        backup="$BACKUP_BASE/$label/$name"
        mkdir -p "$(dirname "$backup")"
        mv "$dst" "$backup"
        ln -s "$src" "$dst"
        printf 'backup %s -> %s\n' "$dst" "$backup"
        TOTAL_CHANGED=$((TOTAL_CHANGED + 1))
      fi
    else
      if ((CHECK)); then
        printf 'drift %s: missing link\n' "$dst" >&2
        TOTAL_DRIFT=$((TOTAL_DRIFT + 1))
      elif ((DRY_RUN)); then
        printf '[dry-run] link %s -> %s\n' "$dst" "$src"
        TOTAL_CHANGED=$((TOTAL_CHANGED + 1))
      else
        ln -s "$src" "$dst"
        TOTAL_CHANGED=$((TOTAL_CHANGED + 1))
      fi
    fi
  done
done

if ((CHECK)); then
  if ((TOTAL_DRIFT > 0 || TOTAL_FAILED > 0)); then
    printf 'skill sync check: %s problem(s)\n' "$((TOTAL_DRIFT + TOTAL_FAILED))" >&2
    exit 1
  fi
  printf 'skill sync check: %s skills linked in 4 roots\n' "${#skills[@]}"
elif ((DRY_RUN)); then
  if ((TOTAL_FAILED > 0)); then
    printf 'skill sync dry-run: %s error(s)\n' "$TOTAL_FAILED" >&2
    exit 1
  fi
  printf 'skill sync dry-run: %s change(s) planned for %s skills\n' "$TOTAL_CHANGED" "${#skills[@]}"
else
  if ((TOTAL_FAILED > 0)); then
    printf 'skill sync: %s error(s)\n' "$TOTAL_FAILED" >&2
    exit 1
  fi
  printf 'skill sync: %s skill(s) across 4 roots; %s change(s)\n' "${#skills[@]}" "$TOTAL_CHANGED"
fi
