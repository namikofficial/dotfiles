#!/usr/bin/env sh
# NoxFlow theme-sync: OKLCH / Material-3 tonal engine + full desktop fan-out.
#
# The canonical palette is compiled by nox-theme.py (OKLCH, WCAG-validated).
# This script selects mode/variant, honours a locked palette, extracts a frame
# from mpvpaper video wallpapers, renders every adapter through
# theme/nox-theme-targets.py, runs theme-hooks.d, and refreshes live apps.
set -eu

script_dir="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/hypr"
config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/noxflow"
mkdir -p "$cache_dir" "$state_dir"

palette_json="$cache_dir/theme-palette.json"
palette_env="$cache_dir/theme-palette.env"
kitty_colors="$cache_dir/theme-colors-kitty.conf"
nvim_colors="$cache_dir/theme-nvim.lua"
tmux_colors="$cache_dir/theme-colors-tmux.conf"
sddm_palette="$cache_dir/theme-colors-sddm.js"
vscode_colors="$cache_dir/noxflow-vscode-color-theme.json"
receipt_file="$cache_dir/theme-apply-receipt.json"
vscode_theme_dir="$HOME/.vscode/extensions/noxflow.dynamic-theme-0.0.1"
lock_file="${XDG_RUNTIME_DIR:-/tmp}/noxflow-theme-sync.lock"
palette_lock="$state_dir/theme-palette.lock"
legacy_palette_lock="$cache_dir/theme-palette.lock"
settings_json="$config_home/noxflow/settings.json"
hooks_dir="$config_home/hypr/scripts/theme-hooks.d"
[ -d "$hooks_dir" ] || hooks_dir="$script_dir/theme-hooks.d"

compiler="$script_dir/nox-theme.py"
[ -f "$compiler" ] || compiler="$config_home/hypr/scripts/nox-theme.py"
helper="$script_dir/../../theme/nox-theme-targets.py"
if [ ! -f "$helper" ]; then
  helper="$HOME/.config/dotfiles/repo/theme/nox-theme-targets.py"
fi
vscode_gen="$script_dir/vscode-theme.py"
[ -x "$vscode_gen" ] || vscode_gen="$config_home/hypr/scripts/vscode-theme.py"

usage() {
  cat <<'USAGE'
Usage: theme-sync.sh [WALLPAPER] [--mode dark|light|auto|oled]
                     [--variant tonal-spot|vibrant|fidelity|monochrome]
                     [--force] [--lock] [--unlock]

  WALLPAPER   Image or video (mpvpaper) path; defaults to ~/.cache/current-wallpaper.
  --mode      Force dark/light scheme (auto lets the compiler infer from policy/image).
  --variant   Material-3 scheme variant: tonal-spot (default), vibrant, fidelity, monochrome.
  --force     Regenerate even when the palette is locked.
  --lock      Write the lockedPalette marker.
  --unlock    Remove the lockedPalette marker.
USAGE
}

wall=""
wall_explicit=0
mode="${NOX_THEME_MODE:-auto}"
variant="${NOX_THEME_VARIANT:-tonal-spot}"
force=0
explicit_mode=0
explicit_variant=0
lock_request=0
unlock_request=0

while [ $# -gt 0 ]; do
  case "$1" in
    --mode)
      [ $# -ge 2 ] || {
        printf 'theme-sync: --mode requires a value\n' >&2
        exit 2
      }
      mode="$2"
      explicit_mode=1
      shift 2
      ;;
    --mode=*)
      mode="${1#*=}"
      explicit_mode=1
      shift
      ;;
    --variant)
      [ $# -ge 2 ] || {
        printf 'theme-sync: --variant requires a value\n' >&2
        exit 2
      }
      variant="$2"
      explicit_variant=1
      shift 2
      ;;
    --variant=*)
      variant="${1#*=}"
      explicit_variant=1
      shift
      ;;
    --force)
      force=1
      shift
      ;;
    --lock)
      lock_request=1
      shift
      ;;
    --unlock)
      unlock_request=1
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    --)
      shift
      if [ $# -gt 0 ]; then
        wall="$1"
        wall_explicit=1
      fi
      shift || true
      ;;
    -*)
      printf 'theme-sync: unknown option: %s\n' "$1" >&2
      exit 2
      ;;
    *)
      wall="$1"
      wall_explicit=1
      shift
      ;;
  esac
done

# Settings may provide late-bound defaults when the caller did not override.
if [ -f "$settings_json" ]; then
  if [ "$explicit_mode" -eq 0 ] && [ -z "${NOX_THEME_MODE:-}" ]; then
    setting_mode="$(jq -r '.theme.mode // .themeMode // empty' "$settings_json" 2>/dev/null || true)"
    if [ -n "$setting_mode" ]; then
      mode="$setting_mode"
    fi
  fi
  if [ "$explicit_variant" -eq 0 ] && [ -z "${NOX_THEME_VARIANT:-}" ]; then
    setting_variant="$(jq -r '.theme.variant // .themeVariant // empty' "$settings_json" 2>/dev/null || true)"
    if [ -n "$setting_variant" ]; then
      variant="$setting_variant"
    fi
  fi
fi

case "$mode" in
  dark | light | auto | oled) ;;
  *)
    printf 'theme-sync: invalid mode %s (expected dark, light, auto or oled)\n' "$mode" >&2
    exit 2
    ;;
esac
case "$variant" in
  tonal-spot | vibrant | fidelity | monochrome) ;;
  *)
    printf 'theme-sync: invalid variant %s (expected tonal-spot, vibrant, fidelity or monochrome)\n' "$variant" >&2
    exit 2
    ;;
esac

if [ "$lock_request" -eq 1 ]; then
  mkdir -p "$state_dir"
  : >"$palette_lock"
fi
if [ "$unlock_request" -eq 1 ]; then
  rm -f "$palette_lock" "$legacy_palette_lock"
fi

is_locked=0
if [ "${NOX_THEME_LOCK:-0}" = "1" ]; then
  is_locked=1
fi
if [ -f "$palette_lock" ] || [ -f "$legacy_palette_lock" ]; then
  is_locked=1
fi
if [ -f "$settings_json" ] && jq -e '(.theme.lockedPalette // .lockedPalette) == true' "$settings_json" >/dev/null 2>&1; then
  is_locked=1
fi
if [ "$lock_request" -eq 1 ]; then
  is_locked=1
fi

kitty_runtime_dir="${XDG_RUNTIME_DIR:-/tmp}"
kitty_remote_all() {
  command -v kitty >/dev/null 2>&1 || return 2
  found=0
  applied=0
  for sock in "$kitty_runtime_dir"/kitty-control*; do
    [ -S "$sock" ] || continue
    found=1
    if kitty @ --to "unix:$sock" "$@" >/dev/null 2>&1; then
      applied=1
    fi
  done
  if [ "$found" -eq 0 ]; then
    return 2
  fi
  [ "$applied" -eq 1 ] && return 0
  return 1
}

extract_video_frame() {
  video="$1"
  frame="$2"
  command -v ffmpeg >/dev/null 2>&1 || return 1
  if [ -s "$frame" ]; then
    return 0
  fi
  tmp="${frame}.tmp.$$.jpg"
  for seek in 1 0; do
    rm -f "$tmp"
    if ffmpeg -hide_banner -loglevel error -y -ss "$seek" -i "$video" \
      -frames:v 1 -vf "scale=960:-2" "$tmp" >/dev/null 2>&1 && [ -s "$tmp" ]; then
      mv -f "$tmp" "$frame"
      return 0
    fi
  done
  rm -f "$tmp"
  return 1
}

run_targets() {
  stage="$1"
  if [ "$is_locked" -eq 1 ]; then
    python3 "$helper" --palette "$palette_json" --cache-dir "$cache_dir" \
      --wallpaper "$wall" --variant "$palette_variant" --locked --stage "$stage"
  else
    python3 "$helper" --palette "$palette_json" --cache-dir "$cache_dir" \
      --wallpaper "$wall" --variant "$palette_variant" --stage "$stage"
  fi
}

receipt_targets=""
receipt_ready=0
receipt_timestamp=""
receipt_generation="unknown"

record_target() {
  name="$1"
  group="$2"
  status="$3"
  detail="${4:-}"
  printf '%s\t%s\t%s\t%s\n' "$name" "$group" "$status" "$detail" >>"$receipt_targets"
}

write_receipt() {
  rc="$1"
  [ "$receipt_ready" -eq 1 ] || return 0
  for spec in \
    essential:palette essential:palette-env essential:hyprland essential:kitty \
    essential:nvim essential:tmux essential:theme-targets \
    optional:hooks optional:vscode optional:sddm optional:gsettings \
    optional:papirus optional:hyprland-live optional:kitty-live \
    optional:tmux-live optional:nvim-live; do
    group="${spec%%:*}"
    name="${spec#*:}"
    if ! awk -F '\t' -v n="$name" '$1 == n { found = 1 } END { exit !found }' \
      "$receipt_targets" 2>/dev/null; then
      printf '%s\t%s\tskipped\tnot-reached\n' "$name" "$group" >>"$receipt_targets"
    fi
  done

  overall="success"
  [ "$rc" -eq 0 ] || overall="failure"
  tmp="$cache_dir/.theme-apply-receipt.json.tmp.$$"
  if awk -F '\t' -v ts="$receipt_timestamp" -v gen="$receipt_generation" -v overall="$overall" '
    BEGIN {
      print "{"
      printf "  \"schema\": \"nox-theme-receipt-v1\",\n"
      printf "  \"timestamp\": \"%s\",\n", ts
      printf "  \"generation\": \"%s\",\n", gen
      printf "  \"status\": \"%s\",\n", overall
      printf "  \"targets\": {\n"
      n = 0
    }
    NF >= 4 {
      line = sprintf("    \"%s\": {\"group\": \"%s\", \"status\": \"%s\", \"detail\": \"%s\"}", $1, $2, $3, $4)
      if (n == 0) {
        printf "%s", line
      } else {
        printf ",\n%s", line
      }
      n++
    }
    END {
      if (n > 0) {
        printf "\n"
      }
      print "  }"
      print "}"
    }
  ' "$receipt_targets" >"$tmp" && mv -f "$tmp" "$receipt_file"; then
    return 0
  fi
  rm -f "$tmp"
  return 0
}

update_receipt_generation() {
  receipt_generation=""
  if command -v sha256sum >/dev/null 2>&1; then
    receipt_generation="$(sha256sum "$palette_json" 2>/dev/null | awk '{print $1}' || true)"
  fi
  if [ -z "$receipt_generation" ]; then
    receipt_generation="$(cksum "$palette_json" 2>/dev/null | awk '{print $1}' || true)"
  fi
  [ -n "$receipt_generation" ] || receipt_generation="unknown"
}

on_exit() {
  rc=$?
  trap - 0 2>/dev/null || true
  if [ "$receipt_ready" -eq 1 ]; then
    write_receipt "$rc"
  fi
  [ -n "$receipt_targets" ] && rm -f "$receipt_targets"
  exit "$rc"
}

# Serialize palette generations. Silently skipping a concurrent run lets the
# wallpaper pointer advance while applications retain the previous palette.
exec 9>"$lock_file"
if ! flock -w 15 9; then
  printf 'theme-sync: timed out waiting for palette lock: %s\n' "$lock_file" >&2
  exit 1
fi

receipt_timestamp="$(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || true)"
[ -n "$receipt_timestamp" ] || receipt_timestamp="unknown"
receipt_targets="$cache_dir/.theme-apply-receipt.targets.$$"
: >"$receipt_targets"
receipt_ready=1
trap on_exit EXIT

if [ "$wall_explicit" -eq 1 ]; then
  if [ -z "$wall" ] || [ ! -f "$wall" ]; then
    record_target palette essential failure wallpaper-missing
    printf 'theme-sync: requested wallpaper not found: %s\n' "${wall:-<empty>}" >&2
    exit 1
  fi
else
  if [ -f "$HOME/.cache/current-wallpaper" ]; then
    wall="$(cat "$HOME/.cache/current-wallpaper" 2>/dev/null || true)"
  fi
  if [ -z "$wall" ] || [ ! -f "$wall" ]; then
    record_target palette essential failure wallpaper-missing
    printf 'theme-sync: no wallpaper specified and current wallpaper is unavailable\n' >&2
    exit 1
  fi
fi

if [ ! -f "$compiler" ]; then
  record_target palette essential failure compiler-missing
  printf 'theme-sync: canonical palette compiler is missing: %s\n' "$compiler" >&2
  exit 1
fi
if [ ! -f "$helper" ]; then
  record_target palette essential failure helper-missing
  printf 'theme-sync: target renderer is missing: %s\n' "$helper" >&2
  exit 1
fi

# mpvpaper video wallpapers do not decode with Pillow; sample a representative
# frame through ffmpeg and key the cache on path, mtime and size.
source_wall="$wall"
case "$(printf '%s' "$wall" | tr '[:upper:]' '[:lower:]')" in
  *.mp4 | *.mkv | *.webm | *.mov | *.m4v | *.avi | *.flv | *.ts | *.gif)
    frame_key="$(printf '%s|%s|%s' "$wall" "$(stat -c '%Y' "$wall" 2>/dev/null || echo 0)" "$(stat -c '%s' "$wall" 2>/dev/null || echo 0)" | cksum | awk '{print $1}')"
    frame_file="$cache_dir/wallpaper-frame-${frame_key}.jpg"
    if extract_video_frame "$wall" "$frame_file"; then
      source_wall="$frame_file"
    else
      record_target palette essential failure video-frame
      printf 'theme-sync: could not extract a frame from video wallpaper %s\n' "$wall" >&2
      exit 1
    fi
    ;;
esac

reuse=0
if [ "$is_locked" -eq 1 ] && [ "$force" -eq 0 ]; then
  if [ -f "$palette_json" ] && jq -e '.schema == "nox-theme-schema-v1" and (.validation.passed == true)' "$palette_json" >/dev/null 2>&1; then
    printf 'theme-sync: palette locked; reusing %s (pass --force to regenerate)\n' "$palette_json" >&2
    reuse=1
  else
    printf 'theme-sync: palette locked but no valid palette exists; generating one\n' >&2
  fi
fi

policy=""
add_policy() {
  if [ -n "$policy" ]; then
    policy="$policy,$1"
  else
    policy="$1"
  fi
}

if [ "$reuse" -eq 0 ]; then
  case "$mode" in
    dark | light | oled) add_policy "mode=$mode" ;;
    auto) ;;
  esac
  case "$variant" in
    tonal-spot) ;;
    vibrant)
      add_policy "personality=vibrant"
      add_policy "chroma_boost=1.35"
      ;;
    fidelity)
      add_policy "chroma_boost=1.05"
      add_policy "surface_tint=0.04"
      ;;
    monochrome)
      add_policy "personality=muted"
      add_policy "chroma_boost=0"
      add_policy "surface_tint=0"
      ;;
  esac

  if [ -n "$policy" ]; then
    if ! python3 "$compiler" "$source_wall" "$palette_json" --validate --policy "$policy"; then
      record_target palette essential failure compile-failed
      exit 1
    fi
  else
    if ! python3 "$compiler" "$source_wall" "$palette_json" --validate; then
      record_target palette essential failure compile-failed
      exit 1
    fi
  fi

  tmp_palette="${palette_json}.tmp.$$"
  if jq --arg variant "$variant" --arg wallpaper "$wall" --arg requested "$mode" \
    --argjson locked "$is_locked" '
      .runtime = ((.runtime // {}) + {
        engine: "matugen-oklch",
        variant: $variant,
        requestedMode: $requested,
        locked: ($locked == 1),
        wallpaper: $wallpaper
      })
      | .runtime.mode = (.scheme.mode // "dark")
    ' "$palette_json" >"$tmp_palette"; then
    mv -f "$tmp_palette" "$palette_json"
  else
    rm -f "$tmp_palette"
  fi
fi

if [ ! -s "$palette_json" ]; then
  record_target palette essential failure not-produced
  printf 'theme-sync: canonical palette was not produced: %s\n' "$palette_json" >&2
  exit 1
fi
if [ "$reuse" -eq 1 ]; then
  record_target palette essential success reused
else
  record_target palette essential success compiled
fi
update_receipt_generation

palette_mode="$(jq -r '.scheme.mode // .runtime.mode // "dark"' "$palette_json" 2>/dev/null || echo dark)"
palette_variant="$(jq -r '.runtime.variant // "tonal-spot"' "$palette_json" 2>/dev/null || echo tonal-spot)"
printf '%s\n' "$palette_mode" >"$cache_dir/theme-mode"

# Render the palette environment first so theme-hooks.d receive THEME_* vars.
if ! run_targets env; then
  record_target palette-env essential failure render-failed
  record_target theme-targets essential failure env-render
  printf 'theme-sync: failed to render theme palette environment\n' >&2
  exit 1
fi
if [ ! -s "$palette_env" ]; then
  record_target palette-env essential failure not-rendered
  record_target theme-targets essential failure env-render
  printf 'theme-sync: required theme palette environment was not rendered: %s\n' "$palette_env" >&2
  exit 1
fi
record_target palette-env essential success rendered
set -a
# shellcheck disable=SC1090
. "$palette_env"
set +a

# Optional per-app hooks for extra utilities (zathura, custom tools, etc.).
hooks_seen=0
hooks_failed=0
if [ -d "$hooks_dir" ]; then
  for hook in "$hooks_dir"/*.sh; do
    [ -f "$hook" ] || continue
    hooks_seen=$((hooks_seen + 1))
    if ! sh "$hook" >/dev/null 2>&1; then
      hooks_failed=$((hooks_failed + 1))
    fi
  done
fi
if [ "$hooks_seen" -eq 0 ]; then
  record_target hooks optional skipped no-hooks
elif [ "$hooks_failed" -gt 0 ]; then
  record_target hooks optional failure hook-failed
else
  record_target hooks optional success applied
fi

# Render every built-in target after hooks so richer generated files win.
if ! run_targets all; then
  record_target theme-targets essential failure render-failed
  printf 'theme-sync: one or more theme targets could not be rendered\n' >&2
  exit 1
fi
record_target theme-targets essential success rendered

required_failed=0
check_required() {
  req_path="$1"
  req_name="$2"
  if [ ! -s "$req_path" ]; then
    record_target "$req_name" essential failure not-rendered
    printf 'theme-sync: required theme target was not rendered: %s\n' "$req_path" >&2
    return 1
  fi
  record_target "$req_name" essential success rendered
  return 0
}
check_required "$cache_dir/theme-colors-hyprland.lua" hyprland || required_failed=1
check_required "$kitty_colors" kitty || required_failed=1
check_required "$nvim_colors" nvim || required_failed=1
check_required "$tmux_colors" tmux || required_failed=1
if [ "$required_failed" -eq 1 ]; then
  exit 1
fi

# VS Code owns its generated extension; never rewrite user settings here.
if [ -x "$vscode_gen" ]; then
  if "$vscode_gen" "$palette_json" --cache "$vscode_colors" \
    --extension-dir "$vscode_theme_dir"; then
    record_target vscode optional success rendered
  else
    record_target vscode optional failure generator-failed
    printf 'theme-sync: VS Code theme was not (fully) updated; previous theme retained\n' >&2
  fi
else
  record_target vscode optional skipped not-executable
  printf 'theme-sync: vscode-theme.py is missing or not executable; VS Code theme skipped\n' >&2
fi

if [ -n "${THEME_ACCENT:-}" ]; then
  printf '%s\n' "$THEME_ACCENT" >"$cache_dir/current-accent"
fi

# SDDM login theme palette (installed system theme, guarded).
sddm_theme_dir="/usr/share/sddm/themes/noxflow"
if [ -d "$sddm_theme_dir" ] && [ -f "$sddm_palette" ]; then
  if [ -w "$sddm_theme_dir" ]; then
    if install -m644 "$sddm_palette" "$sddm_theme_dir/palette.js" 2>/dev/null; then
      record_target sddm optional success installed
    else
      record_target sddm optional failure install-failed
    fi
  elif command -v sudo >/dev/null 2>&1; then
    if sudo -n install -m644 "$sddm_palette" "$sddm_theme_dir/palette.js" 2>/dev/null; then
      record_target sddm optional success installed
    else
      record_target sddm optional skipped not-writable
    fi
  else
    record_target sddm optional skipped not-writable
  fi
else
  record_target sddm optional skipped unavailable
fi

# Appearance: native vector hyprcursor + accent-synced icon theme.
cursor_env="$cache_dir/theme-cursor.env"
if [ -f "$cursor_env" ]; then
  # shellcheck disable=SC1090
  . "$cursor_env"
fi
icon_theme="${NOX_ICON_THEME:-Papirus-Dark}"
cursor_theme="${NOX_XCURSOR_THEME:-Adwaita}"
hyprcursor_theme="${NOX_HYPRCURSOR_THEME:-Adwaita}"
cursor_size="${NOX_CURSOR_SIZE:-24}"
color_scheme="${NOX_COLOR_SCHEME:-prefer-dark}"

if command -v gsettings >/dev/null 2>&1; then
  gsettings_ok=1
  gsettings set org.gnome.desktop.interface icon-theme "$icon_theme" >/dev/null 2>&1 || gsettings_ok=0
  gsettings set org.gnome.desktop.interface cursor-theme "$cursor_theme" >/dev/null 2>&1 || gsettings_ok=0
  gsettings set org.gnome.desktop.interface cursor-size "$cursor_size" >/dev/null 2>&1 || gsettings_ok=0
  gsettings set org.gnome.desktop.interface color-scheme "$color_scheme" >/dev/null 2>&1 || gsettings_ok=0
  if [ "$gsettings_ok" -eq 1 ]; then
    record_target gsettings optional success applied
  else
    record_target gsettings optional failure apply-failed
  fi
else
  record_target gsettings optional skipped unavailable
fi

if [ -n "${NOX_PAPIRUS_FOLDER_COLOR:-}" ]; then
  if command -v papirus-folders >/dev/null 2>&1; then
    if papirus-folders -C "$NOX_PAPIRUS_FOLDER_COLOR" -t "$icon_theme" >/dev/null 2>&1; then
      record_target papirus optional success applied
    else
      record_target papirus optional failure apply-failed
    fi
  else
    record_target papirus optional skipped unavailable
  fi
else
  record_target papirus optional skipped not-configured
fi

# Live Hyprland decorations: gradient border, gradient window glow, shadow tint.
if command -v hyprctl >/dev/null 2>&1 && [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
  a1="${THEME_ACCENT:-#d6a083}"
  a2="${THEME_ACCENT2:-#9db9a6}"
  inactive="${THEME_OUTLINE_SUBTLE:-#4a3d49}"
  shadow="${THEME_SURF_CANVAS:-#151218}"
  a1="${a1#\#}"
  a2="${a2#\#}"
  inactive="${inactive#\#}"
  shadow="${shadow#\#}"
  hypr_live_ok=1
  hyprctl setcursor "$hyprcursor_theme" "$cursor_size" >/dev/null 2>&1 || hypr_live_ok=0
  hyprctl keyword general:col.active_border "rgba(${a1}ff) rgba(${a2}ff) 45deg" >/dev/null 2>&1 || hypr_live_ok=0
  hyprctl keyword general:col.inactive_border "rgba(${inactive}cc)" >/dev/null 2>&1 || hypr_live_ok=0
  hyprctl keyword decoration:shadow:color "rgba(${shadow}99)" >/dev/null 2>&1 || hypr_live_ok=0
  hyprctl keyword decoration:glow:enabled true >/dev/null 2>&1 || hypr_live_ok=0
  hyprctl keyword decoration:glow:range 16 >/dev/null 2>&1 || hypr_live_ok=0
  hyprctl keyword decoration:glow:render_power 2 >/dev/null 2>&1 || hypr_live_ok=0
  hyprctl keyword decoration:glow:color "rgba(${a1}ff) rgba(${a2}ff) 45deg" >/dev/null 2>&1 || hypr_live_ok=0
  hyprctl keyword decoration:glow:color_inactive "rgba(${inactive}80)" >/dev/null 2>&1 || hypr_live_ok=0
  if [ "$hypr_live_ok" -eq 1 ]; then
    record_target hyprland-live optional success applied
  else
    record_target hyprland-live optional failure apply-failed
  fi
else
  record_target hyprland-live optional skipped not-running
fi

kitty_live_rc=0
kitty_remote_all set-colors -a "$kitty_colors" || kitty_live_rc=$?
case "$kitty_live_rc" in
  0) record_target kitty-live optional success applied ;;
  2) record_target kitty-live optional skipped not-running ;;
  *) record_target kitty-live optional failure apply-failed ;;
esac

if command -v tmux >/dev/null 2>&1 && tmux info >/dev/null 2>&1; then
  if tmux source-file "$tmux_colors" >/dev/null 2>&1; then
    record_target tmux-live optional success applied
  else
    record_target tmux-live optional failure apply-failed
  fi
else
  record_target tmux-live optional skipped not-running
fi

# Live Neovim reload: running instances trap SIGUSR1 and re-read theme-nvim.lua.
if command -v pgrep >/dev/null 2>&1; then
  nvim_pids="$(pgrep -x nvim 2>/dev/null || true)"
  if [ -n "$nvim_pids" ]; then
    nvim_live_ok=1
    for pid in $nvim_pids; do
      kill -USR1 "$pid" 2>/dev/null || nvim_live_ok=0
    done
    if [ "$nvim_live_ok" -eq 1 ]; then
      record_target nvim-live optional success applied
    else
      record_target nvim-live optional failure apply-failed
    fi
  else
    record_target nvim-live optional skipped not-running
  fi
else
  record_target nvim-live optional skipped unavailable
fi
