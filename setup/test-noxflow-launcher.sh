#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
mkdir -p "$tmp_dir/bin" "$tmp_dir/home"
cat >"$tmp_dir/bin/quickshell" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$NOXFLOW_DOTFILES_ROOT" "$*" >"$LAUNCH_CAPTURE"
SH
chmod +x "$tmp_dir/bin/quickshell"

HOME="$tmp_dir/home" XDG_CONFIG_HOME="$tmp_dir/home/.config" PATH="$tmp_dir/bin:$PATH" \
  LAUNCH_CAPTURE="$tmp_dir/capture" bash "$repo_dir/setup/noxflow-shell-launcher.sh"

[[ "$(sed -n '1p' "$tmp_dir/capture")" == "$repo_dir" ]]
[[ "$(sed -n '2p' "$tmp_dir/capture")" == "--no-duplicate --path $tmp_dir/home/.config/noxflow/shell" ]]
echo "NoxFlow launcher environment contract: ok"
