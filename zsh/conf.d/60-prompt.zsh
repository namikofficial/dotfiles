# 60-prompt.zsh — Starship prompt. Starship owns both prompt sides, so the
# duplicate manual RPROMPT from the old monolithic zshrc is intentionally gone.

# Ensure no stale zsh-side right prompt competes with Starship.
RPROMPT=""

if (( $+commands[starship] )) && [[ -t 1 && ${TERM:-dumb} != dumb ]]; then
  if _starship_init="$(starship init zsh 2>/dev/null)"; then
    eval "$_starship_init"
  fi
  unset _starship_init
fi

# Kitty title hooks are only registered when the kitty shell integration
# actually defined them.
typeset -ga preexec_functions precmd_functions
if (( $+functions[kitty_update_title_preexec] )) && (( ${preexec_functions[(Ie)kitty_update_title_preexec]} == 0 )); then
  preexec_functions+=(kitty_update_title_preexec)
fi
if (( $+functions[kitty_update_title_precmd] )) && (( ${precmd_functions[(Ie)kitty_update_title_precmd]} == 0 )); then
  precmd_functions+=(kitty_update_title_precmd)
fi
