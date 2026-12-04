#!/usr/bin/env bash
# Resolve the checkout through the managed ~/.config/hypr/scripts symlink.
_dotfiles_root_source="$(readlink -f "${BASH_SOURCE[0]}")"
DOTFILES_ROOT="$(cd "$(dirname "$_dotfiles_root_source")/../../.." && pwd)"
export DOTFILES_ROOT
unset _dotfiles_root_source
