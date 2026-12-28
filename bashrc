# shellcheck shell=bash
#
# ~/.bashrc — repository-managed interactive Bash startup
#

# If not running interactively, don't do anything
[[ $- != *i* ]] && return

alias ls='ls --color=auto'
alias grep='grep --color=auto'
PS1='[\u@\h \W]\$ '

# Editors follow the same managed default as zsh.
export EDITOR="${EDITOR:-nvim}"
export VISUAL="${VISUAL:-$EDITOR}"
if command -v nvim >/dev/null 2>&1; then
	alias vim='nvim'
fi

# mise replaces nvm and per-project version managers; guarded for fresh hosts.
if command -v mise >/dev/null 2>&1; then
	eval "$(mise activate bash)"
fi

if [ -r "$HOME/.cargo/env" ]; then
	. "$HOME/.cargo/env"
fi

if [ -f "$HOME/.config/dotfiles/android-env.sh" ]; then
	. "$HOME/.config/dotfiles/android-env.sh"
fi

# pnpm
export PNPM_HOME="${PNPM_HOME:-$HOME/.local/share/pnpm}"
case ":$PATH:" in
*":$PNPM_HOME/bin:"*) ;;
*) export PATH="$PNPM_HOME/bin:$PATH" ;;
esac
# pnpm end
export PATH="$PATH:$HOME/.maestro/bin"

# Added by Antigravity CLI installer
export PATH="$HOME/.local/bin:$PATH"

bashrc_source="$(readlink -f -- "${BASH_SOURCE[0]}")"
DOTFILES_HOME="${DOTFILES_HOME:-$(dirname "$bashrc_source")}"
unset bashrc_source
# MiniMax routing for the `claude` CLI is opt-in. Sourcing this file overrides
# `claude` to point at api.minimax.io, which also suppresses the claude.ai OAuth
# login and its connectors. Unset (the default) so `claude` uses the native
# subscription auth. Opt in per shell with NOXFLOW_CLAUDE_MINIMAX=1.
if [ "${NOXFLOW_CLAUDE_MINIMAX:-0}" = "1" ] && [ -r "$DOTFILES_HOME/shell/claude-minimax.sh" ]; then
	. "$DOTFILES_HOME/shell/claude-minimax.sh"
fi

# MiniMax Code CLI
export PATH="$HOME/.minimax-code/bin:$PATH"

# Added by MiniMax Code
export PATH="$HOME/.minimax/bin:$PATH"

if [ -r "$HOME/.local/bin/env" ]; then
	. "$HOME/.local/bin/env"
fi
