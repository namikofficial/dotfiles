# 40-completions.zsh — fpath, compinit, zsh-autocomplete, and ZLE bindings.

mkdir -p "$HOME/.cache/zsh" "$HOME/.cache/zsh/completions"

# Completion search path: zsh-completions and the cached dynamic completions.
typeset -U fpath FPATH
if [[ -d "$HOME/.local/share/zsh/site-functions" ]]; then
  fpath=("$HOME/.local/share/zsh/site-functions" $fpath)
fi
if [[ -d "$HOME/.local/share/zsh/plugins/zsh-completions/src" ]]; then
  fpath=("$HOME/.local/share/zsh/plugins/zsh-completions/src" $fpath)
fi
fpath=("$HOME/.cache/zsh/completions" $fpath)

# Completion list behavior:
# - Keep a high LISTMAX for direct listing widgets.
# - The classic AUTO_LIST prompt is disabled above so TAB never asks for confirmation.
LISTMAX=999999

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

# zsh-autocomplete must load after compinit. Skip it on dumb/non-TTY shells to
# avoid its terminfo[kcbt] probe emitting a warning when the capability is absent.
if [[ "$ENABLE_ZSH_AUTOCOMPLETE" == "1" && -o interactive && -t 1 && ${TERM:-dumb} != dumb ]]; then
  for plugin in \
    "$HOME/.local/share/zsh/plugins/zsh-autocomplete/zsh-autocomplete.plugin.zsh" \
    /usr/share/zsh/plugins/zsh-autocomplete/zsh-autocomplete.plugin.zsh; do
    [ -f "$plugin" ] || continue
    source "$plugin"
    break
  done
fi

# Quiet completion policy when live autocomplete is disabled.
if [[ "$ENABLE_ZSH_AUTOCOMPLETE" != "1" ]]; then
  unsetopt autolist automenu listambiguous
  LISTMAX=999999
fi

# ── ZLE key bindings ────────────────────────────────────────────────────────
_zle_widget_exists() {
  zle -l 2>/dev/null | command grep -Eq "^${1}([[:space:]]|$)"
}

# Completion navigation:
# - TAB accepts a visible autosuggestion first; otherwise normal completion.
# - Shift+TAB expands/reverse-cycles where supported.
smart_tab_complete() {
  emulate -L zsh
  if [[ -n "${POSTDISPLAY:-}" ]] && _zle_widget_exists autosuggest-accept; then
    zle autosuggest-accept
    return 0
  fi
  zle expand-or-complete
}
zle -N smart_tab_complete
bindkey '^I' smart_tab_complete
bindkey -M emacs '^I' smart_tab_complete 2>/dev/null || true
bindkey -M viins '^I' smart_tab_complete 2>/dev/null || true

# Guard terminfo[kcbt] so a terminal without the capability never warns.
zmodload -F zsh/terminfo p:terminfo 2>/dev/null || true
typeset -ga _backtab_keys
_backtab_keys=()
if (( ${+terminfo} )) && [[ -n "${terminfo[kcbt]:-}" ]]; then
  _backtab_keys+=("${terminfo[kcbt]}")
fi
_backtab_keys+=('^[[Z')
typeset -U _backtab_keys
for _keymap in emacs viins; do
  for _key in "${_backtab_keys[@]}"; do
    bindkey -M "$_keymap" "$_key" reverse-menu-complete 2>/dev/null || true
  done
done
unset _backtab_keys _keymap _key

# Make Kitty-style word-motion keys behave consistently in both emacs and vi insert mode.
for _keymap in emacs viins; do
  bindkey -M "$_keymap" '^[b' backward-word 2>/dev/null || true
  bindkey -M "$_keymap" '^[f' forward-word 2>/dev/null || true
  bindkey -M "$_keymap" '^[[1;5D' backward-word 2>/dev/null || true
  bindkey -M "$_keymap" '^[[1;5C' forward-word 2>/dev/null || true
  bindkey -M "$_keymap" '^[^?' backward-kill-word 2>/dev/null || true
  bindkey -M "$_keymap" '^[\b' backward-kill-word 2>/dev/null || true
done
bindkey '^[b' backward-word 2>/dev/null || true
bindkey '^[f' forward-word 2>/dev/null || true
bindkey '^[[1;5D' backward-word 2>/dev/null || true
bindkey '^[[1;5C' forward-word 2>/dev/null || true
bindkey '^[^?' backward-kill-word 2>/dev/null || true
bindkey '^[\b' backward-kill-word 2>/dev/null || true
unset _keymap

# Completion menu navigation keys (when menu selection is active).
if (( ${+terminfo} )) && [[ -n "${terminfo[kcbt]:-}" ]]; then
  bindkey -M menuselect "${terminfo[kcbt]}" up-line-or-history 2>/dev/null || true
fi
bindkey -M menuselect '^[[Z' up-line-or-history 2>/dev/null || true
bindkey -M menuselect '^[[A' up-line-or-history 2>/dev/null || true
bindkey -M menuselect '^[[B' down-line-or-history 2>/dev/null || true
bindkey -M menuselect '^I' down-line-or-history 2>/dev/null || true

# Accept the current ghost suggestion with Ctrl-Space.
if _zle_widget_exists autosuggest-accept; then
  bindkey '^ ' autosuggest-accept
  bindkey -M emacs '^ ' autosuggest-accept 2>/dev/null || true
  bindkey -M viins '^ ' autosuggest-accept 2>/dev/null || true
fi

# zsh-history-substring-search bindings.
if _zle_widget_exists history-substring-search-up; then
  bindkey '^[[A' history-substring-search-up
  bindkey '^[[B' history-substring-search-down
  bindkey '^P' history-substring-search-up
  bindkey '^N' history-substring-search-down
  rebind_history_navigation_keys
fi

# History/jump UX: Ctrl-r for Atuin search, Alt-c/Alt-p for fuzzy jump.
if [[ -o interactive ]]; then
  if _zle_widget_exists atuin-search; then
    bindkey '^R' atuin-search
    bindkey -M emacs '^R' atuin-search 2>/dev/null || true
    if _zle_widget_exists atuin-search-viins; then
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

# Optional completion files.
[[ -f "$HOME/.openclaw/completions/openclaw.zsh" ]] && source "$HOME/.openclaw/completions/openclaw.zsh"
if [[ -n "${BUN_INSTALL:-}" && -s "$BUN_INSTALL/_bun" ]]; then
  source "$BUN_INSTALL/_bun"
fi
