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
violations="$(grep -E 'WARN' <<<"$out" | grep -Ev 'QLocalSocket::PeerClosedError|noxd socket disconnected' || true)"
if [[ -n "$violations" ]]; then
  echo "FAIL: the running shell reported warnings:" >&2
  head -20 <<<"$violations" >&2
  exit 1
fi

printf 'NoxFlow configuration loaded cleanly\n'
