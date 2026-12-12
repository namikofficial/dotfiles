#!/usr/bin/env sh
set -eu

STATE_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/noxflow"
STATE_FILE="$STATE_DIR/drm-connectors.state"
mkdir -p "$STATE_DIR"

snapshot_connectors() {
  for path in /sys/class/drm/card*-*/status; do
    [ -e "$path" ] || continue
    connector="${path%/status}"
    connector="${connector##*/}"
    status="$(cat "$path" 2>/dev/null || printf 'unknown')"
    printf '%s=%s\n' "$connector" "$status"
  done | sort
}

maybe_reload() {
  status_blob="$1"

  # Keep a short settle delay for hotplug race safety without visible lag.
  sleep 0.2

  if [ -x "$HOME/.config/hypr/scripts/monitor-control.sh" ]; then
    "$HOME/.config/hypr/scripts/monitor-control.sh" recover >/dev/null 2>&1 || true
    return 0
  fi

  "$HOME/.config/hypr/scripts/hypr-reload-safe.sh" >/dev/null 2>&1 || true
  if printf '%s\n' "$status_blob" | grep -q 'connected'; then
    hyprctl dispatch dpms on >/dev/null 2>&1 || true
  fi
}

settle_seconds="${MONITOR_HOTPLUG_SETTLE_SECONDS:-5}"

prev="$(snapshot_connectors)"
printf '%s\n' "$prev" >"$STATE_FILE"

while :; do
  sleep 2
  current="$(snapshot_connectors)"
  [ "$current" = "$prev" ] && continue

  # A flapping connector can flip status during link training. Reapplying the
  # layout on every flip retrains the link again and warps the pointer, so
  # only react when the new state persists.
  sleep "$settle_seconds"
  current="$(snapshot_connectors)"
  [ "$current" = "$prev" ] && continue

  printf '%s\n' "$current" >"$STATE_FILE"
  prev="$current"
  maybe_reload "$current"
done
