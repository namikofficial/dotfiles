#!/usr/bin/env bash
# Configure Arch Linux scx_lavd (sched-ext) through scx_loader.
#
# The kernel must expose sched_ext (/sys/kernel/sched_ext). Packages are only
# installed when missing and the loader configuration is only rewritten when it
# differs, so running this script twice is a no-op. --check is read-only and
# --dry-run prints every action without touching the system.
#
# Usage: setup/install-scx-lavd.sh [--check | --dry-run]
set -euo pipefail

SYSFS_DIR="/sys/kernel/sched_ext"
CONFIG_DIR="/etc/scx_loader"
CONFIG_FILE="$CONFIG_DIR/config.toml"
SERVICE="scx_loader.service"
PACKAGES=(scx-scheds scx-tools)

mode="install"
while (($#)); do
  case "$1" in
    --check) mode="check" ;;
    --dry-run) mode="dry-run" ;;
    -h | --help)
      cat <<'USAGE'
Usage: setup/install-scx-lavd.sh [--check | --dry-run]

  --check    Verify kernel sched_ext support, packages, config and service.
  --dry-run  Print the pacman/config/systemd actions without applying them.
USAGE
      exit 0
      ;;
    *)
      printf 'Unknown option: %s\n' "$1" >&2
      exit 2
      ;;
  esac
  shift
done

say() {
  printf 'scx-lavd: %s\n' "$*"
}

fail() {
  printf 'scx-lavd: %s\n' "$*" >&2
  exit 1
}

kernel_supported() {
  [[ -d "$SYSFS_DIR" ]]
}

kernel_state() {
  if [[ -r "$SYSFS_DIR/state" ]]; then
    cat "$SYSFS_DIR/state"
  else
    printf 'unknown'
  fi
}

package_installed() {
  command -v pacman >/dev/null 2>&1 && pacman -Qq "$1" >/dev/null 2>&1
}

missing_packages() {
  local pkg
  for pkg in "${PACKAGES[@]}"; do
    if ! package_installed "$pkg"; then
      printf '%s\n' "$pkg"
    fi
  done
}

desired_config() {
  cat <<'CONFIG'
# Managed by dotfiles setup/install-scx-lavd.sh
default_sched = "scx_lavd"
default_mode = "Auto"

[scheds.scx_lavd]
auto_mode = ["--autopilot"]
gaming_mode = ["--performance"]
lowlatency_mode = ["--performance"]
powersave_mode = ["--powersave"]
server_mode = ["--performance"]
CONFIG
}

config_matches() {
  [[ -f "$CONFIG_FILE" ]] && cmp -s <(desired_config) "$CONFIG_FILE"
}

config_has_lavd() {
  [[ -f "$CONFIG_FILE" ]] && grep -Eq '^[[:space:]]*default_sched[[:space:]]*=[[:space:]]*"scx_lavd"' "$CONFIG_FILE"
}

systemd_available() {
  command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]
}

service_enabled() {
  systemd_available && systemctl is-enabled --quiet "$SERVICE" 2>/dev/null
}

service_active() {
  systemd_available && systemctl is-active --quiet "$SERVICE" 2>/dev/null
}

active_scheduler() {
  if command -v scxctl >/dev/null 2>&1; then
    local name
    name="$(scxctl get 2>/dev/null | awk -F': *' '/name/{print $2; exit}' || true)"
    if [[ -n "$name" ]]; then
      printf '%s' "$name"
      return 0
    fi
  fi
  if [[ -r "$SYSFS_DIR/root/ops" ]]; then
    cat "$SYSFS_DIR/root/ops"
    return 0
  fi
  return 1
}

run_as_root() {
  if ((EUID == 0)); then
    "$@"
  else
    sudo "$@"
  fi
}

run_check() {
  local failed=0
  local missing
  missing="$(missing_packages | tr '\n' ' ')"

  say "mode: check"
  if kernel_supported; then
    say "kernel sched_ext: supported (state=$(kernel_state))"
  else
    say "kernel sched_ext: MISSING ($SYSFS_DIR not present; needs CONFIG_SCHED_CLASS_EXT)"
    failed=1
  fi

  if [[ -z "$missing" ]]; then
    say "packages: installed (${PACKAGES[*]})"
  else
    say "packages: MISSING ($missing)"
    failed=1
  fi

  if command -v scx_lavd >/dev/null 2>&1; then
    say "scheduler binary: $(command -v scx_lavd)"
  else
    say "scheduler binary: MISSING (scx_lavd)"
    failed=1
  fi

  if config_matches; then
    say "config: $CONFIG_FILE matches scx_lavd"
  elif config_has_lavd; then
    say "config: $CONFIG_FILE sets scx_lavd (custom options preserved)"
  else
    say "config: MISSING or not set to scx_lavd ($CONFIG_FILE)"
    failed=1
  fi

  if systemd_available; then
    if service_enabled; then
      say "service: $SERVICE enabled"
    else
      say "service: $SERVICE NOT enabled"
      failed=1
    fi
    if service_active; then
      say "service: $SERVICE active"
    else
      say "service: $SERVICE NOT active"
      failed=1
    fi
  else
    say "service: systemd is not running in this environment"
  fi

  if active_scheduler >/dev/null 2>&1; then
    say "active scheduler: $(active_scheduler)"
  fi

  return "$failed"
}

if [[ "$mode" == "check" ]]; then
  if run_check; then
    exit 0
  fi
  exit 1
fi

dry_run=0
if [[ "$mode" == "dry-run" ]]; then
  dry_run=1
fi

if ! kernel_supported; then
  fail "kernel does not expose sched_ext ($SYSFS_DIR missing); install a linux kernel with CONFIG_SCHED_CLASS_EXT and reboot"
fi

if ! command -v pacman >/dev/null 2>&1; then
  fail "pacman is required to install ${PACKAGES[*]}"
fi

mapfile -t missing < <(missing_packages)
if ((${#missing[@]} > 0)); then
  for pkg in "${missing[@]}"; do
    if ! pacman -Si "$pkg" >/dev/null 2>&1; then
      fail "package '$pkg' is not available in the configured pacman repositories"
    fi
  done

  if ((dry_run)); then
    say "[dry-run] sudo pacman -S --needed --noconfirm ${missing[*]}"
  else
    if [[ -f /var/lib/pacman/db.lck ]] && pgrep -x pacman >/dev/null 2>&1; then
      fail "pacman is currently running; wait for it to finish"
    fi
    if ((EUID != 0)) && ! command -v sudo >/dev/null 2>&1; then
      fail "sudo is required to install packages (or run as root)"
    fi
    say "installing missing packages: ${missing[*]}"
    run_as_root pacman -S --needed --noconfirm "${missing[@]}"
  fi
else
  say "packages already installed: ${PACKAGES[*]}"
fi

if config_matches; then
  say "configuration already up to date: $CONFIG_FILE"
else
  if ((dry_run)); then
    say "[dry-run] write $CONFIG_FILE with default_sched = \"scx_lavd\""
  else
    if ((EUID != 0)) && ! command -v sudo >/dev/null 2>&1; then
      fail "sudo is required to write $CONFIG_FILE (or run as root)"
    fi
    if [[ -e "$CONFIG_FILE" ]]; then
      backup="$CONFIG_FILE.bak.$(date -u +%Y%m%dT%H%M%SZ)"
      run_as_root cp -a "$CONFIG_FILE" "$backup"
      say "backed up existing configuration to $backup"
    fi
    run_as_root install -d -m 755 "$CONFIG_DIR"
    tmp="$(mktemp)"
    desired_config >"$tmp"
    run_as_root install -m 644 "$tmp" "$CONFIG_FILE"
    rm -f "$tmp"
    say "wrote $CONFIG_FILE"
  fi
fi

if systemd_available; then
  if ((dry_run)); then
    say "[dry-run] sudo systemctl daemon-reload"
    say "[dry-run] sudo systemctl enable --now $SERVICE"
  else
    if ((EUID != 0)) && ! command -v sudo >/dev/null 2>&1; then
      fail "sudo is required to enable $SERVICE (or run as root)"
    fi
    if ((${#missing[@]} > 0)); then
      run_as_root systemctl daemon-reload
    fi
    if service_enabled && service_active; then
      say "$SERVICE already enabled and active"
    else
      run_as_root systemctl enable --now "$SERVICE"
      say "enabled and started $SERVICE"
    fi
  fi
else
  say "systemd is not running; skipped enabling $SERVICE"
fi

if ((dry_run)); then
  say "dry-run complete; nothing was changed"
  exit 0
fi

if service_active; then
  say "scx_lavd active via $SERVICE"
else
  say "warning: $SERVICE is not active; run 'systemctl status $SERVICE' for details"
fi
