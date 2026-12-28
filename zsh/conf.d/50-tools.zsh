# 50-tools.zsh — listing helpers, desktop/CLI hooks, long-cmd-notify, misc tools.

# Lazy NVM fallback until mise is installed. Keep cold start fast: source
# nvm.sh only on the first `nvm` call. 10-path.zsh already put the default
# Node bin on PATH so node/npm/npx and installed CLIs work immediately.
if ! command -v mise >/dev/null 2>&1; then
  _nvm_load() {
    if [[ -n "${NVM_DIR:-}" && -s "$NVM_DIR/nvm.sh" ]]; then
      source "$NVM_DIR/nvm.sh"
    elif [[ -r /usr/share/nvm/init-nvm.sh ]]; then
      source /usr/share/nvm/init-nvm.sh
    fi
  }
  if [[ -n "${NVM_DIR:-}" && -s "$NVM_DIR/nvm.sh" ]] || [[ -r /usr/share/nvm/init-nvm.sh ]]; then
    nvm() {
      unset -f nvm
      _nvm_load
      if (( $+functions[nvm] )); then
        nvm "$@"
      else
        print -u2 'nvm: failed to load nvm.sh'
        return 127
      fi
    }
  fi
fi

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

# Kage substrate entrypoint (desktop command/runtime orchestrator)
alias kage="$HOME/.config/hypr/scripts/kage"

# Unreal Engine (precompiled Linux build, extracted outside this repository)
if [ -x "$UE_ROOT/Engine/Binaries/Linux/UnrealEditor" ]; then
  # The NVIDIA dGPU cannot present to native Wayland surfaces here (Hyprland runs
  # on Intel), so UE exits with "Cannot find a compatible Vulkan device that
  # supports surface presentation". XWayland + PRIME offload keeps it on NVIDIA.
  alias unreal='SDL_VIDEODRIVER=x11 __NV_PRIME_RENDER_OFFLOAD=1 __VK_LAYER_NV_optimus=NVIDIA_only "$UE_ROOT/Engine/Binaries/Linux/UnrealEditor"'
fi

# GitHub Copilot shell aliases (cached extension list; safe no-op when missing).
if command -v gh >/dev/null 2>&1; then
  _gh_extensions_has_copilot() {
    if command gh extension list 2>/dev/null | command grep -q 'github/gh-copilot'; then
      print -r -- yes
    else
      print -r -- no
    fi
  }
  _gh_copilot="$(zsh_cache_run gh_extensions_copilot 86400 _gh_extensions_has_copilot)"
  unfunction _gh_extensions_has_copilot 2>/dev/null || true
  if [[ "$_gh_copilot" == "yes" ]]; then
    eval "$(command gh copilot alias -- zsh 2>/dev/null)"
  fi
  unset _gh_copilot
elif command -v github-copilot-cli >/dev/null 2>&1; then
  eval "$(github-copilot-cli alias -- zsh 2>/dev/null)"
fi

# ── long-cmd-notify ─────────────────────────────────────────────────────────
# When a foreground command runs longer than the threshold while the terminal
# is not focused, send a NoxFlow notification (click-to-focus in the
# notification centre), play a gentle chime, and invoke the optional island
# activity hook.
LONG_CMD_NOTIFY="${LONG_CMD_NOTIFY:-1}"
LONG_CMD_NOTIFY_MIN_SECONDS="${LONG_CMD_NOTIFY_MIN_SECONDS:-10}"

typeset -g _long_cmd_started_seconds=""
typeset -g _long_cmd_command=""

_long_cmd_pid_is_ancestor() {
  local target="$1" pid="$2" depth=0 parent
  while [[ "$pid" == <-> && "$pid" -gt 1 && $depth -lt 32 ]]; do
    (( pid == target )) && return 0
    parent="$(awk '{print $4}' "/proc/${pid}/stat" 2>/dev/null || true)"
    [[ "$parent" == <-> ]] || break
    pid="$parent"
    (( depth++ ))
  done
  return 1
}

_long_cmd_is_focused() {
  emulate -L zsh
  command -v hyprctl >/dev/null 2>&1 || return 0
  command -v jq >/dev/null 2>&1 || return 0
  local active_pid
  active_pid="$(hyprctl activewindow -j 2>/dev/null | jq -r '.pid // empty' 2>/dev/null)"
  [[ "$active_pid" == <-> ]] || return 0

  local -a candidates
  candidates=( $$ )
  if [[ -n "${TMUX:-}" ]] && command -v tmux >/dev/null 2>&1; then
    local client_pid
    for client_pid in ${(f)"$(tmux list-clients -F '#{client_pid}' 2>/dev/null)"}; do
      [[ "$client_pid" == <-> ]] && candidates+=("$client_pid")
    done
  fi

  local candidate
  for candidate in "${candidates[@]}"; do
    if _long_cmd_pid_is_ancestor "$active_pid" "$candidate"; then
      return 0
    fi
  done
  return 1
}

_long_cmd_notify_island_hook() {
  emulate -L zsh
  local summary="$1" body="$2"
  # NoxFlow's notification surface/Island preview consumes the freedesktop
  # notification; its long-cmd-notify card exposes the focus-terminal action.
  if command -v notify-send >/dev/null 2>&1; then
    notify-send -a "long-cmd-notify" -u normal -t 8000 "$summary" "$body" >/dev/null 2>&1 &!
  fi
  # Optional live activity hook for a future/native noxd activity provider.
  if [[ -n "${NOXFLOW_LONG_CMD_HOOK:-}" && -x "${NOXFLOW_LONG_CMD_HOOK}" ]]; then
    "$NOXFLOW_LONG_CMD_HOOK" "$summary" "$body" >/dev/null 2>&1 &!
  fi
  # Native Island activity provider (W3.2/W3.4) when the local CLI exposes it.
  if command -v noxctl >/dev/null 2>&1; then
    if noxctl shell island --help 2>/dev/null | command grep -q 'activity'; then
      noxctl --json shell island activity --label "$summary" --state done >/dev/null 2>&1 &!
    fi
  fi
}

_long_cmd_notify_emit() {
  emulate -L zsh
  local elapsed="$1" cmd="$2"
  local body="${cmd//$'\n'/ }"
  if (( ${#body} > 120 )); then
    body="${body[1,117]}..."
  fi
  local summary="Long command finished in ${elapsed}s"
  _long_cmd_notify_island_hook "$summary" "$body"

  if command -v canberra-gtk-play >/dev/null 2>&1; then
    canberra-gtk-play -i complete >/dev/null 2>&1 &!
  elif command -v paplay >/dev/null 2>&1 && [[ -r /usr/share/sounds/freedesktop/stereo/complete.oga ]]; then
    paplay /usr/share/sounds/freedesktop/stereo/complete.oga >/dev/null 2>&1 &!
  fi
}

_long_cmd_notify_preexec() {
  emulate -L zsh
  [[ "$LONG_CMD_NOTIFY" == "1" && -o interactive ]] || return 0
  [[ -n "${1:-}" ]] || return 0
  _long_cmd_started_seconds="$EPOCHSECONDS"
  _long_cmd_command="$1"
}

_long_cmd_notify_precmd() {
  emulate -L zsh
  [[ -n "${_long_cmd_started_seconds:-}" ]] || return 0
  local started="$_long_cmd_started_seconds"
  local cmd="$_long_cmd_command"
  _long_cmd_started_seconds=""
  _long_cmd_command=""
  local elapsed=$(( EPOCHSECONDS - started ))
  (( elapsed >= LONG_CMD_NOTIFY_MIN_SECONDS )) || return 0
  # Notify only when the terminal is unfocused; stay silent on focused runs.
  _long_cmd_is_focused && return 0
  _long_cmd_notify_emit "$elapsed" "$cmd"
}

typeset -ga preexec_functions precmd_functions
if (( ${preexec_functions[(Ie)_long_cmd_notify_preexec]} == 0 )); then
  preexec_functions+=(_long_cmd_notify_preexec)
fi
if (( ${precmd_functions[(Ie)_long_cmd_notify_precmd]} == 0 )); then
  precmd_functions+=(_long_cmd_notify_precmd)
fi

# Compare shell-only helper (kept from the old monolithic zshrc).
fix-time() {
  sudo timedatectl set-ntp true || return 1
  if command -v chronyc >/dev/null 2>&1; then
    sudo systemctl restart chronyd >/dev/null 2>&1 || sudo systemctl restart chrony >/dev/null 2>&1 || true
    sudo chronyc makestep >/dev/null 2>&1 || true
  fi
  timedatectl status | sed -n '1,20p'
}
