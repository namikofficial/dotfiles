#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
mkdir -p "$tmp_dir/home"

HOME="$tmp_dir/home" bash "$repo_dir/setup/normalize-links.sh" >/dev/null 2>&1

[[ "$(readlink -f "$tmp_dir/home/.config/dotfiles/repo")" == "$repo_dir" ]]
[[ "$(readlink -f "$tmp_dir/home/.config/opencode/opencode.json")" == "$repo_dir/configs/opencode/opencode.local-llamacpp.json" ]]
[[ "$(readlink -f "$tmp_dir/home/.config/opencode/plugins/tmux-tools")" == "$repo_dir/configs/opencode/plugins/tmux-tools" ]]
[[ "$(readlink -f "$tmp_dir/home/.config/opencode/plugins/safety-guards")" == "$repo_dir/configs/opencode/plugins/safety-guards" ]]
[[ "$(readlink -f "$tmp_dir/home/.config/opencode/skills")" == "$repo_dir/configs/opencode/skills" ]]
[[ ! -e "$tmp_dir/home/.local/bin/noxctl" ]]

echo "link ownership normalization contract: ok"
