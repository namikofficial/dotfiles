#!/usr/bin/env bash
set -uo pipefail

# Behavioural tests for hypr/scripts/lock.sh.
#
# The lock path must run the standalone hyprlock backend with no manual input
# grace, must not treat a live Quickshell as a successful lock, must not run
# theme/decoration updates, and must fail closed instead of recursing through
# loginctl when no locker is installed.
#
# Everything runs against fake binaries in a private temp tree and private
# HOME/XDG_RUNTIME_DIR; no live session, logind, or screen locker is touched.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCK_SOURCE="$ROOT/hypr/scripts/lock.sh"

pass_count=0
fail_count=0

ok() {
  printf '  ok   %s\n' "$1"
  pass_count=$((pass_count + 1))
}

fail() {
  printf '  FAIL %s\n' "$1"
  fail_count=$((fail_count + 1))
}

assert_eq() {
  expected="$1"
  actual="$2"
  label="$3"
  if [ "$expected" = "$actual" ]; then
    ok "$label"
  else
    fail "$label (expected '$expected', got '$actual')"
  fi
}

assert_file_empty() {
  file="$1"
  label="$2"
  if [ ! -e "$file" ] || [ ! -s "$file" ]; then
    ok "$label"
  else
    fail "$label (log: $(tr '\n' ' ' <"$file"))"
  fi
}

setup() {
  TEST_DIR="$(mktemp -d)"
  export HOME="$TEST_DIR/home"
  export XDG_RUNTIME_DIR="$TEST_DIR/run"
  export XDG_CONFIG_HOME="$TEST_DIR/config"
  export XDG_CACHE_HOME="$TEST_DIR/cache"
  export HYPRLOCK_LOG="$TEST_DIR/hyprlock.log"
  export QUICKSHELL_LOG="$TEST_DIR/quickshell.log"
  export LOGINCTL_LOG="$TEST_DIR/loginctl.log"
  export THEME_SYNC_LOG="$TEST_DIR/theme-sync.log"
  export WALLPAPER_SYNC_LOG="$TEST_DIR/wallpaper-sync.log"

  mkdir -p "$XDG_CONFIG_HOME/hypr" "$HOME/.cache" "$XDG_RUNTIME_DIR" \
    "$TEST_DIR/bin" "$TEST_DIR/scripts"
  printf 'general {\n}\n' >"$XDG_CONFIG_HOME/hypr/hyprlock.conf"
  printf 'fake image\n' >"$TEST_DIR/fake-wallpaper.png"
  printf '%s\n' "$TEST_DIR/fake-wallpaper.png" >"$HOME/.cache/current-wallpaper"

  cp "$LOCK_SOURCE" "$TEST_DIR/scripts/lock.sh"
  chmod +x "$TEST_DIR/scripts/lock.sh"

  cat >"$TEST_DIR/scripts/sync-lock-wallpaper.sh" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"${WALLPAPER_SYNC_LOG:-/dev/null}"
exit 0
EOF
  cat >"$TEST_DIR/scripts/theme-sync.sh" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"${THEME_SYNC_LOG:-/dev/null}"
exit 0
EOF
  chmod +x "$TEST_DIR/scripts/sync-lock-wallpaper.sh" \
    "$TEST_DIR/scripts/theme-sync.sh"

  cat >"$TEST_DIR/bin/hyprlock" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"${HYPRLOCK_LOG:-/dev/null}"
exit 0
EOF
  cat >"$TEST_DIR/bin/quickshell" <<'EOF'
#!/bin/sh
printf 'quickshell %s\n' "$*" >>"${QUICKSHELL_LOG:-/dev/null}"
exit 0
EOF
  cat >"$TEST_DIR/bin/qs" <<'EOF'
#!/bin/sh
printf 'qs %s\n' "$*" >>"${QUICKSHELL_LOG:-/dev/null}"
exit 0
EOF
  cat >"$TEST_DIR/bin/loginctl" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >>"${LOGINCTL_LOG:-/dev/null}"
exit 0
EOF
  cat >"$TEST_DIR/bin/pgrep" <<'EOF'
#!/bin/sh
exit 1
EOF
  chmod +x "$TEST_DIR/bin/"*
  export PATH="$TEST_DIR/bin:/usr/bin:/bin"
}

teardown() {
  [ -n "${TEST_DIR:-}" ] && rm -rf "$TEST_DIR"
}

test_hyprlock_is_authoritative() {
  printf '\n== hyprlock is used and quickshell success is ignored ==\n'
  setup

  "$TEST_DIR/scripts/lock.sh" >/dev/null 2>&1
  code=$?

  assert_eq "0" "$code" "lock.sh succeeds when hyprlock runs"
  assert_eq "1" "$(wc -l <"$HYPRLOCK_LOG" 2>/dev/null | tr -d ' ')" \
    "hyprlock is invoked once"
  hyprlock_args="$(cat "$HYPRLOCK_LOG" 2>/dev/null || true)"
  case "$hyprlock_args" in
    *"--grace 0"*) ok "hyprlock uses zero authentication grace" ;;
    *) fail "hyprlock uses zero authentication grace (args: $hyprlock_args)" ;;
  esac
  case "$hyprlock_args" in
    *"--immediate-render"*) ok "hyprlock starts painting immediately" ;;
    *) fail "hyprlock starts painting immediately (args: $hyprlock_args)" ;;
  esac
  case "$hyprlock_args" in
    *"--config $XDG_CONFIG_HOME/hypr/hyprlock.conf"*) ok "hyprlock uses the explicit config" ;;
    *) fail "hyprlock uses the explicit config (args: $hyprlock_args)" ;;
  esac
  assert_file_empty "$QUICKSHELL_LOG" "quickshell is not consulted for lock success"
  assert_file_empty "$LOGINCTL_LOG" "lock.sh does not recurse through loginctl"
  assert_file_empty "$THEME_SYNC_LOG" "theme/decoration updates are outside the lock path"
  assert_file_empty "$WALLPAPER_SYNC_LOG" "wallpaper changes are outside the lock path"

  teardown
}

test_no_locker_fails_closed() {
  printf '\n== no locker fails closed without loginctl recursion ==\n'
  setup

  # Restricted PATH: no hyprlock or swaylock anywhere, but Quickshell and
  # loginctl are present and would falsely look successful.
  mkdir -p "$TEST_DIR/restricted" "$TEST_DIR/isolated"
  cp "$LOCK_SOURCE" "$TEST_DIR/isolated/lock.sh"
  chmod +x "$TEST_DIR/isolated/lock.sh"
  ln -s /usr/bin/sh "$TEST_DIR/restricted/sh"
  for tool in dirname flock cat; do
    ln -s "/usr/bin/$tool" "$TEST_DIR/restricted/$tool"
  done
  cp "$TEST_DIR/bin/pgrep" "$TEST_DIR/restricted/pgrep"
  cp "$TEST_DIR/bin/quickshell" "$TEST_DIR/restricted/quickshell"
  cp "$TEST_DIR/bin/qs" "$TEST_DIR/restricted/qs"
  cp "$TEST_DIR/bin/loginctl" "$TEST_DIR/restricted/loginctl"
  chmod +x "$TEST_DIR/restricted/pgrep" "$TEST_DIR/restricted/quickshell" \
    "$TEST_DIR/restricted/qs" "$TEST_DIR/restricted/loginctl"

  output="$(PATH="$TEST_DIR/restricted" "$TEST_DIR/isolated/lock.sh" 2>&1)"
  code=$?

  if [ "$code" -ne 0 ]; then
    ok "missing locker exits non-zero"
  else
    fail "missing locker exits non-zero (got 0)"
  fi
  case "$output" in
    *"no screen locker available"*) ok "missing locker reports an explicit error" ;;
    *) fail "missing locker reports an explicit error (output: $output)" ;;
  esac
  assert_file_empty "$QUICKSHELL_LOG" "quickshell presence is not treated as success"
  assert_file_empty "$LOGINCTL_LOG" "missing locker never calls loginctl lock-session"

  teardown
}

test_concurrent_locks_are_serialized() {
  printf '\n== concurrent invocations start one hyprlock ==\n'
  setup

  (
    flock -n 8 || exit 99
    "$TEST_DIR/scripts/lock.sh"
  ) 8>"$XDG_RUNTIME_DIR/noxflow-lock.lock" >/dev/null 2>&1
  guarded_code=$?
  assert_eq "1" "$guarded_code" "racing second lock is not reported as secured"
  assert_file_empty "$HYPRLOCK_LOG" "no duplicate locker starts"
  "$TEST_DIR/scripts/lock.sh" >/dev/null 2>&1
  assert_eq "0" "$?" "lock starts after the guard is released"
  assert_eq "1" "$(wc -l <"$HYPRLOCK_LOG" 2>/dev/null | tr -d ' ')" \
    "only one hyprlock is started"
  assert_file_empty "$LOGINCTL_LOG" "racing lock does not call loginctl"

  teardown
}

test_hyprlock_is_authoritative
test_no_locker_fails_closed
test_concurrent_locks_are_serialized

printf '\n%s passed, %s failed\n' "$pass_count" "$fail_count"
[ "$fail_count" -eq 0 ]
