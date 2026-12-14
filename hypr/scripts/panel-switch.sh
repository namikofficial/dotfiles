#!/usr/bin/env bash
set -euo pipefail

unit=noxflow-shell.service
mode="${1:-toggle}"

case "$mode" in
  noxflow | show)
    systemctl --user reset-failed "$unit"
    systemctl --user start "$unit"
    ;;
  hide) systemctl --user stop "$unit" ;;
  restart) systemctl --user restart "$unit" ;;
  toggle | toggle-view)
    if systemctl --user is-active --quiet "$unit"; then
      systemctl --user stop "$unit"
    else
      systemctl --user start "$unit"
    fi
    ;;
  status)
    if systemctl --user is-active --quiet "$unit"; then
      echo "noxflow:visible"
    else
      echo "noxflow:hidden"
    fi
    ;;
  *)
    echo "usage: $0 [noxflow|restart|toggle|toggle-view|show|hide|status]" >&2
    exit 1
    ;;
esac
