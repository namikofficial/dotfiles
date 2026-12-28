# 30-plugins.zsh — tool hooks and optional zsh plugins (completion init is in 40).

ZSH_LAZY_LOAD_HEAVY="${ZSH_LAZY_LOAD_HEAVY:-1}"
ZSH_FAST_STARTUP="${ZSH_FAST_STARTUP:-1}"
# Keep extra UX plugins enabled by default (alias hints, etc.).
# Set ZSH_ENABLE_EXTRA_PLUGINS=0 manually if you want an ultra-minimal shell.
ZSH_ENABLE_EXTRA_PLUGINS="${ZSH_ENABLE_EXTRA_PLUGINS:-1}"
# Enable zsh-autocomplete by default for live completion menus while typing.
# Set ENABLE_ZSH_AUTOCOMPLETE=0 to disable it for a given session.
ENABLE_ZSH_AUTOCOMPLETE="${ENABLE_ZSH_AUTOCOMPLETE:-1}"

# Zoxide (smarter cd)
if command -v zoxide >/dev/null 2>&1; then
  eval "$(zoxide init zsh)"
fi

# FZF (fuzzy finder, lazy integration by default).
# W1.2 fix: mark loaded before eval and invoke `command fzf --zsh` so the
# lazy wrapper can never recurse into itself.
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

# Wallpaper-driven shell tool theme overrides (fzf, bat, lazygit, starship, delta).
if [[ -f "$HOME/.cache/hypr/theme-shell.zsh" ]]; then
  source "$HOME/.cache/hypr/theme-shell.zsh"
fi

# fzf-git.sh (Ctrl-g shortcuts for git objects)
if [[ "$ZSH_ENABLE_EXTRA_PLUGINS" == "1" ]]; then
  if [[ -f "$HOME/.local/share/zsh/plugins/fzf-git.sh/fzf-git.sh" ]]; then
    source "$HOME/.local/share/zsh/plugins/fzf-git.sh/fzf-git.sh"
  fi
fi

# direnv (project-local env loading)
if command -v direnv >/dev/null 2>&1; then
  eval "$(direnv hook zsh)"
fi

# atuin (better shell history)
_atuin_loaded=0
load_atuin_integration() {
  emulate -L zsh
  (( _atuin_loaded )) && return 0
  if (( $+commands[atuin] )); then
    local atuin_init
    atuin_init="$(command atuin init zsh 2>/dev/null)" || atuin_init=""
    [[ -n "$atuin_init" ]] && eval "$atuin_init"
    rebind_history_navigation_keys
  fi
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

# zsh-autosuggestions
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

# fzf-tab and zsh-vi-mode are intentionally not loaded: zsh-autocomplete owns
# live completion, and vi-mode conflicts with the emacs keymap / autocomplete.
