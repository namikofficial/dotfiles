# 20-history.zsh — persistent history and on-demand history repair.

HISTSIZE=10000
SAVEHIST=10000
HISTFILE=~/.zsh_history

setopt hist_ignore_all_dups hist_ignore_space hist_reduce_blanks hist_save_no_dups
setopt share_history append_history inc_append_history extended_history hist_fcntl_lock

# History integrity is checked on demand instead of scanning the file on every
# shell startup. The helper lives in the optional private scripts checkout.
zsh-history-repair() {
  emulate -L zsh
  local repair_bin=""
  if [[ -n "${SCRIPTS_BIN:-}" && -x "$SCRIPTS_BIN/zsh-history-repair" ]]; then
    repair_bin="$SCRIPTS_BIN/zsh-history-repair"
  elif (( $+commands[zsh-history-repair] )); then
    repair_bin="${commands[zsh-history-repair]}"
  fi
  if [[ -z "$repair_bin" ]]; then
    print -u2 -r -- "zsh-history-repair: helper script not found (install private/scripts)"
    return 127
  fi
  "$repair_bin" "$@"
}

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
    bindkey -M "$keymap" '^[[A' "$fallback_up" 2>/dev/null || true
    bindkey -M "$keymap" '^[OA' "$fallback_up" 2>/dev/null || true
    bindkey -M "$keymap" '^[[B' "$fallback_down" 2>/dev/null || true
    bindkey -M "$keymap" '^[OB' "$fallback_down" 2>/dev/null || true
  done
}
