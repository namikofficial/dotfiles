# Modular zsh entrypoint. Feature configuration lives in zsh/conf.d/*.zsh.

# Suppress zsh-syntax-highlighting "unhandled ZLE widget" warnings globally.
# Keep this at the top so it applies even if the plugin is sourced early.
typeset -g ZSH_HIGHLIGHT_WARNINGS=0

# Resolve the repository root from this entrypoint (even through ~/.zshrc).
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
export DOTFILES_HOME
unset zshrc_source zshrc_dir

# Optional startup profiler.
zmodload zsh/datetime 2>/dev/null || true
if [[ "${ZSH_PROFILE_STARTUP:-0}" == "1" ]]; then
  zmodload zsh/zprof
  typeset -g __ZSH_STARTUP_BEGIN_MS="${EPOCHREALTIME}"
fi

# Source numbered modules in lexical order.
for _conf in "$DOTFILES_HOME"/zsh/conf.d/*.zsh(N); do
  source "$_conf"
done
unset _conf

# Startup health checks live in a small sourced fragment so this entrypoint
# stays focused.
if [[ -f "$DOTFILES_HOME/zsh/startup.zsh" ]]; then
  source "$DOTFILES_HOME/zsh/startup.zsh"
fi

if [[ "${ZSH_PROFILE_STARTUP:-0}" == "1" ]]; then
  startup_elapsed_ms=$(( (EPOCHREALTIME - __ZSH_STARTUP_BEGIN_MS) * 1000 ))
  printf 'zsh startup: %.2fms\n' "$startup_elapsed_ms"
  zprof
fi
