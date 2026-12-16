#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STAMP="$(date +%Y%m%d-%H%M%S)"

backup_if_exists() {
  local p="$1"
  if [[ -e "$p" || -L "$p" ]]; then
    mv "$p" "${p}.bak.${STAMP}"
  fi
}

# force_link <src> <dst> [runtime] — link <dst> to <src>.
#
# A missing source is refused by default: a symlink that points at nothing is
# a broken configuration, and it is harder to notice than a missing file. A
# source that a daemon generates later is linked with the 'runtime' mode,
# where the link is allowed to dangle until the daemon writes the file.
force_link() {
  local src="$1" dst="$2" mode="${3:-strict}"
  if [[ "$mode" != "runtime" && ! -e "$src" && ! -L "$src" ]]; then
    echo "skip $dst: source does not exist: $src" >&2
    return 0
  fi
  mkdir -p "$(dirname "$dst")"
  if [[ -L "$dst" ]]; then
    local resolved_dst resolved_src
    resolved_dst="$(readlink -f "$dst" || true)"
    resolved_src="$(readlink -f "$src" || true)"
    if [[ -n "$resolved_dst" && "$resolved_dst" == "$resolved_src" ]]; then
      echo "already linked $dst -> $src"
      return
    fi
  fi
  backup_if_exists "$dst"
  ln -s "$src" "$dst"
  echo "link $dst -> $src"
}

force_copy() {
  local src="$1" dst="$2"
  mkdir -p "$(dirname "$dst")"
  backup_if_exists "$dst"
  cp -a "$src" "$dst"
  echo "copy $dst <- $src"
}

force_link "$ROOT_DIR/fontconfig/fonts.conf" "$HOME/.config/fontconfig/fonts.conf"
force_link "$ROOT_DIR" "$HOME/.config/dotfiles/repo"
force_link "$ROOT_DIR/configs/opencode/opencode.local-llamacpp.json" "$HOME/.config/opencode/opencode.json"
force_link "$ROOT_DIR/configs/pi/models.json" "$HOME/.pi/agent/models.json"
force_link "$ROOT_DIR/configs/omp/config.yml" "$HOME/.omp/agent/config.yml"
force_link "$ROOT_DIR/configs/omp/models.yml" "$HOME/.omp/agent/models.yml"
force_link "$ROOT_DIR/configs/omp/mcp.json" "$HOME/.omp/agent/mcp.json"
force_link "$ROOT_DIR/configs/opencode/skills" "$HOME/.config/opencode/skills"
force_link "$ROOT_DIR/configs/opencode/plugins/tmux-tools" "$HOME/.config/opencode/plugins/tmux-tools"
force_link "$ROOT_DIR/configs/opencode/plugins/safety-guards" "$HOME/.config/opencode/plugins/safety-guards"

# User-authored skills live in dotfiles (ai/skills/<name>/SKILL.md) and are
# linked into the shared user skill directory + per-harness skill roots.
for skill in android-release react-native-debug postgres-query-debug hyprland-debug; do
  force_link "$ROOT_DIR/ai/skills/$skill" "$HOME/.agents/skills/$skill"
  for skill_root in "$HOME/.claude/skills" "$ROOT_DIR/configs/opencode/skills"; do
    force_link "$HOME/.agents/skills/$skill" "$skill_root/$skill"
  done
done

# Official Expo skills are installed once in the shared user skill directory.
for skill in expo-overview expo-native-ui expo-router expo-data-fetching expo-dev-client expo-upgrade; do
  for skill_root in "$HOME/.claude/skills" "$HOME/.pi/agent/skills" "$HOME/.gemini/skills" "$HOME/.gemini/antigravity/skills" "$ROOT_DIR/configs/opencode/skills"; do
    force_link "$HOME/.agents/skills/$skill" "$skill_root/$skill"
  done
done
force_link "$ROOT_DIR/configs/opencode/cli.json" "$HOME/.config/opencode/cli.json"
force_link "$ROOT_DIR/configs/opencode/plugins/quota-v2" "$HOME/.config/opencode/plugins/quota-v2"
force_link "$ROOT_DIR/configs/opencode/plugins/linux-notify" "$HOME/.config/opencode/plugins/linux-notify"
force_link "$ROOT_DIR/configs/opencode/opencode-quota/quota-toast.json" "$HOME/.config/opencode/opencode-quota/quota-toast.json"

# The managed DRM override was retired. DRM selection belongs to
# uwsm/env-hyprland, which exports AQ_DRM_DEVICES; a drop-in that pins the
# GPU fights it. A link left behind by an earlier run is removed here rather
# than re-created.
obsolete_drm_override="$HOME/.config/systemd/user/wayland-wm@hyprland.desktop.service.d/10-aq-drm-devices.conf"
if [[ -L "$obsolete_drm_override" ]]; then
  rm -f "$obsolete_drm_override"
  echo "removed obsolete $obsolete_drm_override"
fi

echo "Normalization complete."
