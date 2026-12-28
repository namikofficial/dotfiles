# 00-env.zsh — core environment, shell behavior, and local secrets.

# Android belongs to the workstation environment, not one project's config.
if [[ -r "$HOME/.config/dotfiles/android-env.sh" ]]; then
  source "$HOME/.config/dotfiles/android-env.sh"
fi

# Color support for prompt/completion, plus time/stat builtins.
autoload -Uz colors && colors
zmodload zsh/datetime 2>/dev/null || true
zmodload -F zsh/stat b:zstat 2>/dev/null || true

# Shared cache directory used by shell caches and completion snapshots.
mkdir -p "$HOME/.cache/zsh" "$HOME/.cache/zsh/completions"

# Resolve the optional private scripts checkout. It may be absent in a fresh
# clone; every consumer below guards its use.
if [[ -z "${SCRIPTS_HOME:-}" ]]; then
  for scripts_candidate in \
    "${DOTFILES_HOME:-}/private/scripts" \
    "$HOME/Documents/code/scripts" \
    "$HOME/dev/personal-scripts"; do
    if [[ -d "$scripts_candidate" ]]; then
      SCRIPTS_HOME="$scripts_candidate"
      break
    fi
  done
fi
SCRIPTS_HOME="${SCRIPTS_HOME:-${DOTFILES_HOME:-}/private/scripts}"
SCRIPTS_BIN="${SCRIPTS_BIN:-$SCRIPTS_HOME/bin}"
export DOTFILES_HOME SCRIPTS_HOME SCRIPTS_BIN
unset scripts_candidate

# Local Google GTM/Analytics OAuth files stay outside the dotfiles repository.
# These variables contain paths only; credentials and tokens are never tracked.
export GTM_CREDENTIALS_FILE="${GTM_CREDENTIALS_FILE:-$HOME/.config/gtm-mcp/credentials.json}"
export GTM_TOKEN_FILE="${GTM_TOKEN_FILE:-$HOME/.config/gtm-mcp/token.json}"
export GOOGLE_APPLICATION_CREDENTIALS="${GOOGLE_APPLICATION_CREDENTIALS:-$HOME/.config/gcloud/application_default_credentials.json}"

# Shell behavior
setopt autocd interactive_comments noclobber no_beep always_last_prompt nomatch
unsetopt autolist
bindkey -e

# Neovim is the managed editor in this workstation configuration. Respect an
# existing explicit choice, but make interactive tools agree by default.
export EDITOR="${EDITOR:-nvim}"
export VISUAL="${VISUAL:-$EDITOR}"
export GIT_EDITOR="${GIT_EDITOR:-$EDITOR}"

# Android Studio / JVM / Unreal Engine / OpenCode environment.
export ANDROID_STUDIO="${ANDROID_STUDIO:-$HOME/.local/opt/android-studio}"
export _JAVA_AWT_WM_NONREPARENTING=1
export UE_ROOT="${UE_ROOT:-$HOME/Games/UnrealEngine/UE_5.8.3}"
export OPENCODE_EXPERIMENTAL_LSP_TOOL=true
export BUN_INSTALL="${BUN_INSTALL:-$HOME/.bun}"

# mise owns per-project runtimes (Node/Python/etc.) and reads .mise.toml,
# .nvmrc and .python-version without a per-directory nvm startup cost.
export MISE_IDIOMATIC_VERSION_FILE_ENABLE_TOOLS="${MISE_IDIOMATIC_VERSION_FILE_ENABLE_TOOLS:-node,python}"

# Small TTL cache for expensive shell lookups.
zsh_cache_run() {
  emulate -L zsh
  local key="$1"
  local ttl="${2:-60}"
  shift 2

  local safe_key="${key//[^A-Za-z0-9_.-]/_}"
  local cache_file="$HOME/.cache/zsh/${safe_key}.cache"
  local age=999999
  typeset -A _cache_stat

  if [[ -f "$cache_file" ]] && zstat -H _cache_stat -F %s +mtime "$cache_file" 2>/dev/null; then
    age=$(( EPOCHSECONDS - _cache_stat[mtime] ))
  fi

  if (( age < ttl )); then
    cat "$cache_file"
    return 0
  fi

  local out
  out="$("$@" 2>/dev/null || true)"
  print -r -- "$out" >| "$cache_file"
  print -r -- "$out"
}

# Local secrets are never tracked in this repository. They are materialized
# into ~/.config/dotfiles/secrets.env (0600) from the optional private/scripts
# SOPS/age templates; see docs/RUNBOOK.md for rotation and direnv templates.
if [[ -r "$HOME/.config/dotfiles/secrets.env" ]]; then
  if (( $+commands[stat] )); then
    _secrets_perm="$(stat -c '%a' "$HOME/.config/dotfiles/secrets.env" 2>/dev/null)"
    if [[ -n "$_secrets_perm" && "$_secrets_perm" != "600" && "$_secrets_perm" != "400" ]]; then
      print -u2 -r -- "zsh: warning: ~/.config/dotfiles/secrets.env has mode $_secrets_perm (recommended 600)"
    fi
    unset _secrets_perm
  fi
  set -a
  source "$HOME/.config/dotfiles/secrets.env"
  set +a
fi
