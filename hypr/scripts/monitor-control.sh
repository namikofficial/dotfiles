#!/usr/bin/env bash
set -euo pipefail

STATE_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/monitor-layout.json"
RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
LAYOUT_SIG_FILE="$RUNTIME_DIR/noxflow/monitor-layout.sig"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROFI="$SCRIPT_DIR/lib/rofi.sh"
ROFI_THEME="$HOME/.config/rofi/actions.rasi"
INTERNAL_MONITOR="eDP-1"
LOG_LIB="$HOME/.config/hypr/scripts/lib/log.sh"

ensure_state() {
  mkdir -p "$(dirname "$STATE_FILE")"
  if [[ ! -s "$STATE_FILE" ]]; then
    cat >"$STATE_FILE" <<'EOF'
{"layout":"dynamic-up","external_mode":"preferred","external_scale":"1","internal_scale":"1","external_name":""}
EOF
  else
    local tmp
    tmp="$(mktemp)"
    jq '
      .layout = (.layout // "dynamic-up")
      | .external_mode = (.external_mode // "preferred")
      | .external_scale = (.external_scale // "1")
      | .internal_scale = (.internal_scale // "1")
      | .external_name = (.external_name // "")
      | del(.external_desc)
    ' "$STATE_FILE" >"$tmp" && mv "$tmp" "$STATE_FILE"
  fi
}

current_layout_signature() {
  local marker
  marker="$(pgrep -x Hyprland 2>/dev/null | head -n1 || printf 'none')"
  printf '%s|' "$marker"
  hyprctl monitors -j 2>/dev/null |
    jq -r 'sort_by(.name) | map([.name, (.x|tostring), (.y|tostring), (.width|tostring), (.height|tostring), (.scale|tostring), (.mirrorOf // "none")] | join(":")) | join(",")'
}

hypr_monitor() {
  local output="$1" mode="$2" position="$3" scale="$4" mirror="${5:-}"
  local code="hl.monitor({output = \"$output\", mode = \"$mode\", position = \"$position\", scale = $scale, mirror = \"$mirror\"})"
  hyprctl eval "$code" >/dev/null 2>&1
}

hypr_disable_monitor() {
  hyprctl eval "hl.monitor({output = \"$1\", disabled = true})" >/dev/null
}

state_get() {
  local key="$1"
  jq -r --arg key "$key" '.[$key]' "$STATE_FILE"
}

state_set() {
  local key="$1"
  local value="$2"
  local tmp
  tmp="$(mktemp)"
  jq --arg key "$key" --arg value "$value" '.[$key] = $value' "$STATE_FILE" >"$tmp"
  mv "$tmp" "$STATE_FILE"
  # A changed preference must always be applied, even if the current output
  # geometry happens to match the cached signature.
  rm -f "$LAYOUT_SIG_FILE"
}

notify() {
  local title="$1"
  local body="$2"
  command -v notify-send >/dev/null 2>&1 || return 0
  notify-send -a "Monitor Control" "$title" "$body"
}

emit_event() {
  local sev="$1"
  local title="$2"
  local body="${3:-}"
  if [[ -x "$LOG_LIB" ]]; then
    "$LOG_LIB" --emit "$sev" monitor-control "$title" "$body" "" "" >/dev/null 2>&1 || true
  fi
}

detect_external_name() {
  command -v hyprctl >/dev/null 2>&1 || return 0
  hyprctl -j monitors all 2>/dev/null |
    jq -r --arg internal "$INTERNAL_MONITOR" '
        [
          .[]
          | select(.name != $internal)
        ] | sort_by([(.disabled // false), .name]) | .[0].name // empty
      ' |
    sed -e '/^$/d'
}

resolve_external_name() {
  ensure_state

  local detected saved
  detected="$(detect_external_name || true)"
  if [[ -n "$detected" ]]; then
    state_set external_name "$detected"
    printf '%s\n' "$detected"
    return 0
  fi

  saved="$(state_get external_name)"
  if [[ "$saved" != "null" && -n "$saved" ]]; then
    printf '%s\n' "$saved"
  fi
}

all_connected_monitors() {
  hyprctl -j monitors all 2>/dev/null |
    jq -r '.[] | select((.disabled // false) | not) | .name' |
    sed -e '/^$/d' |
    sort
}

first_connected_external() {
  hyprctl -j monitors all 2>/dev/null |
    jq -r --arg internal "$INTERNAL_MONITOR" '
        [
          .[]
          | select(.name != $internal and ((.disabled // false) | not))
          | .name
        ] | sort | .[0] // empty
      ' |
    sed -e '/^$/d'
}

apply_workspace_routing() {
  local external ws
  external="$(first_connected_external || true)"

  # Keep primary desk workspaces on the laptop panel.
  for ws in 1 2 3 4 5; do
    hyprctl dispatch moveworkspacetomonitor "$ws" "$INTERNAL_MONITOR" >/dev/null 2>&1 || true
  done

  # Route 6-10 to the first currently connected external display.
  if [[ -n "$external" ]]; then
    for ws in 6 7 8 9 10; do
      hyprctl dispatch moveworkspacetomonitor "$ws" "$external" >/dev/null 2>&1 || true
    done
  else
    for ws in 6 7 8 9 10; do
      hyprctl dispatch moveworkspacetomonitor "$ws" "$INTERNAL_MONITOR" >/dev/null 2>&1 || true
    done
  fi
}

position_row_no_overlap() {
  local internal_scale external_scale external_mode
  internal_scale="$(state_get internal_scale)"
  external_scale="$(state_get external_scale)"
  external_mode="$(state_get external_mode)"

  mapfile -t connected < <(all_connected_monitors)
  if [[ "${#connected[@]}" -eq 0 ]]; then
    return 0
  fi

  local ordered=()
  local have_internal=0
  for mon in "${connected[@]}"; do
    if [[ "$mon" == "$INTERNAL_MONITOR" ]]; then
      have_internal=1
      break
    fi
  done

  if [[ "$have_internal" -eq 1 ]]; then
    ordered+=("$INTERNAL_MONITOR")
    for mon in "${connected[@]}"; do
      [[ "$mon" == "$INTERNAL_MONITOR" ]] && continue
      ordered+=("$mon")
    done
  else
    ordered=("${connected[@]}")
  fi

  local x=0
  local mon mode scale width step
  for mon in "${ordered[@]}"; do
    if [[ "$mon" == "$INTERNAL_MONITOR" ]]; then
      mode="preferred"
      scale="$internal_scale"
    else
      mode="$external_mode"
      scale="$external_scale"
    fi

    hypr_monitor "$mon" "$mode" "${x}x0" "$scale" ||
      hypr_monitor "$mon" preferred "${x}x0" "$scale" || true

    width="$(hyprctl monitors -j 2>/dev/null | jq -r --arg mon "$mon" '.[] | select(.name == $mon) | .width // 1920' | head -n1)"
    step="$(awk -v w="${width:-1920}" -v s="${scale:-1}" 'BEGIN { if (s <= 0) s = 1; v = int((w / s) + 0.5); if (v < 640) v = 640; print v }')"
    x=$((x + step))
  done
}

position_stack_up_no_overlap() {
  local internal_scale external_scale external_mode
  internal_scale="$(state_get internal_scale)"
  external_scale="$(state_get external_scale)"
  external_mode="$(state_get external_mode)"

  mapfile -t connected < <(all_connected_monitors)
  if [[ "${#connected[@]}" -eq 0 ]]; then
    return 0
  fi

  local ordered=()
  local have_internal=0
  for mon in "${connected[@]}"; do
    if [[ "$mon" == "$INTERNAL_MONITOR" ]]; then
      have_internal=1
      break
    fi
  done

  if [[ "$have_internal" -eq 1 ]]; then
    ordered+=("$INTERNAL_MONITOR")
    for mon in "${connected[@]}"; do
      [[ "$mon" == "$INTERNAL_MONITOR" ]] && continue
      ordered+=("$mon")
    done
  else
    ordered=("${connected[@]}")
  fi

  local mon mode scale height step y

  # Anchor internal panel at 0x0 when present.
  if [[ "$have_internal" -eq 1 ]]; then
    hypr_monitor "$INTERNAL_MONITOR" preferred 0x0 "$internal_scale" || true
    y=0
    for mon in "${ordered[@]}"; do
      [[ "$mon" == "$INTERNAL_MONITOR" ]] && continue

      mode="$external_mode"
      scale="$external_scale"
      height="$(hyprctl monitors -j 2>/dev/null | jq -r --arg mon "$mon" '.[] | select(.name == $mon) | .height // 1080' | head -n1)"
      step="$(awk -v h="${height:-1080}" -v s="${scale:-1}" 'BEGIN { if (s <= 0) s = 1; v = int((h / s) + 0.5); if (v < 480) v = 480; print v }')"
      y=$((y - step))

      hypr_monitor "$mon" "$mode" "0x${y}" "$scale" ||
        hypr_monitor "$mon" preferred "0x${y}" "$scale" || true
    done
    return 0
  fi

  # No internal panel detected: stack from top to bottom.
  y=0
  for mon in "${ordered[@]}"; do
    mode="$external_mode"
    scale="$external_scale"
    hypr_monitor "$mon" "$mode" "0x${y}" "$scale" ||
      hypr_monitor "$mon" preferred "0x${y}" "$scale" || true

    height="$(hyprctl monitors -j 2>/dev/null | jq -r --arg mon "$mon" '.[] | select(.name == $mon) | .height // 1080' | head -n1)"
    step="$(awk -v h="${height:-1080}" -v s="${scale:-1}" 'BEGIN { if (s <= 0) s = 1; v = int((h / s) + 0.5); if (v < 480) v = 480; print v }')"
    y=$((y + step))
  done
}

apply_state_inner() {
  ensure_state

  local layout external_mode external_scale internal_scale external_name
  layout="$(state_get layout)"
  external_mode="$(state_get external_mode)"
  external_scale="$(state_get external_scale)"
  internal_scale="$(state_get internal_scale)"
  external_name="$(resolve_external_name)"

  # A mirrored or disabled output disappears from the layout; restore it as a
  # normal output before any extend/position rule can see it.
  if [[ "$layout" != "mirror" && "$layout" != "internal" && -n "$external_name" ]]; then
    hypr_monitor "$external_name" "$external_mode" auto-right "$external_scale" ""
  fi

  if [[ "$layout" == "internal" ]]; then
    local mon monitor_json
    monitor_json="$(hyprctl -j monitors all)"
    if ! jq -e --arg internal "$INTERNAL_MONITOR" 'any(.[]; .name == $internal)' >/dev/null <<<"$monitor_json"; then
      printf 'Internal display %s is unavailable\n' "$INTERNAL_MONITOR" >&2
      return 1
    fi
    hypr_monitor "$INTERNAL_MONITOR" preferred 0x0 "$internal_scale"
    while IFS= read -r mon; do
      hypr_disable_monitor "$mon"
    done < <(jq -r --arg internal "$INTERNAL_MONITOR" '.[] | select(.name != $internal) | .name' <<<"$monitor_json")
    apply_workspace_routing
    hyprctl dispatch dpms on >/dev/null || true
    emit_event info "Monitor layout applied" "Layout=internal only"
    return 0
  fi

  if [[ "$layout" == "mirror" ]]; then
    # Mirror the laptop panel onto the external output. Both screens show the
    # same image, so all workspaces must live on the internal monitor.
    if [[ -z "$external_name" ]]; then
      hypr_monitor "$INTERNAL_MONITOR" preferred 0x0 "$internal_scale" || true
      apply_workspace_routing
      hyprctl dispatch dpms on >/dev/null || true
      emit_event info "Monitor layout applied" "Layout=mirror (internal only)"
      return 0
    fi

    hypr_monitor "$INTERNAL_MONITOR" preferred 0x0 "$internal_scale" || true
    hypr_monitor "$external_name" "$external_mode" 0x0 "$external_scale" "$INTERNAL_MONITOR"
    for ws in $(seq 1 10); do
      hyprctl dispatch moveworkspacetomonitor "$ws" "$INTERNAL_MONITOR" >/dev/null 2>&1 || true
    done
    hyprctl dispatch dpms on >/dev/null || true
    emit_event info "Monitor layout applied" "Layout=mirror mode=$external_mode"
    return 0
  fi

  if [[ "$layout" == "dynamic-right" ]]; then
    position_row_no_overlap
    apply_workspace_routing
    hypr_monitor "" preferred auto-right 1 || true
    hyprctl dispatch dpms on >/dev/null || true
    emit_event info "Monitor layout applied" "Layout=dynamic-right"
    return 0
  fi

  if [[ "$layout" == "dynamic-up" ]]; then
    position_stack_up_no_overlap
    apply_workspace_routing
    hypr_monitor "" preferred auto-up 1 || true
    hyprctl dispatch dpms on >/dev/null || true
    emit_event info "Monitor layout applied" "Layout=dynamic-up"
    return 0
  fi

  if [[ -z "$external_name" ]]; then
    hypr_monitor "$INTERNAL_MONITOR" preferred 0x0 "$internal_scale" || true
    apply_workspace_routing
    hypr_monitor "" preferred auto-right 1 || true
    hyprctl dispatch dpms on >/dev/null || true
    emit_event info "Monitor layout applied" "Internal-only fallback active"
    return 0
  fi

  case "$layout" in
    external-up)
      hypr_monitor "$external_name" "$external_mode" 0x0 "$external_scale"
      hypr_monitor "$INTERNAL_MONITOR" preferred auto-down "$internal_scale"
      ;;
    external-right)
      hypr_monitor "$INTERNAL_MONITOR" preferred 0x0 "$internal_scale"
      hypr_monitor "$external_name" "$external_mode" auto-right "$external_scale"
      ;;
    external-left)
      hypr_monitor "$external_name" "$external_mode" 0x0 "$external_scale"
      hypr_monitor "$INTERNAL_MONITOR" preferred auto-right "$internal_scale"
      ;;
    external-down)
      hypr_monitor "$INTERNAL_MONITOR" preferred 0x0 "$internal_scale"
      hypr_monitor "$external_name" "$external_mode" auto-down "$external_scale"
      ;;
    *)
      echo "unknown layout: $layout" >&2
      exit 1
      ;;
  esac

  apply_workspace_routing
  hypr_monitor "" preferred auto-right 1 || true
  hyprctl dispatch dpms on >/dev/null || true
  emit_event info "Monitor layout applied" "Layout=$layout mode=$external_mode"
}

apply_state() {
  ensure_state

  # Reapplying an unchanged layout makes Hyprland warp the pointer to the
  # centre of the monitor and can retrain a flaky link. Only apply when the
  # actual output set/geometry changed, and never reuse a signature from a
  # previous compositor session.
  local sig saved
  sig="$(current_layout_signature)"
  saved="$(cat "$LAYOUT_SIG_FILE" 2>/dev/null || true)"
  if [[ -n "$sig" && "$sig" == "$saved" ]]; then
    return 0
  fi

  apply_state_inner
  mkdir -p "$(dirname "$LAYOUT_SIG_FILE")"
  # Store the post-apply geometry; applying can itself change it.
  current_layout_signature >"$LAYOUT_SIG_FILE"
}

recover_outputs() {
  apply_state
  hyprctl dispatch dpms on >/dev/null || true

  local status_path connector connected_outputs
  connected_outputs="$(all_connected_monitors)"
  for status_path in /sys/class/drm/card*-*/status; do
    [[ -r "$status_path" ]] || continue
    [[ "$(<"$status_path")" == connected ]] || continue

    connector="${status_path%/status}"
    connector="${connector##*/}"
    connector="${connector#card[0-9]*-}"
    [[ "$connector" == eDP-* ]] && continue
    if ! grep -Fxq "$connector" <<<"$connected_outputs"; then
      printf 'Linux detects %s, but Hyprland cannot see it. Log out and back in to start the compositor with hybrid GPU routing.\n' \
        "$connector" >&2
      return 1
    fi
  done
}

show_menu() {
  ensure_state
  local current_layout current_mode current_external choice action
  current_layout="$(state_get layout)"
  current_mode="$(state_get external_mode)"
  current_external="$(resolve_external_name)"

  choice="$(
    cat <<EOF | "$ROFI" -dmenu -i -p "Monitor Control" -theme "$ROFI_THEME" || true
Recover displays|recover
External: ${current_external}|noop
Mirror / duplicate external on laptop$([[ "$current_layout" == "mirror" ]] && printf ' (Current)')|layout:mirror
Extend: external right of laptop (recommended)$([[ "$current_layout" == "dynamic-right" ]] && printf ' (Current)')|layout:dynamic-right
Extend: external above laptop$([[ "$current_layout" == "dynamic-up" ]] && printf ' (Current)')|layout:dynamic-up
External above laptop$([[ "$current_layout" == "external-up" ]] && printf ' (Current)')|layout:external-up
External right of laptop$([[ "$current_layout" == "external-right" ]] && printf ' (Current)')|layout:external-right
External left of laptop$([[ "$current_layout" == "external-left" ]] && printf ' (Current)')|layout:external-left
External below laptop$([[ "$current_layout" == "external-down" ]] && printf ' (Current)')|layout:external-down
External mode: preferred$([[ "$current_mode" == "preferred" ]] && printf ' (Current)')|mode:preferred
External mode: 1920x1080@143.98$([[ "$current_mode" == "1920x1080@143.98" ]] && printf ' (Current)')|mode:1920x1080@143.98
External mode: 3840x2160@60$([[ "$current_mode" == "3840x2160@60" ]] && printf ' (Current)')|mode:3840x2160@60
Reset monitor state file|reset
EOF
  )"
  [[ -n "$choice" ]] || exit 0
  action="${choice##*|}"

  case "$action" in
    recover)
      if recover_outputs; then
        notify "Monitors" "Display rules reapplied"
      else
        notify "Monitor recovery needed" "Linux sees the display but Hyprland does not. Log out and back in with hybrid GPU routing."
      fi
      ;;
    layout:mirror)
      state_set layout mirror
      apply_state
      notify "Monitors" "Mirror mode enabled"
      ;;
    layout:dynamic-right)
      state_set layout dynamic-right
      apply_state
      notify "Monitors" "Dynamic auto layout enabled"
      ;;
    layout:dynamic-up)
      state_set layout dynamic-up
      apply_state
      notify "Monitors" "Dynamic auto layout up enabled"
      ;;
    layout:external-up)
      state_set layout external-up
      apply_state
      notify "Monitors" "External display placed above laptop"
      ;;
    layout:external-right)
      state_set layout external-right
      apply_state
      notify "Monitors" "External display placed to the right"
      ;;
    layout:external-left)
      state_set layout external-left
      apply_state
      notify "Monitors" "External display placed to the left"
      ;;
    layout:external-down)
      state_set layout external-down
      apply_state
      notify "Monitors" "External display placed below laptop"
      ;;
    mode:preferred)
      state_set external_mode preferred
      apply_state
      notify "Monitors" "External mode set to preferred"
      ;;
    mode:1920x1080@143.98)
      state_set external_mode "1920x1080@143.98"
      apply_state
      notify "Monitors" "External mode set to 1080p144"
      ;;
    mode:3840x2160@60)
      state_set external_mode "3840x2160@60"
      apply_state
      notify "Monitors" "External mode set to 4K60"
      ;;
    reset)
      rm -f "$STATE_FILE"
      rm -f "$LAYOUT_SIG_FILE"
      ensure_state
      apply_state
      notify "Monitors" "Monitor state reset to defaults"
      ;;
    noop)
      exit 0
      ;;
    *)
      exit 0
      ;;
  esac
}

apply_layout_choice() {
  local choice="$1" previous
  ensure_state
  previous="$(state_get layout)"
  state_set layout "$choice"
  if "$0" apply; then return 0; fi
  state_set layout "$previous"
  if ! "$0" apply; then
    printf 'Could not restore the previous display layout (%s)\n' "$previous" >&2
  fi
  return 1
}

case "${1:-menu}" in
  apply)
    apply_state
    ;;
  mirror)
    if [[ -z "$(detect_external_name)" ]]; then
      printf 'Mirror requires an external display\n' >&2
      exit 1
    fi
    apply_layout_choice mirror
    ;;
  extend)
    apply_layout_choice dynamic-right
    ;;
  laptop-only)
    apply_layout_choice internal
    ;;
  recover)
    recover_outputs
    ;;
  menu)
    show_menu
    ;;
  *)
    echo "Usage: monitor-control.sh [menu|apply|recover|mirror|extend|laptop-only]" >&2
    exit 1
    ;;
esac
