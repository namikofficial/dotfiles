#!/usr/bin/env bash
# Regression tests for the installer safety contract.
#
# The installer manages the user's home directory, so the rules it has to
# keep are worth pinning down in a test:
#
#   * a dry run writes nothing at all;
#   * a dry run never aborts on a missing optional step;
#   * a real install records a manifest of everything it touched;
#   * a rollback undoes exactly that manifest;
#   * a path this repository does not own is never deleted, and never
#     deleted recursively.
#
# Every case runs against a throwaway HOME and a throwaway copy of the
# checkout, so the test never touches the real workstation configuration or
# mutates the real repository (setup/normalize-links.sh and
# setup/sync-skills.sh write links under HOME, for example).
set -uo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
real_home="$HOME"
cargo_home="${CARGO_HOME:-$real_home/.cargo}"
rustup_home="${RUSTUP_HOME:-$real_home/.rustup}"

failures=0

tmp_root="$(mktemp -d)"
trap 'rm -rf "$tmp_root"' EXIT

real_status_before="$(git -C "$repo_dir" status --porcelain=v1 2>/dev/null || true)"
real_diff_before="$(git -C "$repo_dir" diff 2>/dev/null | sha256sum | cut -d' ' -f1)"

repo_copy="$tmp_root/repo"
mkdir -p "$repo_copy"
rsync -a --exclude='/.git' --exclude='/target' --exclude='/.opencode' \
  --exclude='/.codegraph' --exclude='/archive-code' \
  "$repo_dir/" "$repo_copy/"
repo_copy="$(cd "$repo_copy" && pwd -P)"
bootstrap="$repo_copy/setup/bootstrap.sh"
rollback="$repo_copy/setup/rollback.sh"

# Seed release binaries so --install-noxflow copies without compiling the
# workspace, and stub cargo so the build step stays offline and instant.
mkdir -p "$tmp_root/bin" "$repo_copy/target/release"
printf '#!/usr/bin/env bash\nexit 0\n' >"$tmp_root/bin/cargo"
chmod +x "$tmp_root/bin/cargo"
for binary in noxd noxctl; do
  printf '#!/usr/bin/env bash\nexit 0\n' >"$repo_copy/target/release/$binary"
  chmod +x "$repo_copy/target/release/$binary"
done

ok() { printf 'ok   %s\n' "$1"; }
fail() {
  printf 'FAIL %s\n' "$1" >&2
  failures=$((failures + 1))
}

assert_eq() {
  local expected="$1" actual="$2" label="$3"
  if [ "$expected" = "$actual" ]; then
    ok "$label"
  else
    fail "$label (expected '$expected', got '$actual')"
  fi
}

assert_true() {
  local label="$1"
  shift
  if "$@"; then
    ok "$label"
  else
    fail "$label"
  fi
}

# The flags that keep the install local, offline and fast.
install_flags=(--no-local-ai --no-zsh-plugins --no-tmux-plugins)

run_bootstrap() {
  local home="$1"
  shift
  HOME="$home" XDG_STATE_HOME="$home/.local/state" \
    CARGO_HOME="$cargo_home" RUSTUP_HOME="$rustup_home" \
    PATH="$tmp_root/bin:$PATH" \
    bash "$bootstrap" "${install_flags[@]}" "$@"
}

printf '== dry run ==\n'

home="$tmp_root/dry"
mkdir -p "$home"
out="$(HOME="$home" XDG_STATE_HOME="$home/.local/state" \
  bash "$bootstrap" --dry-run --no-local-ai 2>&1)"
code=$?
assert_eq 0 "$code" "dry run exits successfully"
assert_eq 0 "$(find "$home" -mindepth 1 | wc -l | tr -d ' ')" \
  "dry run creates nothing under HOME"

home="$tmp_root/dry-default"
mkdir -p "$home"
HOME="$home" XDG_STATE_HOME="$home/.local/state" \
  bash "$bootstrap" --dry-run >/dev/null 2>&1
code=$?
assert_eq 0 "$code" "dry run with the default option set exits successfully"
assert_eq 0 "$(find "$home" -mindepth 1 | wc -l | tr -d ' ')" \
  "dry run with the default option set creates nothing under HOME"

home="$tmp_root/dry-noxflow-only"
mkdir -p "$home"
out="$(HOME="$home" XDG_STATE_HOME="$home/.local/state" \
  bash "$bootstrap" --noxflow-only --dry-run --no-local-ai 2>&1)"
code=$?
assert_eq 0 "$code" "NoxFlow-only dry run exits successfully"
assert_eq 0 "$(find "$home" -mindepth 1 | wc -l | tr -d ' ')" \
  "NoxFlow-only dry run creates nothing under HOME"
if grep -q '.zshrc\|nvim\|opencode' <<<"$out"; then
  fail "NoxFlow-only dry run excludes unrelated workstation links"
else
  ok "NoxFlow-only dry run excludes unrelated workstation links"
fi

printf '== install and manifest ==\n'

home="$tmp_root/install"
mkdir -p "$home"
run_bootstrap "$home" >/dev/null 2>&1
code=$?
assert_eq 0 "$code" "install succeeds"

manifest="$(ls "$home"/.local/state/dotfiles/manifests/manifest-*.tsv 2>/dev/null | head -1)"
if [ -n "$manifest" ]; then
  ok "install writes a manifest"
else
  fail "install writes a manifest"
fi

rows=0
if [ -n "$manifest" ]; then
  rows="$(grep -vc '^#' "$manifest" 2>/dev/null || echo 0)"
fi
if [ "$rows" -gt 0 ]; then
  ok "manifest records actions ($rows)"
else
  fail "manifest records actions"
fi

assert_true "install links the managed files" test -L "$home/.zshrc"
assert_true "install links noxd.service" test -L "$home/.config/systemd/user/noxd.service"
assert_eq "$repo_copy/systemd/user/noxd.service" \
  "$(readlink -f "$home/.config/systemd/user/noxd.service")" \
  "noxd.service points at the repository unit"
assert_true "install links hypr shaders" test -L "$home/.config/hypr/shaders"
assert_eq "$repo_copy/hypr/shaders" \
  "$(readlink -f "$home/.config/hypr/shaders")" \
  "hypr shaders points at the repository shaders"
assert_true "retired rofi config is not linked" test ! -e "$home/.config/rofi"
assert_true "retired wlogout config is not linked" test ! -e "$home/.config/wlogout"

printf '== rollback ==\n'

if [ -n "$manifest" ]; then
  HOME="$home" bash "$rollback" --manifest "$manifest" >/dev/null 2>&1
  code=$?
  assert_eq 0 "$code" "rollback succeeds"

  # Every link the manifest records must be gone. The check is driven by
  # the manifest rather than by a directory scan: ~/.ssh/config is owned by
  # setup/install-ssh-config.sh, which has its own restore path and is not
  # part of the bootstrap manifest.
  remaining=0
  while IFS=$'\t' read -r action target source backup; do
    [ "$action" = "link" ] || continue
    [ -n "$target" ] || continue
    if [ -L "$target" ]; then
      remaining=$((remaining + 1))
      printf '     still linked: %s\n' "$target" >&2
    fi
  done < <(grep -v '^#' "$manifest" 2>/dev/null)
  assert_eq 0 "$remaining" "rollback removes every link recorded in the manifest"
  assert_true "rollback removes the noxd.service link" \
    test ! -e "$home/.config/systemd/user/noxd.service"

  HOME="$home" bash "$rollback" --manifest "$manifest" --dry-run >/dev/null 2>&1
  assert_eq 0 "$?" "rollback dry run succeeds"
fi

printf '== NoxFlow binary install and rollback ==\n'
home="$tmp_root/noxflow-binaries"
mkdir -p "$home"
run_bootstrap "$home" --noxflow-only --install-noxflow >/dev/null 2>&1
code=$?
assert_eq 0 "$code" "scoped NoxFlow install succeeds"
assert_true "noxd is installed executable" test -x "$home/.local/bin/noxd"
assert_true "noxctl is installed executable" test -x "$home/.local/bin/noxctl"
assert_true "NoxFlow launcher is linked" test -L "$home/.local/bin/noxflow-shell"
assert_true "NoxFlow shell is linked" test -L "$home/.config/noxflow/shell"
assert_true "NoxFlow units are linked" test -L "$home/.config/systemd/user/noxflow-shell.service"
assert_true "NoxFlow daemon unit is linked" test -L "$home/.config/systemd/user/noxd.service"
assert_true "scoped install leaves unrelated zsh configuration untouched" test ! -e "$home/.zshrc"
manifest="$(ls "$home"/.local/state/dotfiles/manifests/manifest-*.tsv 2>/dev/null | head -1)"
assert_true "binary copies are recorded in the manifest" grep -q $'^copy\t.*/noxd\t' "$manifest"
if grep -q '.zshrc' "$manifest"; then
  fail "unrelated zsh configuration is absent from the manifest"
else
  ok "unrelated zsh configuration is absent from the manifest"
fi
HOME="$home" bash "$rollback" --manifest "$manifest" >/dev/null 2>&1
code=$?
assert_eq 0 "$code" "NoxFlow binary rollback succeeds"
assert_true "rollback removes installed noxd" test ! -e "$home/.local/bin/noxd"
assert_true "rollback removes installed noxctl" test ! -e "$home/.local/bin/noxctl"
assert_true "rollback removes the linked noxd.service" test ! -e "$home/.config/systemd/user/noxd.service"

printf '== snapshot hook is optional and non-fatal ==\n'

home="$tmp_root/snapshot"
mkdir -p "$home"
marker="$tmp_root/snapshot-ran"
DOTFILES_SNAPSHOT_HOOK="touch '$marker'; exit 7" \
  run_bootstrap "$home" --noxflow-only --snapshot >/dev/null 2>&1
code=$?
assert_eq 0 "$code" "snapshot hook failure does not abort bootstrap"
assert_true "snapshot hook runs when requested" test -f "$marker"

printf '== unmanaged targets are preserved ==\n'

home="$tmp_root/user-file"
mkdir -p "$home"
printf 'user zshrc\n' >"$home/.zshrc"
run_bootstrap "$home" >/dev/null 2>&1
code=$?
assert_eq 0 "$code" "install over a user file succeeds"
backup="$(ls "$home"/.zshrc.bak.* 2>/dev/null | head -1)"
if [ -n "$backup" ] && [ "$(cat "$backup")" = "user zshrc" ]; then
  ok "a user file is moved aside, not deleted"
else
  fail "a user file is moved aside, not deleted"
fi

home="$tmp_root/user-dir"
mkdir -p "$home/.config/nvim/lua"
printf 'mine\n' >"$home/.config/nvim/lua/mine.lua"
run_bootstrap "$home" >/dev/null 2>&1
code=$?
assert_eq 0 "$code" "install over a user directory succeeds"
kept="$(ls -d "$home"/.config/nvim.bak.*/lua/mine.lua 2>/dev/null | head -1)"
if [ -n "$kept" ] && [ "$(cat "$kept")" = "mine" ]; then
  ok "a user directory is moved aside, never deleted recursively"
else
  fail "a user directory is moved aside, never deleted recursively"
fi

home="$tmp_root/user-link"
mkdir -p "$home/real-file"
printf 'data\n' >"$home/real-file/data.txt"
ln -s "$home/real-file" "$home/.zshrc"
run_bootstrap "$home" >/dev/null 2>&1
code=$?
assert_eq 0 "$code" "install over a user symlink succeeds"
if [ -f "$home/real-file/data.txt" ] && [ "$(cat "$home/real-file/data.txt")" = "data" ]; then
  ok "a user symlink is never followed and its target is untouched"
else
  fail "a user symlink is never followed and its target is untouched"
fi

printf '== --no-backup refuses unmanaged targets ==\n'

home="$tmp_root/no-backup"
mkdir -p "$home"
printf 'user zshrc\n' >"$home/.zshrc"
run_bootstrap "$home" --no-backup >/dev/null 2>&1
code=$?
assert_eq 1 "$code" "--no-backup fails on an unmanaged target"
if [ -f "$home/.zshrc" ] && [ "$(cat "$home/.zshrc")" = "user zshrc" ]; then
  ok "--no-backup leaves the unmanaged target untouched"
else
  fail "--no-backup leaves the unmanaged target untouched"
fi

printf '== obsolete override is removable and restorable ==\n'

home="$tmp_root/legacy"
mkdir -p "$home/.config/systemd/user/wayland-wm@hyprland.desktop.service.d"
ln -s "$repo_copy/systemd/user/noxflow-shell.service" \
  "$home/.config/systemd/user/wayland-wm@hyprland.desktop.service.d/10-aq-drm-devices.conf"
run_bootstrap "$home" >/dev/null 2>&1
code=$?
assert_eq 0 "$code" "install with the legacy override present succeeds"
assert_true "the obsolete override is removed" \
  test ! -e "$home/.config/systemd/user/wayland-wm@hyprland.desktop.service.d/10-aq-drm-devices.conf"

manifest="$(ls "$home"/.local/state/dotfiles/manifests/manifest-*.tsv 2>/dev/null | head -1)"
if [ -n "$manifest" ]; then
  HOME="$home" bash "$rollback" --manifest "$manifest" >/dev/null 2>&1
  assert_true "rollback restores the obsolete override" \
    test -L "$home/.config/systemd/user/wayland-wm@hyprland.desktop.service.d/10-aq-drm-devices.conf"
fi

printf '== real checkout is untouched ==\n'

real_status_after="$(git -C "$repo_dir" status --porcelain=v1 2>/dev/null || true)"
real_diff_after="$(git -C "$repo_dir" diff 2>/dev/null | sha256sum | cut -d' ' -f1)"
assert_eq "$real_status_before" "$real_status_after" "real checkout status is unchanged"
assert_eq "$real_diff_before" "$real_diff_after" "real checkout content is unchanged"

printf '\n'
if [ "$failures" -eq 0 ]; then
  printf 'bootstrap safety: ok\n'
  exit 0
fi
printf 'bootstrap safety: %d failure(s)\n' "$failures" >&2
exit 1
