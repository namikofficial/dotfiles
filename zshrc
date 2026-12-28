# Suppress zsh-syntax-highlighting "unhandled ZLE widget" warnings globally.
# Keep this at the top so it applies even if the plugin is sourced early.
typeset -g ZSH_HIGHLIGHT_WARNINGS=0

# Android belongs to the workstation environment, not one project's config.
if [ -r "$HOME/.config/dotfiles/android-env.sh" ]; then
  source "$HOME/.config/dotfiles/android-env.sh"
fi

# Color support for prompt/completion
autoload -Uz colors && colors
zmodload zsh/datetime

# Centralize repo locations so we can source shared configs from here.
zshrc_source="${(%):-%N}"
if command -v readlink >/dev/null 2>&1; then
  zshrc_source="$(readlink -f -- "$zshrc_source" 2>/dev/null || print -r -- "${zshrc_source:A}")"
else
  zshrc_source="${zshrc_source:A}"
fi
zshrc_dir="${zshrc_source:h}"
if [[ -f "$zshrc_dir/aliases.zsh" ]]; then
  DOTFILES_HOME="$zshrc_dir"
elif [[ -z "${DOTFILES_HOME:-}" ]]; then
  DOTFILES_HOME="${zshrc_source:h}"
fi

if [[ -z "${SCRIPTS_HOME:-}" ]]; then
  for scripts_candidate in \
    "$DOTFILES_HOME/private/scripts" \
    "$HOME/Documents/code/scripts" \
    "$HOME/dev/personal-scripts"; do
    if [[ -d "$scripts_candidate" ]]; then
      SCRIPTS_HOME="$scripts_candidate"
      break
    fi
  done
fi

SCRIPTS_HOME="${SCRIPTS_HOME:-$DOTFILES_HOME/private/scripts}"
SCRIPTS_BIN="${SCRIPTS_BIN:-$SCRIPTS_HOME/bin}"
export DOTFILES_HOME SCRIPTS_HOME SCRIPTS_BIN
unset zshrc_source zshrc_dir scripts_candidate

# Local Google GTM/Analytics OAuth files stay outside the dotfiles repository.
# These variables contain paths only; credentials and tokens are never tracked.
export GTM_CREDENTIALS_FILE="${GTM_CREDENTIALS_FILE:-$HOME/.config/gtm-mcp/credentials.json}"
export GTM_TOKEN_FILE="${GTM_TOKEN_FILE:-$HOME/.config/gtm-mcp/token.json}"
export GOOGLE_APPLICATION_CREDENTIALS="${GOOGLE_APPLICATION_CREDENTIALS:-$HOME/.config/gcloud/application_default_credentials.json}"

# Optional startup profiler.
if [[ "${ZSH_PROFILE_STARTUP:-0}" == "1" ]]; then
  zmodload zsh/zprof
  typeset -g __ZSH_STARTUP_BEGIN_MS="${EPOCHREALTIME}"
fi

# Shell behavior
setopt autocd interactive_comments noclobber no_beep
setopt hist_ignore_all_dups hist_ignore_space hist_reduce_blanks hist_save_no_dups
setopt share_history append_history inc_append_history extended_history hist_fcntl_lock
setopt always_last_prompt
# Disable classic "do you wish to see all ... possibilities" prompts.
# Ambiguous completion should defer to the configured completion UI instead.
unsetopt autolist
# Keep unmatched globs explicit to avoid accidental wildcard typos.
setopt nomatch
bindkey -e
typeset -U path PATH

# Neovim is the managed editor in this workstation configuration. Respect an
# existing explicit choice, but make interactive tools agree by default.
export EDITOR="${EDITOR:-nvim}"
export VISUAL="${VISUAL:-$EDITOR}"
export GIT_EDITOR="${GIT_EDITOR:-$EDITOR}"

# History
HISTSIZE=10000
SAVEHIST=10000
HISTFILE=~/.zsh_history

# Repair common history corruption (NUL bytes) once, with backup.
if [ -f "$HISTFILE" ] && [ "$(LC_ALL=C tr -cd '\000' < "$HISTFILE" | wc -c)" -gt 0 ]; then
  hist_backup="${HISTFILE}.corrupt.$(date +%Y%m%d_%H%M%S)"
  hist_tmp="${HISTFILE}.tmp.$$"
  cp "$HISTFILE" "$hist_backup"
  tr -d '\000' < "$hist_backup" >| "$hist_tmp"
  mv "$hist_tmp" "$HISTFILE"
  chmod 600 "$HISTFILE"
  echo "zsh: repaired history file (backup: $hist_backup)" >&2
  unset hist_backup
  unset hist_tmp
fi

# Completion setup
mkdir -p "$HOME/.cache/zsh"

# Completion list behavior:
# - Keep a high LISTMAX for direct listing widgets.
# - The classic AUTO_LIST prompt is disabled above so TAB never asks for confirmation.
LISTMAX=999999

# zsh-completions (must be in fpath before compinit)
if [ -d "$HOME/.local/share/zsh/site-functions" ]; then
  fpath=("$HOME/.local/share/zsh/site-functions" $fpath)
fi
if [ -d "$HOME/.local/share/zsh/plugins/zsh-completions/src" ]; then
  fpath=("$HOME/.local/share/zsh/plugins/zsh-completions/src" $fpath)
fi

autoload -Uz compinit
zmodload -F zsh/stat b:zstat 2>/dev/null || true
zcompdump_file="$HOME/.cache/zsh/.zcompdump"
zcompdump_refresh_days="${ZCOMPDUMP_REFRESH_DAYS:-7}"
zcompdump_age_seconds=$(( zcompdump_refresh_days * 86400 ))
zcompdump_is_fresh=0
if [[ -f "$zcompdump_file" ]]; then
  typeset -A _zstat_data
  if zstat -H _zstat_data -F %s +mtime "$zcompdump_file" 2>/dev/null; then
    if (( EPOCHSECONDS - _zstat_data[mtime] < zcompdump_age_seconds )); then
      zcompdump_is_fresh=1
    fi
  fi
fi
if (( zcompdump_is_fresh )); then
  compinit -C -d "$zcompdump_file"
else
  compinit -d "$zcompdump_file"
fi
unset zcompdump_file zcompdump_refresh_days zcompdump_age_seconds zcompdump_is_fresh _zstat_data

zstyle ':completion:*' auto-description 'specify: %d'
zstyle ':completion:*' completer _expand _complete _correct _approximate
zstyle ':completion:*' format 'Completing %d'
zstyle ':completion:*' group-name ''
zstyle ':completion:*' list-lines 24
zstyle ':completion:*' matcher-list '' 'm:{a-z}={A-Z}' 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=* l:|=*'
zstyle ':completion:*' menu no-select
zstyle ':completion:*' select-prompt '%SScrolling active: current selection at %p%s'
zstyle ':completion:*' use-compctl false
zstyle ':completion:*' verbose true
zstyle ':completion:*:*:kill:*:processes' list-colors '=(#b) #([0-9]#)*=0=01;31'
zstyle ':completion:*:kill:*' command 'ps -u $USER -o pid,%cpu,tty,cputime,cmd'

if command -v dircolors >/dev/null 2>&1; then
  eval "$(dircolors -b)"
  zstyle ':completion:*:default' list-colors ${(s.:.)LS_COLORS}
fi

# Startup checks live in a small sourced fragment so this entrypoint stays focused.
if [ -f "$DOTFILES_HOME/zsh/startup.zsh" ]; then
  source "$DOTFILES_HOME/zsh/startup.zsh"
fi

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

# Colorful ls defaults (prefer eza)
if command -v eza >/dev/null 2>&1; then
  alias ls='eza --icons=auto --group-directories-first'
  alias ll='eza -lah --icons=auto --group-directories-first --git'
elif ls --color=auto -d . >/dev/null 2>&1; then
  alias ls='ls --color=auto -hF'
  alias ll='ls -la'
elif ls -G -d . >/dev/null 2>&1; then
  alias ls='ls -G -hF'
  alias ll='ls -la'
fi

# Unified list presets across eza/GNU/BSD ls.
_ls_unified() {
  emulate -L zsh
  local mode="$1"
  shift || true
  if command -v eza >/dev/null 2>&1; then
    case "$mode" in
      all) eza -la --icons=auto --group-directories-first "$@" ;;
      time) eza -lah --sort=modified --icons=auto --group-directories-first "$@" ;;
      size) eza -lah --sort=size --icons=auto --group-directories-first "$@" ;;
      *) eza --icons=auto --group-directories-first "$@" ;;
    esac
    return 0
  fi

  if ls --color=auto -d . >/dev/null 2>&1; then
    case "$mode" in
      all) command ls -lah --color=auto "$@" ;;
      time) command ls -lath --color=auto "$@" ;;
      size) command ls -laSh --color=auto "$@" ;;
      *) command ls -hF --color=auto "$@" ;;
    esac
    return 0
  fi

  if ls -G -d . >/dev/null 2>&1; then
    case "$mode" in
      all) command ls -lahG "$@" ;;
      time) command ls -latGh "$@" ;;
      size) command ls -laSGh "$@" ;;
      *) command ls -hFG "$@" ;;
    esac
    return 0
  fi
}
# Avoid stale aliases breaking function definitions when re-sourcing zshrc.
unalias la lt lS 2>/dev/null

la() { _ls_unified all "$@"; }
lt() { _ls_unified time "$@"; }
lS() { _ls_unified size "$@"; }

# Auto-ls controls:
#   AUTO_LS=1 opts into automatic listing after cd
#   AUTO_LS_MAX_ENTRIES limits auto-ls output size in large directories
# Keep this opt-in: changing directories must not produce unsolicited output.
AUTO_LS="${AUTO_LS:-0}"
AUTO_LS_MAX_ENTRIES="${AUTO_LS_MAX_ENTRIES:-50}"

_auto_ls_list() {
  emulate -L zsh
  if command -v eza >/dev/null 2>&1; then
    eza -a --icons=auto --group-directories-first
  elif ls --color=auto -d . >/dev/null 2>&1; then
    command ls -AhF --color=auto
  elif ls -G -d . >/dev/null 2>&1; then
    command ls -AhFG
  else
    command ls -AhF
  fi
}

inspect_dir() {
  emulate -L zsh
  local -a args
  args=("$@")
  if command -v eza >/dev/null 2>&1; then
    eza -lah --icons=auto --group-directories-first -- "${args[@]}"
  elif ls --color=auto -d . >/dev/null 2>&1; then
    command ls -lah --color=auto -- "${args[@]}"
  elif ls -G -d . >/dev/null 2>&1; then
    command ls -lahG -- "${args[@]}"
  else
    command ls -lah -- "${args[@]}"
  fi
}
alias lsi='inspect_dir'

# Auto-list directory contents after changing directories (works for cd + autocd).
auto_ls_chpwd() {
  emulate -L zsh
  [[ "$AUTO_LS" == "0" ]] && return 0
  [[ -o interactive ]] || return 0

  integer max_entries=50
  if [[ "$AUTO_LS_MAX_ENTRIES" == <-> ]] && (( AUTO_LS_MAX_ENTRIES > 0 )); then
    max_entries=$AUTO_LS_MAX_ENTRIES
  fi

  local -a entries
  entries=( *(DN) )
  integer total_entries=${#entries}

  if ! [[ -t 1 ]]; then
    _auto_ls_list
    return 0
  fi

  print -P "%B%F{blue}auto-ls%f%b %F{8}(${PWD:t})%f"
  if (( total_entries > max_entries )); then
    print -P "%F{yellow}${total_entries}%f entries here; use %F{cyan}lsi%f for a full listing or %F{cyan}la%f/%F{cyan}lt%f for structured views"
    return 0
  fi

  _auto_ls_list
}
typeset -ga chpwd_functions
if (( ${chpwd_functions[(Ie)auto_ls_chpwd]} == 0 )); then
  chpwd_functions+=(auto_ls_chpwd)
fi

# Startup behavior controls
ZSH_LAZY_LOAD_HEAVY="${ZSH_LAZY_LOAD_HEAVY:-1}"
ZSH_FAST_STARTUP="${ZSH_FAST_STARTUP:-1}"
# Keep extra UX plugins enabled by default (alias hints, etc.).
# Set ZSH_ENABLE_EXTRA_PLUGINS=0 manually if you want an ultra-minimal shell.
ZSH_ENABLE_EXTRA_PLUGINS="${ZSH_ENABLE_EXTRA_PLUGINS:-1}"

# NVM init (lazy by default)
resolve_nvm_dir() {
  emulate -L zsh
  local -a candidates
  candidates=()

  [ -n "${NVM_DIR:-}" ] && candidates+=("$NVM_DIR")
  [ -n "${XDG_CONFIG_HOME:-}" ] && candidates+=("$XDG_CONFIG_HOME/nvm")
  candidates+=("$HOME/.config/nvm" "$HOME/.nvm")

  local dir
  for dir in "${candidates[@]}"; do
    [ -n "$dir" ] || continue
    if [ -s "$dir/nvm.sh" ] || [ -L "$dir/nvm.sh" ] || [ -d "$dir/versions" ]; then
      print -r -- "$dir"
      return 0
    fi
  done

  print -r -- "${XDG_CONFIG_HOME:-$HOME/.config}/nvm"
}

export NVM_DIR="$(resolve_nvm_dir)"
unset -f resolve_nvm_dir

_load_nvm() {
  if [ -s "$NVM_DIR/nvm.sh" ]; then
    . "$NVM_DIR/nvm.sh"
  elif [ -r /usr/share/nvm/init-nvm.sh ]; then
    . /usr/share/nvm/init-nvm.sh
  fi
}
if [ -s "$NVM_DIR/nvm.sh" ] || [ -r /usr/share/nvm/init-nvm.sh ]; then
  if [[ "$ZSH_LAZY_LOAD_HEAVY" == "1" ]]; then
    nvm() {
      unset -f nvm
      _load_nvm
      nvm "$@"
    }
  elif ! command -v nvm >/dev/null 2>&1; then
    _load_nvm
  fi
fi

# Ensure common user bin paths are present (without duplicates).
for user_bin in \
  "$HOME/.local/bin" \
  "$HOME/.cargo/bin" \
  "$HOME/.minimax-code/bin" \
  "$HOME/bin"; do
  [ -d "$user_bin" ] && path=("$user_bin" $path)
done

# Kage substrate entrypoint (desktop command/runtime orchestrator)
alias kage="$HOME/.config/hypr/scripts/kage"

find_codex_bin_dir() {
  emulate -L zsh
  typeset -a node_dirs
  node_dirs=("$NVM_DIR"/versions/node/*(/Nom))
  local dir
  for dir in "${node_dirs[@]}"; do
    [ -x "$dir/bin/codex" ] || continue
    print -r -- "$dir/bin"
    return 0
  done
  for codex_bin in "$HOME"/.vscode/extensions/openai.chatgpt-*-linux-x64/bin/linux-x86_64/codex(N); do
    [ -x "$codex_bin" ] || continue
    print -r -- "${codex_bin:h}"
    return 0
  done
  return 1
}

# Ensure codex CLI stays available even if Node/NVM PATH state changes.
if ! command -v codex >/dev/null 2>&1; then
  codex_bin_dir="$(zsh_cache_run codex_bin_dir 600 find_codex_bin_dir)"
  [ -n "$codex_bin_dir" ] && path=("$codex_bin_dir" $path)
fi

# GitHub Copilot shell aliases (safe no-op when not installed).
if command -v gh >/dev/null 2>&1; then
  if gh extension list 2>/dev/null | rg -q 'github/gh-copilot'; then
    eval "$(gh copilot alias -- zsh)"
  fi
elif command -v github-copilot-cli >/dev/null 2>&1; then
  eval "$(github-copilot-cli alias -- zsh)"
fi

# Android SDK paths and JAVA_HOME come from android-env.sh, sourced at the top.

# Android Studio
export ANDROID_STUDIO="$HOME/.local/opt/android-studio"
export _JAVA_AWT_WM_NONREPARENTING=1

# Gradle (optional standalone install; projects normally use ./gradlew)
if [ -d "$HOME/gradle/gradle-8.13/bin" ]; then
  export GRADLE_HOME="$HOME/gradle/gradle-8.13"
  path=("$GRADLE_HOME/bin" $path)
fi

# Unreal Engine (precompiled Linux build, extracted outside this repository)
export UE_ROOT="${UE_ROOT:-$HOME/Games/UnrealEngine/UE_5.8.3}"
if [ -x "$UE_ROOT/Engine/Binaries/Linux/UnrealEditor" ]; then
  # The NVIDIA dGPU cannot present to native Wayland surfaces here (Hyprland runs
  # on Intel), so UE exits with "Cannot find a compatible Vulkan device that
  # supports surface presentation". XWayland + PRIME offload keeps it on NVIDIA.
  alias unreal='SDL_VIDEODRIVER=x11 __NV_PRIME_RENDER_OFFLOAD=1 __VK_LAYER_NV_optimus=NVIDIA_only "$UE_ROOT/Engine/Binaries/Linux/UnrealEditor"'
fi

# Zoxide (smarter cd)
if command -v zoxide >/dev/null 2>&1; then
  eval "$(zoxide init zsh)"
fi

# FZF (fuzzy finder, lazy integration by default)
_fzf_integration_loaded=0
load_fzf_integration() {
  (( _fzf_integration_loaded )) && return 0
  _fzf_integration_loaded=1
  if (( $+commands[fzf] )); then
    local fzf_init
    if fzf_init="$(command fzf --zsh 2>/dev/null)" && [[ -n "$fzf_init" ]]; then
      eval "$fzf_init"
      return 0
    fi
  fi
  [ -f /usr/share/doc/fzf/examples/key-bindings.zsh ] && source /usr/share/doc/fzf/examples/key-bindings.zsh
  [ -f /usr/share/doc/fzf/examples/completion.zsh ] && source /usr/share/doc/fzf/examples/completion.zsh
}
if (( $+commands[fzf] )); then
  if command -v fd >/dev/null 2>&1; then
    export FZF_DEFAULT_COMMAND='fd --type f --hidden --follow --exclude .git'
    export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
    export FZF_ALT_C_COMMAND='fd --type d --hidden --follow --exclude .git'
  fi
  export FZF_DEFAULT_OPTS="--height=55% --layout=reverse --border=rounded --info=inline-right --pointer='>' --marker='*' --color=fg:#d0d0d0,bg:#11111b,hl:#f5c2e7,fg+:#ffffff,bg+:#313244,hl+:#89b4fa,prompt:#a6e3a1,pointer:#f38ba8,marker:#fab387,info:#94e2d5"
  if [[ "$ZSH_LAZY_LOAD_HEAVY" == "1" ]]; then
    fzf() {
      load_fzf_integration
      command fzf "$@"
    }
  else
    load_fzf_integration
  fi
fi

# Wallpaper-driven shell tool theme overrides (fzf, bat, lazygit).
if [ -f "$HOME/.cache/hypr/theme-shell.zsh" ]; then
  source "$HOME/.cache/hypr/theme-shell.zsh"
fi

# fzf-git.sh (Ctrl-g shortcuts for git objects)
if [[ "$ZSH_ENABLE_EXTRA_PLUGINS" == "1" ]]; then
  if [ -f "$HOME/.local/share/zsh/plugins/fzf-git.sh/fzf-git.sh" ]; then
    source "$HOME/.local/share/zsh/plugins/fzf-git.sh/fzf-git.sh"
  fi
fi

# fzf-tab (interactive fuzzy completion menu)
fzf_tab_loaded=0
for plugin in \
  "$HOME/.local/share/zsh/plugins/fzf-tab/fzf-tab.plugin.zsh" \
  /usr/share/zsh/plugins/fzf-tab/fzf-tab.plugin.zsh \
  /usr/share/fzf-tab/fzf-tab.plugin.zsh; do
  [ -f "$plugin" ] || continue
  source "$plugin"
  fzf_tab_loaded=1
  break
done
if (( fzf_tab_loaded )); then
  zstyle ':fzf-tab:*' fzf-flags '--height=55% --layout=reverse --border --info=inline-right'
  zstyle ':fzf-tab:*' fzf-command fzf
  zstyle ':fzf-tab:*' switch-group ',' '.'
  zstyle ':fzf-tab:complete:cd:*' fzf-preview 'if command -v eza >/dev/null 2>&1; then eza --icons=auto -1 --group-directories-first --color=always -- "$realpath" 2>/dev/null; else ls --color=always -1 -- "$realpath" 2>/dev/null; fi'
fi
unset fzf_tab_loaded

# direnv (project-local env loading)
if command -v direnv >/dev/null 2>&1; then
  eval "$(direnv hook zsh)"
fi

# Keep Up/Down arrow history behavior stable even if plugins (e.g. Atuin) rebind keys.
rebind_history_navigation_keys() {
  emulate -L zsh

  # Up/Down policy:
  # - Up: prefer Atuin search when available.
  # - Down: prefer autocomplete's completion-aware selector.
  local fallback_up="up-line-or-history"
  local fallback_down="down-line-or-history"

  if zle -l | command grep -Eq '^atuin-up-search([[:space:]]|$)'; then
    fallback_up="atuin-up-search"
  elif zle -l | command grep -Eq '^up-line-or-search([[:space:]]|$)'; then
    fallback_up="up-line-or-search"
  elif zle -l | command grep -Eq '^history-substring-search-up([[:space:]]|$)'; then
    fallback_up="history-substring-search-up"
  fi

  if zle -l | command grep -Eq '^down-line-or-select([[:space:]]|$)'; then
    fallback_down="down-line-or-select"
  elif zle -l | command grep -Eq '^history-substring-search-down([[:space:]]|$)'; then
    fallback_down="history-substring-search-down"
  fi

  local keymap
  for keymap in emacs viins vicmd; do
    local up_widget="$fallback_up"
    local down_widget="$fallback_down"

    bindkey -M "$keymap" '^[[A' "$up_widget" 2>/dev/null || true
    bindkey -M "$keymap" '^[OA' "$up_widget" 2>/dev/null || true
    bindkey -M "$keymap" '^[[B' "$down_widget" 2>/dev/null || true
    bindkey -M "$keymap" '^[OB' "$down_widget" 2>/dev/null || true
  done
}

# atuin (better shell history)
_atuin_loaded=0
load_atuin_integration() {
  (( _atuin_loaded )) && return 0
  eval "$(command atuin init zsh)"
  rebind_history_navigation_keys
  _atuin_loaded=1
}
if command -v atuin >/dev/null 2>&1; then
  load_atuin_integration
fi

# pay-respects (modern command correction + command-not-found)
if command -v pay-respects >/dev/null 2>&1; then
  eval "$(pay-respects zsh --alias fuck)"
fi

# zsh-you-should-use (teaches aliases)
if [[ "$ZSH_ENABLE_EXTRA_PLUGINS" == "1" ]]; then
  for plugin in \
    "$HOME/.local/share/zsh/plugins/zsh-you-should-use/you-should-use.plugin.zsh" \
    /usr/share/zsh/plugins/zsh-you-should-use/you-should-use.plugin.zsh; do
    [ -f "$plugin" ] || continue
    # NOTE: plugin enables hardcore if the variable merely exists (even "0")
    unset YSU_HARDCORE
    export YSU_MODE=BESTMATCH
    source "$plugin"
    break
  done
fi

# zsh-vi-mode (Vim motions in command line editing)
if [[ "$ZSH_ENABLE_EXTRA_PLUGINS" == "1" ]]; then
  for plugin in \
    "$HOME/.local/share/zsh/plugins/zsh-vi-mode/zsh-vi-mode.plugin.zsh" \
    /usr/share/zsh/plugins/zsh-vi-mode/zsh-vi-mode.plugin.zsh; do
    [ -f "$plugin" ] && source "$plugin" && break
  done
fi

# Optional plugins (if installed)
# Enable zsh-autocomplete by default for live completion menus while typing.
# Set ENABLE_ZSH_AUTOCOMPLETE=0 to disable it for a given session.
ENABLE_ZSH_AUTOCOMPLETE="${ENABLE_ZSH_AUTOCOMPLETE:-1}"
if [[ "$ENABLE_ZSH_AUTOCOMPLETE" == "1" ]]; then
  for plugin in \
    "$HOME/.local/share/zsh/plugins/zsh-autocomplete/zsh-autocomplete.plugin.zsh" \
    /usr/share/zsh/plugins/zsh-autocomplete/zsh-autocomplete.plugin.zsh; do
    [ -f "$plugin" ] && source "$plugin" && break
  done
fi

for plugin in \
  "$HOME/.local/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh" \
  /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh \
  /usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh; do
  [ -f "$plugin" ] && source "$plugin" && break
done
# Prefer Atuin, but always fall back to normal history suggestions while typing.
typeset -ga ZSH_AUTOSUGGEST_STRATEGY
ZSH_AUTOSUGGEST_STRATEGY=(atuin history completion)
ZSH_AUTOSUGGEST_USE_ASYNC=1
ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='fg=#6c7086'

# Completion navigation:
# - TAB accepts a visible autosuggestion first; otherwise it performs normal completion.
# - Shift+TAB expands/reverse-cycles where supported.
smart_tab_complete() {
  emulate -L zsh
  if [[ -n "${POSTDISPLAY:-}" ]] && zle -l | command grep -Eq '^autosuggest-accept([[:space:]]|$)'; then
    zle autosuggest-accept
    return 0
  fi
  zle expand-or-complete
}
zle -N smart_tab_complete
bindkey '^I' smart_tab_complete
bindkey -M emacs '^I' smart_tab_complete 2>/dev/null || true
bindkey -M viins '^I' smart_tab_complete 2>/dev/null || true
bindkey '^[[Z' reverse-menu-complete
bindkey -M emacs '^[[Z' reverse-menu-complete 2>/dev/null || true
bindkey -M viins '^[[Z' reverse-menu-complete 2>/dev/null || true

# Make Kitty-style word-motion keys behave consistently in both emacs and vi insert mode.
bindkey '^[b' backward-word
bindkey '^[f' forward-word
bindkey '^[[1;5D' backward-word
bindkey '^[[1;5C' forward-word
bindkey '^[^?' backward-kill-word
bindkey '^[\b' backward-kill-word
bindkey -M emacs '^[b' backward-word 2>/dev/null || true
bindkey -M emacs '^[f' forward-word 2>/dev/null || true
bindkey -M emacs '^[[1;5D' backward-word 2>/dev/null || true
bindkey -M emacs '^[[1;5C' forward-word 2>/dev/null || true
bindkey -M emacs '^[^?' backward-kill-word 2>/dev/null || true
bindkey -M emacs '^[\b' backward-kill-word 2>/dev/null || true
bindkey -M viins '^[b' backward-word 2>/dev/null || true
bindkey -M viins '^[f' forward-word 2>/dev/null || true
bindkey -M viins '^[[1;5D' backward-word 2>/dev/null || true
bindkey -M viins '^[[1;5C' forward-word 2>/dev/null || true
bindkey -M viins '^[^?' backward-kill-word 2>/dev/null || true
bindkey -M viins '^[\b' backward-kill-word 2>/dev/null || true

# Completion menu navigation keys (when menu selection is active).
bindkey -M menuselect '^[[A' up-line-or-history 2>/dev/null || true
bindkey -M menuselect '^[[B' down-line-or-history 2>/dev/null || true
bindkey -M menuselect '^I' down-line-or-history 2>/dev/null || true
bindkey -M menuselect '^[[Z' up-line-or-history 2>/dev/null || true

# Accept the current ghost suggestion with Ctrl-Space.
bindkey '^ ' autosuggest-accept
bindkey -M emacs '^ ' autosuggest-accept 2>/dev/null || true
bindkey -M viins '^ ' autosuggest-accept 2>/dev/null || true

# zsh-autopair
for plugin in \
  "$HOME/.local/share/zsh/plugins/zsh-autopair/autopair.zsh" \
  /usr/share/zsh/plugins/zsh-autopair/autopair.zsh; do
  [ -f "$plugin" ] && source "$plugin" && break
done

# zsh-history-substring-search
for plugin in \
  "$HOME/.local/share/zsh/plugins/zsh-history-substring-search/zsh-history-substring-search.zsh" \
  /usr/share/zsh/plugins/zsh-history-substring-search/zsh-history-substring-search.zsh; do
  [ -f "$plugin" ] || continue
  source "$plugin"
  bindkey '^[[A' history-substring-search-up
  bindkey '^[[B' history-substring-search-down
  bindkey '^P' history-substring-search-up
  bindkey '^N' history-substring-search-down
  rebind_history_navigation_keys
  break
done

# forgit (widgets / keybindings)
if [[ "$ZSH_ENABLE_EXTRA_PLUGINS" == "1" ]]; then
  for plugin in \
    "$HOME/.local/share/zsh/plugins/forgit/forgit.plugin.zsh" \
    /usr/share/zsh/plugins/forgit/forgit.plugin.zsh; do
    [ -f "$plugin" ] && source "$plugin" && break
  done
fi

# Source git functions AFTER forgit to override its aliases with our functions
if [ -f "$DOTFILES_HOME/zsh/git-functions.zsh" ]; then
  source "$DOTFILES_HOME/zsh/git-functions.zsh"
fi

typeset -gi __nox_syntax_highlight_loaded=0
for plugin in \
  "$HOME/.local/share/zsh/plugins/fast-syntax-highlighting/fast-syntax-highlighting.plugin.zsh" \
  /usr/share/zsh/plugins/fast-syntax-highlighting/fast-syntax-highlighting.plugin.zsh \
  /usr/share/zsh-fast-syntax-highlighting/fast-syntax-highlighting.plugin.zsh; do
  [ -f "$plugin" ] || continue
  { source "$plugin"; } 2>/dev/null
  __nox_syntax_highlight_loaded=1
  break
done

if (( ! __nox_syntax_highlight_loaded )); then
  for plugin in \
    "$HOME/.local/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" \
    /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh \
    /usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh; do
    [ -f "$plugin" ] && { source "$plugin"; } 2>/dev/null && break
  done
fi
unset __nox_syntax_highlight_loaded

# History/jump UX: Ctrl-r for Atuin search, Alt-c for fuzzy directory jump.
if [[ -o interactive ]]; then
  if zle -l | command grep -Eq '^atuin-search([[:space:]]|$)'; then
    bindkey '^R' atuin-search
    bindkey -M emacs '^R' atuin-search 2>/dev/null || true
    if zle -l | command grep -Eq '^atuin-search-viins([[:space:]]|$)'; then
      bindkey -M viins '^R' atuin-search-viins 2>/dev/null || true
    else
      bindkey -M viins '^R' atuin-search 2>/dev/null || true
    fi
  else
    bindkey '^R' history-incremental-search-backward
    bindkey -M emacs '^R' history-incremental-search-backward 2>/dev/null || true
    bindkey -M viins '^R' history-incremental-search-backward 2>/dev/null || true
  fi

  fzf_jump_widget() {
    emulate -L zsh
    command -v fzf >/dev/null 2>&1 || return 0

    local target=""
    if command -v zoxide >/dev/null 2>&1; then
      target="$(
        zoxide query -l 2>/dev/null |
          awk 'NF' |
          fzf --height=45% --layout=reverse --prompt='jump> ' \
            --preview='ls -la --color=always {} 2>/dev/null | head -n 80'
      )"
    fi

    [ -n "$target" ] || return 0
    cd "$target" || return 0
    zle reset-prompt
  }
  zle -N fzf_jump_widget
  bindkey '^[c' fzf_jump_widget
  bindkey -M emacs '^[c' fzf_jump_widget 2>/dev/null || true
  bindkey -M viins '^[c' fzf_jump_widget 2>/dev/null || true

  recent_projects_list() {
    emulate -L zsh
    command -v zoxide >/dev/null 2>&1 || return 0

    local dir root
    typeset -A seen_roots
    while IFS= read -r dir; do
      [ -d "$dir" ] || continue
      root="$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null || true)"
      [ -n "$root" ] || continue
      if [[ -n "${seen_roots[$root]:-}" ]]; then
        continue
      fi
      seen_roots[$root]=1
      print -r -- "$root"
    done < <(zoxide query -l 2>/dev/null)
  }

  fzf_projects_widget() {
    emulate -L zsh
    command -v fzf >/dev/null 2>&1 || return 0

    local target
    target="$(
      recent_projects_list |
        fzf --height=45% --layout=reverse --prompt='project> ' \
          --preview='ls -la --color=always {} 2>/dev/null | head -n 80'
    )"
    [ -n "$target" ] || return 0
    cd "$target" || return 0
    zle reset-prompt
  }
  zle -N fzf_projects_widget
  bindkey '^[p' fzf_projects_widget
  bindkey -M emacs '^[p' fzf_projects_widget 2>/dev/null || true
  bindkey -M viins '^[p' fzf_projects_widget 2>/dev/null || true

  rebind_history_navigation_keys
fi

# Compact RPROMPT with command duration + context (optional).
ENABLE_COMPACT_RPROMPT="${ENABLE_COMPACT_RPROMPT:-1}"
PROMPT_CMD_DURATION_MIN_MS="${PROMPT_CMD_DURATION_MIN_MS:-2000}"
SHOW_NODE_RPROMPT="${SHOW_NODE_RPROMPT:-0}"
typeset -g __cmd_started_ms=""
typeset -g __cmd_duration_seg=""

__now_ms() {
  printf '%.0f' "$(( EPOCHREALTIME * 1000 ))"
}

preexec_record_command_start() {
  __cmd_started_ms="$(__now_ms)"
}

update_compact_rprompt() {
  emulate -L zsh
  [[ "$ENABLE_COMPACT_RPROMPT" == "1" ]] || { RPROMPT=""; return 0; }

  local -a segs=()
  [ -n "$__cmd_duration_seg" ] && segs+=("$__cmd_duration_seg")
  [ -n "${DIRENV_DIR:-}" ] && segs+=("direnv")

  local branch dirty
  branch="$(git symbolic-ref --quiet --short HEAD 2>/dev/null || true)"
  if [ -n "$branch" ]; then
    dirty=""
    if ! git diff --quiet 2>/dev/null || ! git diff --cached --quiet 2>/dev/null; then
      dirty="*"
    fi
    segs+=("git:${branch}${dirty}")
  fi

  [ -n "${VIRTUAL_ENV:-}" ] && segs+=("py:${VIRTUAL_ENV:t}")
  if [[ "$SHOW_NODE_RPROMPT" == "1" ]] && command -v node >/dev/null 2>&1; then
    node_v="$(zsh_cache_run node_version 120 node -v)"
    [ -n "$node_v" ] && segs+=("node:${node_v#v}")
  fi

  RPROMPT="%F{7}${(j: | :)segs}%f"
}

precmd_update_prompt_timing() {
  emulate -L zsh
  if [[ -n "$__cmd_started_ms" ]]; then
    local now_ms elapsed_ms
    now_ms="$(__now_ms)"
    elapsed_ms=$(( now_ms - __cmd_started_ms ))
    if (( elapsed_ms >= PROMPT_CMD_DURATION_MIN_MS )); then
      __cmd_duration_seg="${elapsed_ms}ms"
    else
      __cmd_duration_seg=""
    fi
  fi
  __cmd_started_ms=""
  update_compact_rprompt
}

typeset -ga preexec_functions precmd_functions
(( ${preexec_functions[(Ie)preexec_record_command_start]} == 0 )) && preexec_functions+=(preexec_record_command_start)
(( ${precmd_functions[(Ie)precmd_update_prompt_timing]} == 0 )) && precmd_functions+=(precmd_update_prompt_timing)
(( ${preexec_functions[(Ie)kitty_update_title_preexec]} == 0 )) && preexec_functions+=(kitty_update_title_preexec)
(( ${precmd_functions[(Ie)kitty_update_title_precmd]} == 0 )) && precmd_functions+=(kitty_update_title_precmd)

# Aliases
# Then source main aliases
if [ -f "$DOTFILES_HOME/aliases.zsh" ]; then
  source "$DOTFILES_HOME/aliases.zsh"
fi
if [ -f "$DOTFILES_HOME/aliases.local.zsh" ]; then
  source "$DOTFILES_HOME/aliases.local.zsh"
fi
if [ -f "$DOTFILES_HOME/kitty/kitty-dashboard.zsh" ]; then
  source "$DOTFILES_HOME/kitty/kitty-dashboard.zsh"
fi

# Custom helpers
# MiniMax routing for the `claude` CLI is opt-in. Sourcing this file overrides
# `claude` to point at api.minimax.io, which also suppresses the claude.ai OAuth
# login and its connectors. Unset (the default) so `claude` uses the native
# subscription auth. Opt in per shell with NOXFLOW_CLAUDE_MINIMAX=1.
if [ "${NOXFLOW_CLAUDE_MINIMAX:-0}" = "1" ] && [ -r "$DOTFILES_HOME/shell/claude-minimax.sh" ]; then
  source "$DOTFILES_HOME/shell/claude-minimax.sh"
fi

fix-time() {
  sudo timedatectl set-ntp true || return 1
  if command -v chronyc >/dev/null 2>&1; then
    sudo systemctl restart chronyd >/dev/null 2>&1 || sudo systemctl restart chrony >/dev/null 2>&1 || true
    sudo chronyc makestep >/dev/null 2>&1 || true
  fi
  timedatectl status | sed -n '1,20p'
}

# Starship prompt (should be last)
eval "$(starship init zsh)"

(( ${+functions[kitty_dashboard_maybe_show]} )) && kitty_dashboard_maybe_show

if [[ "${ZSH_PROFILE_STARTUP:-0}" == "1" ]]; then
  startup_elapsed_ms=$(( (EPOCHREALTIME - __ZSH_STARTUP_BEGIN_MS) * 1000 ))
  printf 'zsh startup: %.2fms\n' "$startup_elapsed_ms"
  zprof
fi

# Local LLM aliases
alias llama-gemma="llama-start gemma"
alias llama-code="llama-start code"
alias llama-status="curl -s http://127.0.0.1:8000/v1/models | jq '.data[0].id' 2>/dev/null || echo 'Server not running'"


# Added by Antigravity CLI installer


# OpenClaw completion
[ -f "$HOME/.openclaw/completions/openclaw.zsh" ] && source "$HOME/.openclaw/completions/openclaw.zsh"

# Quiet completion policy for sessions where live autocomplete is disabled.
# When zsh-autocomplete is enabled, let the plugin own live listing behavior.
if [[ "$ENABLE_ZSH_AUTOCOMPLETE" != "1" ]]; then
  unsetopt autolist
  unsetopt automenu
  unsetopt listambiguous
  LISTMAX=999999
fi
export PATH="$PATH:$HOME/.maestro/bin"

# OpenCode tooling (mirrored in .zshenv for non-interactive shells)
export PATH="$HOME/go/bin:$PATH"
export OPENCODE_EXPERIMENTAL_LSP_TOOL=true
export BUN_INSTALL="$HOME/.bun"
export PATH="$BUN_INSTALL/bin:$PATH"


# kimi-code
export PATH="$HOME/.kimi-code/bin:$PATH"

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

# opencode
export PATH="$HOME/.opencode/bin:$PATH"

# bun completions
[ -s "$BUN_INSTALL/_bun" ] && source "$BUN_INSTALL/_bun"

. "$HOME/.local/share/../bin/env"
