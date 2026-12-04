#!/usr/bin/env bash
set -euo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
profiles="$repo_dir/setup/package-profiles"
declare -A owner=()
while IFS= read -r entry; do
  [[ "$entry" =~ ^[[:space:]]*($|#) ]] && continue
  IFS='|' read -r -a alternatives <<<"$entry"
  for package in "${alternatives[@]}"; do
    if [[ -n "${owner[$package]:-}" ]]; then
      printf 'duplicate package declaration: %s in %s and %s\n' \
        "$package" "${owner[$package]}" "$entry" >&2
      exit 1
    fi
    owner["$package"]="$entry"
  done
done < <(cat "$profiles"/*.txt)

[[ "${owner[tldr]:-}" == tldr ]]
[[ -z "${owner[tealdeer]:-}" && -z "${owner[avizo]:-}" ]]
[[ "${owner["localsend-bin"]:-}" == localsend-bin ]]
[[ -z "${owner["localsend-appimage"]:-}" ]]

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
mkdir -p "$tmp_dir/bin"
cat >"$tmp_dir/bin/pacman" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == -Qqe ]]; then
  printf '%s\n' rofi localsend-bin unlisted-package
else
  exit 2
fi
EOF
chmod +x "$tmp_dir/bin/pacman"
PATH="$tmp_dir/bin:$PATH" output="$(bash "$repo_dir/setup/package-drift.sh")"
! grep -F 'rofi' <<<"$(sed -n '/^== explicitly installed/,${p}' <<<"$output")"
grep -Fq 'unlisted-package' <<<"$(sed -n '/^== explicitly installed/,${p}' <<<"$output")"
! grep -Fq 'rofi-wayland|rofi' <<<"$(sed -n '/^== declared but not installed/,/^== explicitly installed/p' <<<"$output")"

echo "package profile and drift contracts: ok"
