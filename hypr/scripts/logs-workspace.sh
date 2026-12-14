#!/usr/bin/env sh
set -eu

mode="${1:-open}"
workspace_id="${NOXFLOW_LOGS_WORKSPACE:-9}"

open_logs_terminal() {
  kitty --class noxflow-logs --title "Noxflow Logs" -e /usr/bin/zsh -lic '
    printf "Workspace logs view\n\n"
    printf "1) journalctl -b -f\n2) NoxFlow shell log\n3) hyprland runtime log tail\n\n"
    journalctl -b -f -n 150 --no-hostname --no-pager
  ' >/dev/null 2>&1 &
}

open_tail_terminal() {
  # shellcheck disable=SC2016
  kitty --class noxflow-logs --title "NoxFlow Shell Log" -e /usr/bin/zsh -lic '
    journalctl --user -fu noxflow-shell.service --no-pager
  ' >/dev/null 2>&1 &
}

goto_workspace() {
  hyprctl dispatch workspace "$workspace_id" >/dev/null 2>&1 || true
}

case "$mode" in
  open)
    goto_workspace
    open_logs_terminal
    ;;
  stack)
    goto_workspace
    open_logs_terminal
    open_tail_terminal
    ;;
  tail)
    goto_workspace
    open_tail_terminal
    ;;
  *)
    echo "usage: $0 [open|stack|tail]" >&2
    exit 1
    ;;
esac
