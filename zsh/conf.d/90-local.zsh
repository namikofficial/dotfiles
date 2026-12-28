# 90-local.zsh — aliases, local overrides, syntax highlighting.

# Aliases (main list then untracked local overrides).
if [[ -f "${DOTFILES_HOME:-}/aliases.zsh" ]]; then
  source "$DOTFILES_HOME/aliases.zsh"
fi
if [[ -f "${DOTFILES_HOME:-}/aliases.local.zsh" ]]; then
  source "$DOTFILES_HOME/aliases.local.zsh"
fi
if [[ -f "${DOTFILES_HOME:-}/kitty/kitty-dashboard.zsh" ]]; then
  source "$DOTFILES_HOME/kitty/kitty-dashboard.zsh"
fi

# Optional per-user local startup fragment.
if [[ -r "$HOME/.zshrc.local" ]]; then
  source "$HOME/.zshrc.local"
fi

# zsh-syntax-highlighting loads last so every widget/alias is wrapped.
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

(( ${+functions[kitty_dashboard_maybe_show]} )) && kitty_dashboard_maybe_show
