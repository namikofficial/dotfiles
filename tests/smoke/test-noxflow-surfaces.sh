#!/usr/bin/env bash
set -euo pipefail

# test-noxflow-surfaces.sh — IPC smoke-test for every NoxFlow surface.
# Checks: daemon running, shell running, IPC call succeeds, no new QML errors,
# toggle-twice, rapid-toggle, leaves all surfaces closed.

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

PASS=0
FAIL=0

log_pass() {
  printf "  ${GREEN}PASS${NC} %s\n" "$*"
  ((PASS++)) || true
}
log_fail() {
  printf "  ${RED}FAIL${NC} %s\n" "$*"
  ((FAIL++)) || true
}
log_info() { printf "  ${YELLOW}INFO${NC} %s\n" "$*"; }

SURFACES=(
  "launcher"
  "dashboard"
  "control"
  "notifications"
  "calendar"
  "settings"
  "sync"
  "capture"
  "atlas"
  "ai-bridge"
  "scratchpad"
  "wallpaper"
  "workspace-overview"
)

NOXCTL="$HOME/.local/bin/noxctl"
TEST_START="$(date +%s)"
IPC_PATH="$HOME/.config/noxflow/shell/shell.qml"

toggle_surface() {
  "$NOXCTL" panel toggle "$1"
}

echo "=== NoxFlow Surface Smoke Test ==="
echo ""

# ── Pre-flight ──
echo "--- Pre-flight checks ---"

# Check daemon
if systemctl --user is-active --quiet noxd 2>/dev/null; then
  log_pass "noxd daemon is running"
else
  log_fail "noxd daemon is NOT running"
  echo "  Manual: systemctl --user start noxd"
  exit 1
fi

# Check shell
if systemctl --user is-active --quiet noxflow-shell 2>/dev/null; then
  log_pass "noxflow-shell is running"
else
  log_fail "noxflow-shell is NOT running"
  echo "  Manual: systemctl --user start noxflow-shell"
  exit 1
fi

# Check noxctl
if [ -x "$NOXCTL" ]; then
  log_pass "noxctl exists and is executable"
else
  log_fail "noxctl not found at $NOXCTL"
  exit 1
fi

# Check IPC path with a read-only panel state query. Do not toggle DND here:
# preflight must not mutate persistent user state.
if quickshell ipc -p "$IPC_PATH" call noxctl panelState >/dev/null 2>&1; then
  log_pass "IPC handshake works (panelState query succeeded)"
else
  log_fail "IPC handshake FAILED — is quickshell running with the right path?"
  echo "  quickshell process: $(pgrep -af quickshell || true)"
  exit 1
fi

echo ""

# ── Surface toggle tests ──
echo "--- Surface toggle tests ---"

for surface in "${SURFACES[@]}"; do
  # Open
  if toggle_surface "$surface" 2>/dev/null; then
    log_pass "noxctl $surface (toggle open)"
  else
    log_fail "noxctl $surface (toggle open) — exit code $?"
  fi

  sleep 0.4 # Let animation complete

  # Close
  if toggle_surface "$surface" 2>/dev/null; then
    log_pass "noxctl $surface (toggle close)"
  else
    log_fail "noxctl $surface (toggle close) — exit code $?"
  fi

  sleep 0.2
done

# Capture a rendered panel for screenshot-driven layout checks when grim is
# available. The file is intentionally outside the repository.
if command -v grim >/dev/null 2>&1; then
  toggle_surface control 2>/dev/null || true
  sleep 0.5
  if grim /tmp/noxflow-smoke-control.png 2>/dev/null; then
    log_info "Screenshot saved to /tmp/noxflow-smoke-control.png"
  fi
fi

echo ""

# ── Rapid toggle test ──
echo "--- Rapid toggle test (launcher, 10x) ---"

for i in $(seq 1 10); do
  if toggle_surface launcher 2>/dev/null; then
    :
  else
    log_fail "Rapid toggle #$i failed"
  fi
  sleep 0.15
done

log_pass "Rapid toggle (launcher 10x) completed"
# Make sure it's closed
toggle_surface launcher 2>/dev/null || true

echo ""

# A close followed immediately by a reopen used to leave the coordinator
# reporting an open panel while its layer had already been destroyed. Check
# the compositor's actual layer, rather than trusting the IPC state alone.
if command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
  "$NOXCTL" close 2>/dev/null || true
  sleep 0.4
  baseline_layers=$(hyprctl layers -j | jq '[.[] .levels[][] | select((.namespace == "quickshell" or .namespace == "noxflow-morph") and .h > 100)] | length')
  toggle_surface notifications
  sleep 0.4
  toggle_surface notifications
  toggle_surface notifications
  sleep 0.6
  reopened_layers=$(hyprctl layers -j | jq '[.[] .levels[][] | select((.namespace == "quickshell" or .namespace == "noxflow-morph") and .h > 100)] | length')
  if (( reopened_layers > baseline_layers )); then
    log_pass "Notifications layer survives close and immediate reopen"
  else
    log_fail "Notifications layer missing after close and immediate reopen"
  fi
  "$NOXCTL" close 2>/dev/null || true
  sleep 0.4
fi

echo ""

# ── Log check: new QML errors ──
echo "--- Journal log check (since test start) ---"

# Match real QML faults, not incidental strings. The old pattern
# `grep -ci 'error\|...'` matched any line containing "error", including the
# benign `QDBusError: ... The name org.freedesktop.Notifications was not
# provided by any .service files` warning that Quickshell emits whenever the
# notification portal is absent — so the gate failed on a healthy shell.
# QML faults are logged by Quickshell as `file.qml:NN:M: <message>`, so anchor
# on the severity token the logger emits rather than free text.
LOG_LINES="$(journalctl --user -u noxflow-shell --since "@$TEST_START" --no-pager 2>/dev/null || true)"

ERROR_RE='ReferenceError|TypeError|SyntaxError|is not a function|is not defined|Unable to assign|cannot read property|QML .*: (Error|.*Error:)|(WARN|ERROR) qml:'

ERROR_COUNT="$(grep -Ec "$ERROR_RE" <<<"$LOG_LINES" || true)"

if [ "$ERROR_COUNT" -eq 0 ]; then
  log_pass "No new QML errors or warnings in journal"
else
  log_fail "$ERROR_COUNT new QML error/warning lines in journal:"
  grep -E "$ERROR_RE" <<<"$LOG_LINES" | head -20
fi

echo ""

# ── Force-close all surfaces for clean exit ──
echo "--- Cleanup: force-close all surfaces ---"

# Use explicit close IPC rather than toggles: cleanup must be idempotent even
# when a preceding test failed or a panel was already closed.
for close_call in \
  closePanel \
  closeNotifications \
  closeCalendar \
  closeLauncher \
  closeDashboard \
  closeCapture \
  closeSettings \
  closeSyncPanel \
  closeRadialWheel \
  closeAtlas \
  closeWallpaperCarousel \
  closeScratchpadNote \
  closeWorkspaceOverview \
  closeAiBridgePanel; do
  quickshell ipc -p "$IPC_PATH" call noxctl "$close_call" >/dev/null 2>&1 || true
done
sleep 0.5
log_info "All surfaces explicitly closed"

# A full-screen quickshell layer after cleanup means an invisible modal is
# still alive and can intercept input. Keep this diagnostic-only on compositors
# that do not expose layer output.
if command -v hyprctl >/dev/null 2>&1; then
  EXTRA_LAYERS=$(hyprctl layers -a 2>/dev/null | awk '/namespace: quickshell/ && /xywh: 0 40/ { count++ } END { print count+0 }')
  if [ "$EXTRA_LAYERS" -eq 0 ]; then
    log_pass "No full-screen quickshell layer remains after cleanup"
  else
    log_fail "$EXTRA_LAYERS full-screen quickshell layer(s) remain after cleanup"
    hyprctl layers -a 2>/dev/null | sed -n '/namespace: quickshell/,+2p' | head -20
  fi
fi

echo ""

# ── Manual verification instructions ──
echo "--- Manual verification ---"
echo "  Visually confirm no surfaces are visible:"
echo "    • Look at all monitors — no overlays, no panels open"
echo ""
echo "  Physical keyboard tests (run manually):"
echo "    • Super+Tab — Overview opens and closes"
echo "    • Super+D — Dashboard opens and closes"
echo "    • Super+Space — Launcher opens and closes"
echo "    • Super+, — Settings opens, Escape closes it"
echo "    • Super+Shift+B — Control Centre opens, Escape closes it"
echo "    • Super+N — Notification Centre opens, Escape closes it"
echo "    • Super+Shift+S — Capture opens, draw a region, Escape twice"
echo "    • Open Dashboard → press Super+D again during animation — should reverse"
echo "    • Open Overview → press Escape immediately — should close"
echo ""

echo "--- Results ---"
echo "  Passes: $PASS"
echo "  Failures: $FAIL"

if [ "$FAIL" -gt 0 ]; then
  echo "  Status: ${RED}FAILED${NC}"
  exit 1
else
  echo "  Status: ${GREEN}PASSED${NC}"
  exit 0
fi
