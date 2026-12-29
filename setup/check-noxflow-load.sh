#!/usr/bin/env bash
# Check the active shell invocation. Restart only when explicitly requested.
set -euo pipefail

unit=noxflow-shell.service
case "${1:-}" in
  "") restart=0 ;;
  --restart) restart=1 ;;
  *)
    echo "Usage: $0 [--restart]" >&2
    exit 2
    ;;
esac

if ((restart)); then
  systemctl --user restart "$unit"
fi
if ! systemctl --user is-active --quiet "$unit"; then
  echo "FAIL: $unit is inactive" >&2
  exit 1
fi

invocation="$(systemctl --user show "$unit" -p InvocationID --value)"
if [[ -z "$invocation" ]]; then
  echo "FAIL: $unit has no invocation ID" >&2
  exit 1
fi

journal=(journalctl --user -u "$unit" "_SYSTEMD_INVOCATION_ID=$invocation" --no-pager -o cat)
if ((restart)); then
  coproc load_journal { exec "${journal[@]}" -n all -f; }
  journal_pid="$load_journal_PID"
  trap 'kill "$journal_pid" 2>/dev/null || true; wait "$journal_pid" 2>/dev/null || true' EXIT
  deadline=$((SECONDS + 30))
  while ((SECONDS < deadline)) && IFS= read -r -t "$((deadline - SECONDS))" -u "${load_journal[0]}" line; do
    case "$line" in
      *"Configuration Loaded"* | *"Failed to load configuration"*) break ;;
    esac
  done
fi

out="$("${journal[@]}")"
if grep -q 'Failed to load configuration' <<<"$out" || ! grep -q 'Configuration Loaded' <<<"$out"; then
  echo "FAIL: $unit has no successful load recorded for this invocation" >&2
  tail -20 <<<"$out" >&2
  exit 1
fi

# A daemon restart can briefly disconnect an otherwise healthy shell.
health_failed=0
violations="$(grep -E 'WARN' <<<"$out" | grep -Ev 'QLocalSocket::PeerClosedError|noxd socket disconnected' || true)"
if [[ -n "$violations" ]]; then
  echo "FAIL: the running shell reported warnings:" >&2
  head -20 <<<"$violations" >&2
  health_failed=1
fi

report_fail() {
  printf 'FAIL     %s\n' "$1" >&2
  health_failed=1
}

# Query the active shell because an earlier subscription in its journal is
# insufficient evidence after a later disconnect.
shell_path="${XDG_CONFIG_HOME:-$HOME/.config}/noxflow/shell/shell.qml"
subscription="$(timeout 3 quickshell ipc -p "$shell_path" call noxctl daemonConnectionState 2>/dev/null || true)"
if [[ "$subscription" == "subscribed" ]]; then
  printf 'OK       noxd subscription: subscribed\n'
else
  report_fail "noxd subscription: ${subscription:-could not query current shell}"
fi

noxd_state="$(systemctl --user is-active noxd.service 2>/dev/null || true)"
if [[ "$noxd_state" == "active" ]]; then
  printf 'OK       noxd service: active\n'
else
  report_fail "noxd service: ${noxd_state:-unknown}"
fi

# hypridle is started by the optional session startup script, not a unit.
hypridle_bin="$(command -v hypridle || true)"
if [[ -z "$hypridle_bin" ]]; then
  printf 'OPTIONAL idle locker: hypridle not installed\n'
elif pgrep -u "$(id -u)" -x hypridle >/dev/null 2>&1; then
  printf 'OK       idle locker: hypridle running (%s)\n' "$hypridle_bin"
else
  printf 'WARN     idle locker: hypridle installed but not running (%s)\n' "$hypridle_bin"
fi

# Required portals must be active; optional portals are reported distinctly and
# never fail the shell load check.
probe_portal() {
  local unit="$1" required="$2" load_state active_state
  load_state="$(systemctl --user show "$unit" -p LoadState --value 2>/dev/null || true)"
  active_state="$(systemctl --user show "$unit" -p ActiveState --value 2>/dev/null || true)"
  if [[ "$active_state" == "active" ]]; then
    printf 'OK       portal %s: active\n' "$unit"
    return
  fi
  if [[ "$load_state" == "not-found" ]]; then
    if [[ "$required" == "required" ]]; then
      report_fail "portal $unit: unit not found"
    else
      printf 'OPTIONAL portal %s: not installed\n' "$unit"
    fi
    return
  fi
  if [[ "$required" == "required" ]]; then
    report_fail "portal $unit: ${active_state:-unknown}"
  elif [[ "$active_state" == "failed" ]]; then
    printf 'WARN     portal %s: failed (optional)\n' "$unit"
  else
    printf 'OPTIONAL portal %s: %s (optional)\n' "$unit" "${active_state:-unknown}"
  fi
}

probe_portal xdg-desktop-portal required
probe_portal xdg-desktop-portal-hyprland required
probe_portal xdg-desktop-portal-gtk optional

if ((health_failed)); then
  exit 1
fi

printf 'NoxFlow configuration loaded cleanly\n'
