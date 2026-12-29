#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
test_dir="$(mktemp -d)"
trap 'rm -rf -- "$test_dir"' EXIT
export HOME="$test_dir/home" XDG_CONFIG_HOME="$test_dir/config" XDG_RUNTIME_DIR="$test_dir/run"
export MONITOR_TEST_OUTPUTS="$test_dir/outputs.json" MONITOR_TEST_CALLS="$test_dir/calls"
export PATH="$test_dir/bin:$PATH"
mkdir -p "$XDG_CONFIG_HOME/hypr" "$XDG_RUNTIME_DIR" "$test_dir/bin"

cat >"$test_dir/bin/hyprctl" <<'EOF'
#!/usr/bin/env bash
if [[ $1 == eval ]]; then
  printf '%s\n' "$2" >>"$MONITOR_TEST_CALLS"
  if [[ $2 == *'disabled = true'* && ${MONITOR_TEST_FAIL_DISABLE:-0} == 1 ]]; then
    exit 1
  fi
elif [[ $1 == dispatch ]]; then
  exit 0
else
  cat "$MONITOR_TEST_OUTPUTS"
fi
EOF
chmod +x "$test_dir/bin/hyprctl"

state="$XDG_CONFIG_HOME/hypr/monitor-layout.json"
controller="$root/hypr/scripts/monitor-control.sh"
printf '%s\n' '{"layout":"dynamic-right","external_mode":"preferred","external_scale":"1.5","internal_scale":"1.25","external_name":""}' >"$state"
printf '%s\n' '[{"name":"eDP-1","disabled":false,"width":1920,"height":1080,"scale":1.25}]' >"$MONITOR_TEST_OUTPUTS"
if "$controller" mirror >"$test_dir/error" 2>&1; then
  printf 'Mirror unexpectedly succeeded on one output\n' >&2
  exit 1
fi
rg -q 'Mirror requires an external display' "$test_dir/error"
[[ ! -e "$MONITOR_TEST_CALLS" ]]
jq -e '.layout == "dynamic-right"' "$state" >/dev/null

printf '%s\n' '[{"name":"eDP-1","disabled":false,"width":1920,"height":1080,"scale":1.25},{"name":"HDMI-A-2","disabled":true,"width":2560,"height":1440,"scale":1.5}]' >"$MONITOR_TEST_OUTPUTS"
"$controller" mirror
rg -q 'output = "HDMI-A-2".*scale = 1\.5.*mirror = "eDP-1"' "$MONITOR_TEST_CALLS"
jq -e '.layout == "mirror"' "$state" >/dev/null

if MONITOR_TEST_FAIL_DISABLE=1 "$controller" laptop-only; then
  printf 'Laptop-only unexpectedly succeeded after a failed compositor operation\n' >&2
  exit 1
fi
jq -e '.layout == "mirror" and .internal_scale == "1.25" and .external_scale == "1.5"' "$state" >/dev/null
printf 'Monitor tests passed for single-output guard, disabled-output discovery and failed-layout recovery\n'
