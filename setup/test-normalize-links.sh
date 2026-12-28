#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
mkdir -p "$tmp_dir/home/.config/opencode" "$tmp_dir/legacy-skills"

# Seed the retired single-symlink skills layout; normalization must replace it
# with the flat ai/skills catalog links owned by setup/sync-skills.sh.
ln -s "$tmp_dir/legacy-skills" "$tmp_dir/home/.config/opencode/skills"

HOME="$tmp_dir/home" bash "$repo_dir/setup/normalize-links.sh" >/dev/null 2>&1

[[ "$(readlink -f "$tmp_dir/home/.config/dotfiles/repo")" == "$repo_dir" ]]
[[ "$(readlink -f "$tmp_dir/home/.config/opencode/opencode.json")" == "$repo_dir/configs/opencode/opencode.local-llamacpp.json" ]]
[[ "$(readlink -f "$tmp_dir/home/.config/opencode/plugins/tmux-tools")" == "$repo_dir/configs/opencode/plugins/tmux-tools" ]]
[[ "$(readlink -f "$tmp_dir/home/.config/opencode/plugins/safety-guards")" == "$repo_dir/configs/opencode/plugins/safety-guards" ]]
[[ -d "$tmp_dir/home/.config/opencode/skills" && ! -L "$tmp_dir/home/.config/opencode/skills" ]]
for skill in android-release expo-overview omp-offload; do
  for skill_root in \
    .agents/skills \
    .config/opencode/skills \
    .claude/skills \
    .omp/agent/skills; do
    link="$tmp_dir/home/$skill_root/$skill"
    [[ -L "$link" ]]
    [[ "$(readlink -f "$link")" == "$repo_dir/ai/skills/$skill" ]]
  done
done
[[ ! -e "$repo_dir/configs/opencode/skills" ]]
[[ ! -e "$tmp_dir/home/.local/bin/noxctl" ]]

echo "link ownership normalization contract: ok"
