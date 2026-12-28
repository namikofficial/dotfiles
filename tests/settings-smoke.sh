#!/usr/bin/env bash
# Smoke test for the typed runtime settings CLI (noxctl settings) against a
# throwaway noxd daemon and state directory.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

find_bin() {
  local name="$1"
  for candidate in "$ROOT_DIR/target/release/$name" "$ROOT_DIR/target/debug/$name"; do
    if [[ -x "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  if command -v "$name" >/dev/null 2>&1; then
    command -v "$name"
    return 0
  fi
  if [[ -x "$HOME/.local/bin/$name" ]]; then
    printf '%s\n' "$HOME/.local/bin/$name"
    return 0
  fi
  printf 'missing binary: %s\n' "$name" >&2
  return 1
}

NOXD_BIN="$(find_bin noxd)"
NOXCTL_BIN="$(find_bin noxctl)"
NOXD_PID=""
RUNTIME_DIR="$(mktemp -d)"
STATE_DIR="$(mktemp -d)"
export XDG_RUNTIME_DIR="$RUNTIME_DIR"
export XDG_STATE_HOME="$STATE_DIR"

cleanup() {
  if [[ -n "$NOXD_PID" ]]; then
    kill "$NOXD_PID" 2>/dev/null || true
    wait "$NOXD_PID" 2>/dev/null || true
  fi
  rm -rf "$RUNTIME_DIR" "$STATE_DIR"
}
trap cleanup EXIT

# Schema export works without a running daemon.
schema="$("$NOXCTL_BIN" settings schema)"
jq -e '.properties["appearance.glass_mode"].enum | index("frosted") != null' \
  <<<"$schema" >/dev/null

"$NOXD_BIN" >/dev/null 2>&1 &
NOXD_PID=$!
socket="$RUNTIME_DIR/noxflow/noxd.sock"
for _ in $(seq 1 50); do
  [[ -S "$socket" ]] && break
  if ! kill -0 "$NOXD_PID" 2>/dev/null; then
    printf 'noxd exited before creating %s\n' "$socket" >&2
    exit 1
  fi
  sleep 0.1
done
[[ -S "$socket" ]]

"$NOXCTL_BIN" settings validate >/dev/null
"$NOXCTL_BIN" settings set appearance.radius 12 >/dev/null
[[ "$("$NOXCTL_BIN" settings get appearance.radius)" == "12" ]]
"$NOXCTL_BIN" settings set appearance.glass_mode frosted >/dev/null
[[ "$("$NOXCTL_BIN" settings get appearance.glass_mode)" == "frosted" ]]
"$NOXCTL_BIN" settings validate >/dev/null
if "$NOXCTL_BIN" settings set appearance.radius 99 >/dev/null 2>&1; then
  printf 'out-of-range setting was accepted\n' >&2
  exit 1
fi
"$NOXCTL_BIN" settings reset appearance.radius >/dev/null
[[ "$("$NOXCTL_BIN" settings get appearance.radius)" == "14" ]]
"$NOXCTL_BIN" settings list >/dev/null

echo "settings smoke test passed"
