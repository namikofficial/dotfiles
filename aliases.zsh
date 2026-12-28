# Git aliases - ga is now a function to handle dynamic args
# Define all functions BEFORE any aliases that reference them

if [[ -z "${DOTFILES_HOME:-}" ]]; then
  alias_source="${${(%):-%N}:A}"
  DOTFILES_HOME="${alias_source:h}"
  unset alias_source
fi
SCRIPTS_BIN="${SCRIPTS_BIN:-${SCRIPTS_HOME:-$DOTFILES_HOME/private/scripts}/bin}"

_nox_script_alias() {
  emulate -L zsh
  local name="$1" bin="$2"
  shift 2
  if [[ -n "${SCRIPTS_BIN:-}" && -x "$SCRIPTS_BIN/$bin" ]]; then
    if (( $# )); then
      alias "$name=$SCRIPTS_BIN/$bin $*"
    else
      alias "$name=$SCRIPTS_BIN/$bin"
    fi
  fi
}

# forgit registers aliases before this file is sourced; clear only the names
# we define as functions so zsh never errors with "defining function based on
# alias" (the old git-functions.zsh used to do this).
for _forgit_alias in \
  gat gcb gcf gclean gco gd gds ga gc gp gpl gb gl gs greset gresetfull gcm gwt; do
  unalias "$_forgit_alias" 2>/dev/null || true
done
unset _forgit_alias

gs() { git status "$@"; }

ga() {
  # ga with no args → add all; with args → add those files
  if [ $# -eq 0 ]; then
    git add .
  else
    git add "$@"
  fi
}

gp() { git push "$@"; }
gpl() { git pull "$@"; }
gc() { git commit "$@"; }
gco() { git checkout "$@"; }
gb() { git branch "$@"; }
gd() { git diff "$@"; }

gds() { 
  git -C "$(pwd)" diff --stat "$@"
}

gl() { 
  git log --oneline -n 20 "$@"
}

confirm_dangerous_action() {
  emulate -L zsh
  local prompt="${1:-Proceed?}"
  print -P "%F{yellow}${prompt}%f [y/N] "
  read -r reply
  [[ "$reply" == [yY] || "$reply" == [yY][eE][sS] ]]
}

greset() {
  confirm_dangerous_action "Discard tracked changes with git reset --hard?" || return 1
  git reset --hard "$@"
}

gresetfull() {
  confirm_dangerous_action "Reset to origin and delete untracked files?" || return 1
  git fetch origin && \
  git reset --hard origin/$(git branch --show-current) && \
  git clean -fd
}

# Docker aliases
alias dc="docker compose"
alias dcu="docker compose up"
alias dcd="docker compose down"
alias dcl="docker compose logs -f --tail=200"
alias dcb="docker compose build"
alias dcub="docker compose up -d --build"
alias dcps="docker compose ps"
alias dclast="docker compose logs --tail=100"
alias dcrestart="docker compose restart"
alias dcdownv="docker compose down -v --remove-orphans"
alias dcup="docker compose up -d"
alias dcreup="docker compose up -d --force-recreate"
alias dps='docker ps --format "table {{.ID}}\t{{.Names}}\t{{.Status}}\t{{.Ports}}"'
alias dpsa='docker ps -a --format "table {{.ID}}\t{{.Names}}\t{{.Status}}\t{{.Image}}"'
alias dimg='docker images --format "table {{.Repository}}\t{{.Tag}}\t{{.Size}}\t{{.CreatedSince}}"'
alias dvol='docker volume ls --format "table {{.Name}}\t{{.Driver}}"'
alias dnet='docker network ls --format "table {{.Name}}\t{{.Driver}}\t{{.Scope}}"'
alias drestart="docker restart"
docker_stop_all() {
  confirm_dangerous_action "Stop every running Docker container?" || return 1
  docker stop $(docker ps -q)
}
alias dstopall='docker_stop_all'
alias drmstopped='docker rm $(docker ps -aq -f status=exited)'
alias ddf="docker system df"
alias dinspect='docker inspect --format "Name={{.Name}} | Image={{.Config.Image}} | IP={{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}} | State={{.State.Status}}"'
alias dtop='docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.NetIO}}\t{{.BlockIO}}"'
docker_prune_all() {
  confirm_dangerous_action "Prune unused Docker containers, images, networks, and volumes?" || return 1
  docker system prune -af --volumes
}
docker_clean_images() {
  confirm_dangerous_action "Prune all unused Docker images?" || return 1
  docker image prune -af
}
docker_clean_containers() {
  confirm_dangerous_action "Prune stopped Docker containers?" || return 1
  docker container prune -f
}
docker_clean_volumes() {
  confirm_dangerous_action "Prune unused Docker volumes?" || return 1
  docker volume prune -f
}
alias dpruneall='docker_prune_all'
alias dcleanimg='docker_clean_images'
alias dcleanctr='docker_clean_containers'
alias dcleanvol='docker_clean_volumes'

# Kubernetes aliases
alias k="kubectl"
alias kgp="kubectl get pods"
alias kdesc="kubectl describe"
alias klogs="kubectl logs"

# Utility aliases
# Clear screen and terminal scrollback buffer (supported by Kitty/xterm-like terminals).
alias c='clear && printf "\033[3J"'
alias h="history"
if command -v devlink >/dev/null 2>&1; then
  _nox_script_alias dl devlink-easy
  alias dld="devlink dev show"
  alias dlp="devlink port show"
  alias dlh="devlink health show"
  alias dlm="devlink monitor"
fi
if command -v jq >/dev/null 2>&1; then
  _nox_script_alias je jq-easy
  _nox_script_alias jj jq-easy pretty
  _nox_script_alias jc jq-easy compact
  _nox_script_alias jk jq-easy keys
  _nox_script_alias jl jq-easy len
  _nox_script_alias jp jq-easy pick
  _nox_script_alias jf jq-easy find
  _nox_script_alias jv jq-easy valid
  _nox_script_alias jh jq-easy help
fi
_nox_script_alias ports ports
alias reload="exec zsh"
alias hreload="~/.config/hypr/scripts/hypr-reload-safe.sh"
alias hrestart='~/.config/hypr/scripts/panel-switch.sh show; ~/.config/hypr/scripts/hypr-reload-safe.sh'
alias helpcmd="tldr"
_nox_script_alias doctor dev-doctor
alias hyprkeys="$HOME/.config/hypr/scripts/hypr-binds.sh"
alias path='echo -e ${PATH//:/\\n}'
alias cwd='pwd -P'
alias now='date +"%Y-%m-%d %H:%M:%S"'
alias myip='curl -s ifconfig.me && echo'
alias duh='du -sh ./* 2>/dev/null | sort -h'
alias dfh='df -h'
if command -v btop >/dev/null 2>&1; then
  alias sysmon='btop'
fi
if command -v duf >/dev/null 2>&1; then
  alias disks='duf'
fi
if command -v lazygit >/dev/null 2>&1; then
  alias lg='lazygit'
fi
if command -v kitty >/dev/null 2>&1; then
  alias icat='kitty +kitten icat'
  alias kdiff='kitty +kitten diff'
  alias khints='kitty +kitten hints'
  alias kthemes='kitty +kitten themes'
alias kssh='kitty +kitten ssh'
fi

# scrcpy 4.1 profiles. Keep H.265 as the normal quality/bandwidth choice;
# VP9 and encoder-constraint overrides are explicit troubleshooting paths.
if command -v scrcpy >/dev/null 2>&1; then
  alias sc='scrcpy --video-codec=h265 --video-bit-rate=12M --max-fps=60 --stay-awake --turn-screen-off'
  alias sc-vp9='scrcpy --video-codec=vp9 --video-bit-rate=12M --max-fps=60'
  alias sc-dev='scrcpy --video-codec=h265 --max-size=1440 --max-fps=60 --window-title="Pixel 8 — Development"'
  alias sc-force='scrcpy --ignore-video-encoder-constraints --video-codec=h265'

  scrcpy-wifi() {
    emulate -L zsh
    local device="${1:?Usage: scrcpy-wifi IP:PORT}"
    shift
    scrcpy --serial="$device" --video-codec=h265 --video-bit-rate=10M --max-fps=60 "$@"
  }
fi
if [ -x "$HOME/.config/hypr/scripts/panel-switch.sh" ]; then
  alias panel='$HOME/.config/hypr/scripts/panel-switch.sh'
fi
if command -v qpwgraph >/dev/null 2>&1; then
  alias qpw='qpwgraph'
fi
if command -v eza >/dev/null 2>&1; then
  alias lli='eza --tree --level=3 -lh --icons=auto --group-directories-first --git --git-ignore --ignore-glob=.git --time-style=long-iso'
fi

# Better defaults (tools already installed)
if command -v bat >/dev/null 2>&1; then
  alias cat="bat --paging=never --style=plain"
elif command -v batcat >/dev/null 2>&1; then
  alias cat="batcat --paging=never --style=plain"
fi
if ! command -v bat >/dev/null 2>&1 && command -v batcat >/dev/null 2>&1; then
  alias bat="batcat"
fi
if command -v fdfind >/dev/null 2>&1; then
  alias fd="fdfind"
fi
if command -v nvim >/dev/null 2>&1; then
  alias v='nvim'
  alias vim='nvim'
fi
if command -v yazi >/dev/null 2>&1; then
  alias y='yazi'
fi
if command -v python3 >/dev/null 2>&1 && ! command -v python >/dev/null 2>&1; then
  alias python="python3"
fi
# cp/mv/rm are deliberately left non-interactive. The `-i`/`-I` prompts block
# non-interactive consumers of this file (agent/tool shells source ~/.zshrc and
# hang waiting on a prompt that nobody can answer). Use `-i` explicitly when you
# want the confirmation.

# Atuin helpers
alias hs="atuin search"
alias hsync="atuin sync"
alias hstatus="atuin status"
alias hlogin="atuin login"
alias hstats="atuin stats --count 20"
alias hweek="atuin stats 7d --count 20"
alias hmonth="atuin stats 30d --count 20"

# Directory navigation (common projects)
alias dev="cd ~/dev"
alias cdev="cd ~/Documents/code"
alias projects="cd ~/projects"
alias ..="cd .."
alias ...="cd ../.."
alias ....="cd ../../.."

# Explicit AI router functions. Functions preserve all arguments (`--yolo`,
# prompts, sessions, and profiles); normal codex/opencode commands are unchanged.
ai-opencode() { "$DOTFILES_HOME/setup/ai-session.sh" opencode "$@"; }
ai-codex() { "$DOTFILES_HOME/setup/ai-session.sh" codex "$@"; }
alias ai-route='ai-session.sh --explain'

# Quick edits
alias zrc='${EDITOR:-nvim} ~/.zshrc'
alias zalias="\${EDITOR:-nvim} $DOTFILES_HOME/aliases.zsh"
alias zshc="\${EDITOR:-nvim} $DOTFILES_HOME/zshrc"
alias starc='${EDITOR:-nvim} ~/.config/starship.toml'
alias cheat="\${EDITOR:-nvim} $DOTFILES_HOME/SHELL_CHEATSHEET.md"

# Git extras
alias gss="git status -sb"
alias gco-="git checkout -"
alias gca="git commit --amend --no-edit"
alias gcam="git commit -am"
alias glg="git log --graph --oneline --decorate --all"
alias gundo="git reset --soft HEAD~1"
alias greflog="git reflog -n 30 --date=relative"
alias gsw="git switch"
alias gswc="git switch -c"
alias gsta="git stash push -u -m"
alias gstp="git stash pop"
alias gpr="git pull --rebase"
_nox_script_alias gclean git-clean-merged
alias gwtl="gwt list"
alias gwtn="gwt new"
_nox_script_alias gsyncd git-default-branch-sync
_nox_script_alias gbage git-branch-age
_nox_script_alias gpropen git-pr-open
_nox_script_alias wtprune prune-worktrees
_nox_script_alias chlog changelog-since

# ── gwt 2.0: git worktrees with env/target sharing, noxctl work, clean & gwtp ──
_gwt_usage() {
  cat <<'USAGE'
Usage: gwt <command> [args]

Commands:
  list
      Show configured worktrees.
  add <branch> [path] [--base <ref>]
      Add a worktree for <branch>. Copies .env* from the main checkout and
      links shared Cargo target / pnpm node_modules when present.
  new <TICKET-ID> [summary words ...] [--type <prefix>] [--base <ref>] [--path <dir>]
      Build a branch like PROJ-123-fix-login and create its worktree.
  path <branch|path>
      Print absolute worktree path for a branch name or path.
  work <branch|path> [args...]
      cd into the worktree and launch `noxctl work` when available.
  rm <branch|path> [--force]
      Remove a worktree by branch or path.
  prune
      Prune stale worktree metadata.
  clean [--dry-run]
      Remove clean worktrees whose branches are merged into the default branch.
  help
      Show this help.
USAGE
}

_gwt_repo_root() { git rev-parse --show-toplevel 2>/dev/null; }

_gwt_main_root() {
  git worktree list --porcelain 2>/dev/null | awk 'NR == 1 && $1 == "worktree" { sub(/^worktree /, ""); print; exit }'
}

_gwt_default_branch() {
  local branch
  branch="$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')" || true
  print -r -- "${branch:-main}"
}

_gwt_worktree_for_branch() {
  git worktree list --porcelain 2>/dev/null | awk -v b="refs/heads/$1" '
    $1 == "worktree" { wt = substr($0, 10) }
    $1 == "branch" && $2 == b { print wt; exit }
  '
}

_gwt_resolve_path() {
  local target="$1" wt=""
  if [[ -d "$target" ]]; then
    (cd "$target" && pwd)
    return 0
  fi
  wt="$(_gwt_worktree_for_branch "$target")"
  [[ -n "$wt" ]] || return 1
  print -r -- "$wt"
}

_gwt_slugify() {
  printf '%s' "$*" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//; s/-+/-/g'
}

_gwt_normalize_ticket() {
  printf '%s' "$1" | tr '[:lower:]' '[:upper:]' | sed -E 's/[^A-Z0-9-]+/-/g; s/^-+//; s/-+$//; s/-+/-/g'
}

_gwt_setup_worktree() {
  local wt="$1" main="$2" src base shared_target
  # Copy local .env* files (never templates/examples).
  for src in "$main"/.env*(N.); do
    [[ -f "$src" ]] || continue
    base="${src:t}"
    case "$base" in
      .env.example|.env.sample|.env.template|.env.dist) continue ;;
    esac
    [[ -e "$wt/$base" ]] || cp -p -- "$src" "$wt/$base"
  done
  # Share Cargo build artifacts across worktrees of the same repo.
  if [[ -f "$main/Cargo.toml" && ! -e "$wt/target" && ! -L "$wt/target" ]]; then
    shared_target="${GWT_SHARED_CARGO_TARGET:-$main/target}"
    mkdir -p "$shared_target"
    ln -s "$shared_target" "$wt/target"
  fi
  # Share pnpm's installed package tree when the main checkout has one.
  if [[ -f "$main/package.json" && -d "$main/node_modules" && ! -e "$wt/node_modules" && ! -L "$wt/node_modules" ]]; then
    ln -s "$main/node_modules" "$wt/node_modules"
  fi
}

_gwt_add() {
  local branch="$1" wt_path="${2:-}" base_ref="${3:-}"
  local main existing
  main="$(_gwt_main_root)"
  [[ -n "$main" ]] || { print -u2 -- "not inside a git repo"; return 1; }
  if [[ -z "$base_ref" ]]; then
    local default_branch
    default_branch="$(_gwt_default_branch)"
    if git rev-parse --verify --quiet "refs/remotes/origin/$default_branch" >/dev/null; then
      base_ref="origin/$default_branch"
    elif git rev-parse --verify --quiet "refs/heads/$default_branch" >/dev/null; then
      base_ref="$default_branch"
    else
      base_ref="HEAD"
    fi
  fi
  if [[ -z "$wt_path" ]]; then
    wt_path="$(dirname "$main")/$(basename "$main")-${branch//\//-}"
  fi
  existing="$(_gwt_worktree_for_branch "$branch")"
  if [[ -n "$existing" ]]; then
    print -u2 -- "branch '$branch' already has a worktree: $existing"
    return 1
  fi
  if git show-ref --verify --quiet "refs/heads/$branch"; then
    git worktree add "$wt_path" "$branch" || return 1
  elif git show-ref --verify --quiet "refs/remotes/origin/$branch"; then
    git worktree add "$wt_path" --track -b "$branch" "origin/$branch" || return 1
  else
    git rev-parse --verify --quiet "$base_ref" >/dev/null || {
      print -u2 -- "base ref not found: $base_ref"
      return 1
    }
    git worktree add -b "$branch" "$wt_path" "$base_ref" || return 1
  fi
  _gwt_setup_worktree "$wt_path" "$main"
}

gwt() {
  emulate -L zsh
  local cmd="${1:-help}"
  (( $# > 0 )) && shift
  case "$cmd" in
    help|-h|--help)
      _gwt_usage
      ;;
    list)
      git worktree list
      ;;
    add)
      (( $# >= 1 )) || { print -u2 -- "usage: gwt add <branch> [path] [--base <ref>]"; return 1; }
      local branch="$1"; shift
      local wt_path="" base_ref=""
      while (( $# )); do
        case "$1" in
          --base) (( $# >= 2 )) || { print -u2 -- "error: --base requires a ref"; return 1; }; base_ref="$2"; shift 2 ;;
          --base=*) base_ref="${1#*=}"; shift ;;
          *)
            if [[ -z "$wt_path" ]]; then
              wt_path="$1"; shift
            else
              print -u2 -- "error: unexpected arg: $1"; return 1
            fi
            ;;
        esac
      done
      _gwt_add "$branch" "$wt_path" "$base_ref"
      ;;
    new)
      (( $# >= 1 )) || { print -u2 -- "usage: gwt new <TICKET-ID> [summary words ...] [--type <prefix>] [--base <ref>] [--path <dir>]"; return 1; }
      local ticket_raw="$1"; shift
      local type_prefix="" base_ref="" wt_path=""
      local -a summary_words=()
      while (( $# )); do
        case "$1" in
          --type|--prefix) (( $# >= 2 )) || { print -u2 -- "error: $1 requires a value"; return 1; }; type_prefix="$(_gwt_slugify "$2")"; shift 2 ;;
          --base) (( $# >= 2 )) || { print -u2 -- "error: --base requires a ref"; return 1; }; base_ref="$2"; shift 2 ;;
          --path) (( $# >= 2 )) || { print -u2 -- "error: --path requires a directory"; return 1; }; wt_path="$2"; shift 2 ;;
          *) summary_words+=("$1"); shift ;;
        esac
      done
      local ticket branch final_path
      ticket="$(_gwt_normalize_ticket "$ticket_raw")"
      [[ -n "$ticket" ]] || { print -u2 -- "error: invalid ticket id: $ticket_raw"; return 1; }
      branch="$ticket"
      if (( ${#summary_words[@]} > 0 )); then
        branch="${branch}-$(_gwt_slugify "${summary_words[*]}")"
      fi
      if [[ -n "$type_prefix" ]]; then
        branch="${type_prefix}/${branch}"
      fi
      _gwt_add "$branch" "$wt_path" "$base_ref" || return 1
      final_path="$(_gwt_worktree_for_branch "$branch")"
      print -r -- "created: $branch"
      [[ -n "$final_path" ]] && print -r -- "path: $final_path"
      ;;
    path)
      (( $# == 1 )) || { print -u2 -- "usage: gwt path <branch|path>"; return 1; }
      _gwt_resolve_path "$1" || { print -u2 -- "worktree not found for: $1"; return 1; }
      ;;
    work)
      (( $# >= 1 )) || { print -u2 -- "usage: gwt work <branch|path> [args...]"; return 1; }
      local target="$1"; shift
      local wt
      wt="$(_gwt_resolve_path "$target")" || { print -u2 -- "worktree not found for: $target"; return 1; }
      cd "$wt" || return 1
      if command -v noxctl >/dev/null 2>&1 && noxctl work --help >/dev/null 2>&1; then
        noxctl work "$wt" "$@"
      else
        print -r -- "cd $wt"
      fi
      ;;
    rm)
      (( $# >= 1 )) || { print -u2 -- "usage: gwt rm <branch|path> [--force]"; return 1; }
      local target="$1"; shift
      local -a force_arg=()
      if [[ "${1:-}" == "--force" ]]; then
        force_arg=(--force)
        shift
      fi
      (( $# == 0 )) || { print -u2 -- "error: unexpected args: $*"; return 1; }
      local wt_path
      wt_path="$(_gwt_resolve_path "$target")" || { print -u2 -- "worktree not found for: $target"; return 1; }
      git worktree remove "${force_arg[@]}" "$wt_path"
      ;;
    prune)
      git worktree prune
      ;;
    clean)
      local dry_run=0
      while (( $# )); do
        case "$1" in
          --dry-run|-n) dry_run=1; shift ;;
          --yes|-y|--force) shift ;;
          *) print -u2 -- "error: unexpected arg: $1"; return 1 ;;
        esac
      done
      local main default_ref
      main="$(_gwt_main_root)"
      [[ -n "$main" ]] || { print -u2 -- "not inside a git repo"; return 1; }
      default_ref="origin/$(_gwt_default_branch)"
      git rev-parse --verify --quiet "$default_ref" >/dev/null || default_ref="$(_gwt_default_branch)"
      local line cur_path="" cur_branch=""
      local -a merged_branches
      for line in "${(@f)$(git worktree list --porcelain 2>/dev/null)}"; do
        case "$line" in
          "worktree "*)
            cur_path="${line#worktree }"
            ;;
          "branch refs/heads/"*)
            cur_branch="${line#branch refs/heads/}"
            if [[ -n "$cur_path" && "$cur_path" != "$main" ]]; then
              merged_branches=("${(@f)$(git -C "$main" branch --merged "$default_ref" --format='%(refname:short)' 2>/dev/null)}")
              if (( ${merged_branches[(Ie)$cur_branch]} > 0 )); then
                local dirty status_line status_path= unexpected=0
                dirty="$(git -C "$cur_path" status --porcelain 2>/dev/null)"
                if [[ -n "$dirty" ]]; then
                  while IFS= read -r status_line; do
                    [[ -n "$status_line" ]] || continue
                    case "$status_line" in
                      "?? target"|"?? node_modules"|"?? .env"|"?? .env."*|"?? .envrc") ;;
                      *) unexpected=1; break ;;
                    esac
                  done <<< "$dirty"
                fi
                if (( unexpected )); then
                  print -r -- "skip (dirty): $cur_branch $cur_path"
                elif (( dry_run )); then
                  print -r -- "would remove: $cur_branch $cur_path"
                else
                  git worktree remove --force "$cur_path" && print -r -- "removed: $cur_branch $cur_path"
                fi
              fi
            fi
            cur_path=""
            cur_branch=""
            ;;
          "")
            cur_path=""
            cur_branch=""
            ;;
        esac
      done
      (( dry_run )) || git worktree prune
      ;;
    *)
      print -u2 -- "unknown command: $cmd"
      _gwt_usage >&2
      return 1
      ;;
  esac
}

gwtp() {
  gwt path "$@"
}

# Enhanced gcm: interactive or with argument
gcm() {
  local msg="$*"
  if [ -z "$msg" ]; then
    # Interactive mode: read from stdin
    printf 'Enter commit message: '
    read -r msg
  fi
  [ -n "$msg" ] || { echo "Aborted: no commit message" >&2; return 1; }
  git commit -m "$msg"
}
gwtc() {
  local target="${1:-}"
  if [ -z "$target" ]; then
    echo "usage: gwtc <branch|path>" >&2
    return 1
  fi
  local wt
  wt="$(gwt path "$target")" || return 1
  cd "$wt" || return 1
}
gwtnc() {
  local ticket="${1:-}"
  shift || true
  if [ -z "$ticket" ]; then
    echo "usage: gwtnc <TICKET-ID> [summary words...]" >&2
    return 1
  fi
  local out branch wt
  out="$(gwt new "$ticket" "$@")" || return 1
  printf '%s\n' "$out"
  branch="$(printf '%s\n' "$out" | sed -n 's/^created: //p' | head -n1)"
  [ -n "$branch" ] || return 1
  wt="$(gwt path "$branch")" || return 1
  cd "$wt" || return 1
}

# Docker extras
alias dimages="docker images"
alias dexec="docker exec -it"
alias dprune="docker system prune -f"
_nox_script_alias dclean docker-clean-safe
alias dclg="docker compose logs -f --tail=200"

# Kubernetes extras
alias kg="kubectl get"
alias kga="kubectl get all"
alias kctx="kubectl config current-context"
alias kns="kubectl config set-context --current --namespace"
_nox_script_alias kf klogs-fzf

# Node / package manager
alias ni="npm install"
alias nr="npm run"
alias nt="npm test"
alias nb="npm run build"
# alias pi="pnpm install"  # Using the pi coding agent
alias pr="pnpm run"
alias yi="yarn install"
alias yr="yarn run"
_nox_script_alias root-node-shims root-node-shims
snpx() { sudo "$(command -v npx)" "$@"; }

# GitHub CLI
if command -v gh >/dev/null 2>&1; then
  alias ghs="gh status"
  alias ghpr="gh pr status"
  alias ghpv="gh pr view --web"
fi
_nox_script_alias gpf git-pr-flow
_nox_script_alias ghwatch gh-run-watch
_nox_script_alias japi json-api
_nox_script_alias pathdoc path-doctor
_nox_script_alias pathclean path-sanitize
_nox_script_alias envcheck env-validate
_nox_script_alias rup repo-update-all
_nox_script_alias pnew project-new
_nox_script_alias zshprofile zsh-startup-profile
_nox_script_alias zshbench zsh-startup-profile --runs 20
alias dev-health="$DOTFILES_HOME/setup/dev-health.sh"
alias dev-health-json="$DOTFILES_HOME/setup/dev-health.sh --json"
alias upgrade-verify="bash $DOTFILES_HOME/setup/verify-workstation-upgrade.sh"
alias client-backup="$DOTFILES_HOME/setup/client-backup.sh"
alias dotfiles-center="$DOTFILES_HOME/hypr/scripts/control-center.sh"
alias project-resume="$DOTFILES_HOME/hypr/scripts/project-resume.sh"
project-profile() {
  "$DOTFILES_HOME/setup/project-profile.sh" "$@"
}
ppr() {
  "$DOTFILES_HOME/setup/project-profile.sh" "$@"
}
zshbenchcmp() {
  command -v hyperfine >/dev/null 2>&1 || {
    echo "hyperfine not found" >&2
    return 1
  }
  hyperfine --warmup 2 --runs 12 \
    'zsh -i -c exit' \
    'ZSH_LAZY_LOAD_HEAVY=0 zsh -i -c exit'
}
alias tls='tmux list-sessions'
alias tnew='tmux new-session -A -s main'
alias treload='tmux source-file ~/.tmux.conf'
ta() {
  local session="${1:-main}"
  tmux attach -t "$session" 2>/dev/null || tmux new -s "$session"
}
tn() {
  local session="${1:-main}"
  tmux new-session -A -s "$session"
}
alias tns='tn'
# Kills every session, so ask first.
tka() { read -q "?Kill the tmux server and ALL sessions? [y/N] " && { echo; tmux kill-server; } || echo; }
tk() { tmux kill-session -t "${1:?usage: tk SESSION}"; }

# Project sessionizer. Prefer the private script when the submodule is
# checked out; otherwise pick a git repo under ~/Documents/code with fzf.
tms() {
  if [[ -x "$HOME/.local/bin/tmux-sessionizer" ]]; then
    "$HOME/.local/bin/tmux-sessionizer" "$@"
    return
  fi
  local dir="${1:-}"
  if [[ -z "$dir" ]]; then
    dir="$(fd -H -t d -d 4 '^\.git$' "$HOME/Documents/code" -E node_modules -E target -x dirname {} \
      | sort -u | fzf --prompt='project> ' --height=40% --reverse)" || return
  fi
  [[ -d "$dir" ]] || return 1
  local name="${${dir:t}//[.:]/_}"
  tmux has-session -t "=$name" 2>/dev/null || tmux new-session -d -s "$name" -c "$dir"
  if [[ -n "$TMUX" ]]; then tmux switch-client -t "=$name"; else tmux attach -t "=$name"; fi
}

# Installed modern CLIs
if command -v procs >/dev/null 2>&1; then
  alias pps="procs"
  alias ppsc="procs --sortd cpu"
  alias ppsm="procs --sortd memory"
fi
if command -v dust >/dev/null 2>&1; then
  alias dsz="dust"
  alias dsz2="dust -d 2"
fi
if command -v hyperfine >/dev/null 2>&1; then
  alias bench="hyperfine --warmup 3"
fi
if command -v pipx >/dev/null 2>&1; then
  alias pxl="pipx list"
  alias pxi="pipx install"
fi

# Helpers
mkcd() {
  [ -z "${1:-}" ] && { echo "usage: mkcd <dir>"; return 1; }
  mkdir -p "$1" && cd "$1" || return 1
}
take() {
  [ -z "${1:-}" ] && { echo "usage: take <dir>"; return 1; }
  mkdir -p "$1" && cd "$1" || return 1
}
dsh() {
  local c="$1"
  [ -z "$c" ] && { echo "usage: dsh <container>"; return 1; }
  docker exec -it "$c" bash 2>/dev/null || docker exec -it "$c" sh
}
groot() {
  local root
  root="$(git rev-parse --show-toplevel 2>/dev/null)" || return 1
  cd "$root" || return 1
}
cdf() {
  local roots=()
  local excludes=(".git" "node_modules" "dist" "build")
  local ex
  local selected=""

  [ -d "$HOME/dev" ] && roots+=("$HOME/dev")
  [ -d "$HOME/Documents/code" ] && roots+=("$HOME/Documents/code")
  [ ${#roots[@]} -eq 0 ] && roots=("$HOME")

  if command -v fd >/dev/null 2>&1; then
    local fd_args=(-t d . "${roots[@]}" --hidden --follow)
    for ex in "${excludes[@]}"; do
      fd_args+=(--exclude "$ex")
    done
    selected=$(fd "${fd_args[@]}" 2>/dev/null | fzf --height=50% --layout=reverse --border --prompt="cdf > ")
  elif command -v fdfind >/dev/null 2>&1; then
    local fdfind_args=(-t d . "${roots[@]}" --hidden --follow)
    for ex in "${excludes[@]}"; do
      fdfind_args+=(--exclude "$ex")
    done
    selected=$(fdfind "${fdfind_args[@]}" 2>/dev/null | fzf --height=50% --layout=reverse --border --prompt="cdf > ")
  else
    selected=$(
      find "${roots[@]}" \
        \( -name .git -o -name node_modules -o -name dist -o -name build \) -prune \
        -o -type d -print 2>/dev/null \
        | fzf --height=50% --layout=reverse --border --prompt="cdf > "
    )
  fi

  if [ -n "$selected" ]; then
    cd "$selected" || return 1
  fi
}
ff() {
  local files
  local preview_cmd
  local selected_files=()
  local line

  if command -v bat >/dev/null 2>&1; then
    preview_cmd='bat --color=always --style=plain --line-range=:200 {}'
  elif command -v batcat >/dev/null 2>&1; then
    preview_cmd='batcat --color=always --style=plain --line-range=:200 {}'
  else
    preview_cmd='sed -n "1,200p" {}'
  fi
  if command -v fd >/dev/null 2>&1; then
    files="$(fd -t f . --hidden --follow --exclude .git 2>/dev/null | fzf -m --height=60% --layout=reverse --border --preview "$preview_cmd" --prompt='ff > ')"
  elif command -v fdfind >/dev/null 2>&1; then
    files="$(fdfind -t f . --hidden --follow --exclude .git 2>/dev/null | fzf -m --height=60% --layout=reverse --border --preview "$preview_cmd" --prompt='ff > ')"
  else
    files="$(find . -type f 2>/dev/null | fzf -m --height=60% --layout=reverse --border --prompt='ff > ')"
  fi
  [ -z "$files" ] && return 0
  while IFS= read -r line; do
    [ -n "$line" ] && selected_files+=("$line")
  done <<< "$files"
  [ ${#selected_files[@]} -gt 0 ] && "$EDITOR" "${selected_files[@]}"
}
frg() {
  local q
  local preview_cmd
  q="${*:-}"
  if [ -z "$q" ]; then
    echo "usage: frg <pattern>"
    return 1
  fi
  if command -v bat >/dev/null 2>&1; then
    preview_cmd='bat --color=always --style=plain --highlight-line {2} {1}'
  elif command -v batcat >/dev/null 2>&1; then
    preview_cmd='batcat --color=always --style=plain --highlight-line {2} {1}'
  else
    preview_cmd='sed -n "1,200p" {1}'
  fi
  rg --line-number --column --smart-case "$q" . \
    | fzf --delimiter ':' --height=70% --layout=reverse --border \
      --preview "$preview_cmd" \
    | awk -F: '{print $1":"$2":"$3}' \
    | xargs -r "$EDITOR"
}
fkill() {
  local pid
  pid="$(ps -ef | sed 1d | fzf --height=60% --layout=reverse --border --prompt='fkill > ' | awk '{print $2}')"
  [ -n "$pid" ] && kill -9 "$pid"
}
tnotes() {
  local f="$SCRIPTS_HOME/docs/NOTES.md"
  mkdir -p "$(dirname "$f")"
  [ -f "$f" ] || touch "$f"
  "$EDITOR" "$f"
}
pkillport() {
  if [[ -n "${SCRIPTS_BIN:-}" && -x "$SCRIPTS_BIN/port-kill" ]]; then
    "$SCRIPTS_BIN/port-kill" "$@"
  else
    print -u2 -- "pkillport: port-kill script not found"
    return 127
  fi
}
extract() {
  if [ -f "$1" ]; then
    case "$1" in
      *.tar.bz2) tar xjf "$1" ;;
      *.tar.gz) tar xzf "$1" ;;
      *.bz2) bunzip2 "$1" ;;
      *.rar) unrar x "$1" ;;
      *.gz) gunzip "$1" ;;
      *.tar) tar xf "$1" ;;
      *.tbz2) tar xjf "$1" ;;
      *.tgz) tar xzf "$1" ;;
      *.zip) unzip "$1" ;;
      *.Z) uncompress "$1" ;;
      *.7z) 7z x "$1" ;;
      *) echo "'$1' cannot be extracted via extract()" ;;
    esac
  else
    echo "'$1' is not a valid file"
  fi
}
alias dive="docker run --rm -it -v /var/run/docker.sock:/var/run/docker.sock wagoodman/dive"

# Clipboard helpers (Wayland/X11 safe fallbacks)
clipcopy() {
  if command -v wl-copy >/dev/null 2>&1; then
    wl-copy
  elif command -v xclip >/dev/null 2>&1; then
    xclip -selection clipboard
  else
    echo "No clipboard tool found (need wl-copy or xclip)"
    return 1
  fi
}
clippaste() {
  if command -v wl-paste >/dev/null 2>&1; then
    wl-paste
  elif command -v xclip >/dev/null 2>&1; then
    xclip -selection clipboard -o
  else
    echo "No clipboard tool found (need wl-paste or xclip)"
    return 1
  fi
}
jclip() {
  clippaste | jq-easy pretty
}

# Power profile helper (Arch power-profiles-daemon)
# Usage: pp [status|power-saver|balanced|performance]
pp() {
  if ! command -v powerprofilesctl >/dev/null 2>&1; then
    echo "powerprofilesctl is not installed"
    return 1
  fi

  case "${1:-status}" in
    power-saver|balanced|performance)
      powerprofilesctl set "$1" >/dev/null 2>&1 || return 1
      powerprofilesctl get
      ;;
    status)
      powerprofilesctl get
      ;;
    *)
      echo "usage: pp [status|power-saver|balanced|performance]"
      return 1
      ;;
  esac
}
alias ppb='pp power-saver'
alias ppd='pp balanced'
alias ppp='pp performance'

# Combined power + GPU status
pstatus() {
  if ! command -v powerprofilesctl >/dev/null 2>&1; then
    echo "powerprofilesctl is not installed"
    return 1
  fi

  echo "== Power =="
  powerprofilesctl get
  if command -v nvidia-smi >/dev/null 2>&1; then
    echo
    echo "== NVIDIA =="
    nvidia-smi --query-gpu=name,driver_version,pstate,temperature.gpu,utilization.gpu,memory.used,memory.total --format=csv,noheader
  fi
}

# Battery summary (renamed to avoid conflict with 'bat')
# Usage: batt
batt() {
  if ! command -v upower >/dev/null 2>&1; then
    echo "upower is not installed"
    return 1
  fi

  local bat_dev
  bat_dev="$(upower -e | rg -m1 'battery|BAT')"
  if [ -z "$bat_dev" ]; then
    echo "No battery device found"
    return 1
  fi

  local summary
  summary="$(upower -i "$bat_dev" | awk '
    /^[[:space:]]*(vendor|model|serial|state|warning-level|percentage|time to empty|time to full|energy|energy-empty|energy-full|energy-full-design|energy-rate|voltage|charge-cycles|capacity|technology|temperature):/ {print}
  ')"
  if [ -n "$summary" ]; then
    printf '%s\n' "$summary"
  else
    upower -i "$bat_dev" | sed -n '1,60p'
  fi
}

# Local LLM aliases
alias llama-gemma="llama-start gemma"
alias llama-code="llama-start code"
alias llama-status="curl -s http://127.0.0.1:8000/v1/models | jq '.data[0].id' 2>/dev/null || echo 'Server not running'"
