#!/usr/bin/env bash
# Regression test for the installed defaults.
#
# The public repository is installed into a user's home directory, so a file
# that hard-codes one account's home path breaks the install for everyone
# else: the symlink resolves, the path inside it does not exist.
#
# The checks are:
#
#   1. No tracked file carries an absolute home path, except the documented
#      exceptions below.
#   2. No tracked symlink targets an absolute path.
#   3. No tracked backup (*.bak.*) or machine-local omp lock
#      (configs/omp/*.lock) artifact is committed.
#   4. No tracked file carries a common literal secret pattern.
#   5. The managed git and ssh settings still resolve after the home path
#      was replaced by '~'. A portable value that the tool does not expand
#      is worse than the hard-coded path it replaced.
set -uo pipefail

repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_dir"

failures=0

ok() { printf 'ok   %s\n' "$1"; }
fail() {
  printf 'FAIL %s\n' "$1" >&2
  failures=$((failures + 1))
}

# Files that are allowed to keep an absolute home path, each with a reason.
#
#   historical records  a transcript of what the machine actually did
exceptions=(
  'docs/archive/'
  'docs/audits/'
  'configs/opencode/agent-lab/results/'
)

# Home directories that are not an account: a test fixture uses '/home/user',
# and the server layout uses '/home/apps' for a container mount.
allowed_segments=(user apps)

printf '== no absolute home path in tracked files ==\n'

matches="$(git grep -nE '/home/[a-zA-Z0-9_-]+/' -- . 2>/dev/null || true)"
remaining=""
while IFS= read -r line; do
  [ -n "$line" ] || continue
  file="${line%%:*}"
  segment="$(grep -oE '/home/[a-zA-Z0-9_-]+' <<<"$line" | head -1 | sed -E 's#^/home/##')"

  skip=0
  for allowed in "${allowed_segments[@]}"; do
    if [ "$segment" = "$allowed" ]; then
      skip=1
      break
    fi
  done
  if [ "$skip" -eq 0 ]; then
    for exception in "${exceptions[@]}"; do
      case "$file" in
        "$exception"*)
          skip=1
          break
          ;;
      esac
    done
  fi
  [ "$skip" -eq 0 ] && remaining="$remaining$line\n"
done <<<"$matches"

if [ -z "$remaining" ]; then
  ok "no tracked file outside the documented exceptions carries a home path"
else
  fail "tracked files still carry an absolute home path"
  printf '%s' "$remaining" | head -20 >&2
fi

printf '== no tracked symlink targets an absolute path ==\n'

bad_symlinks=""
while IFS= read -r path; do
  [ -n "$path" ] || continue
  target="$(git cat-file -p ":$path" 2>/dev/null || true)"
  case "$target" in
    /*) bad_symlinks="${bad_symlinks}${path} -> ${target}"$'\n' ;;
  esac
done < <(git ls-files -s | awk '$1 == 120000 { sub(/^[^\t]*\t/, ""); print }')

if [ -z "$bad_symlinks" ]; then
  ok "no tracked symlink targets an absolute path"
else
  fail "tracked symlinks target an absolute path"
  printf '%s' "$bad_symlinks" | head -20 >&2
fi

printf '== no tracked backup or omp lock artifacts ==\n'

backups="$(git ls-files -- '*.bak.*')"
if [ -z "$backups" ]; then
  ok "no tracked *.bak.* backup file"
else
  fail "tracked *.bak.* backup file(s) present"
  printf '%s\n' "$backups" | head -20 >&2
fi

omp_locks="$(git ls-files -- 'configs/omp/*.lock')"
if [ -z "$omp_locks" ]; then
  ok "no tracked configs/omp/*.lock file"
else
  fail "tracked configs/omp/*.lock file(s) present"
  printf '%s\n' "$omp_locks" | head -20 >&2
fi

printf '== no literal secrets in tracked files ==\n'

secret_patterns=(
  '(^|[^A-Za-z0-9])sk-[A-Za-z0-9_-]{20,}'
  '(^|[^A-Za-z0-9])gh[pousr]_[A-Za-z0-9]{20,}'
  'github_pat_[A-Za-z0-9_]{20,}'
  'xox[baprs]-[A-Za-z0-9-]{10,}'
  'AKIA[0-9A-Z]{16}'
  'AIza[0-9A-Za-z_-]{35}'
  'glpat-[A-Za-z0-9_-]{20,}'
  'AGE-SECRET-KEY-1[A-Z0-9]{20,}'
  "TINYFISH_API_KEY[[:space:]]*=[[:space:]]*['\"]?[A-Za-z0-9_-]{16,}"
  '-----BEGIN ([A-Z]+ )?PRIVATE KEY-----'
)
secret_args=()
for pattern in "${secret_patterns[@]}"; do
  secret_args+=(-e "$pattern")
done
secret_hits="$(git grep -nEI "${secret_args[@]}" -- . 2>/dev/null || true)"

if [ -z "$secret_hits" ]; then
  ok "no tracked file carries a literal secret pattern"
else
  fail "tracked files carry a literal secret pattern"
  printf '%s\n' "$secret_hits" | head -20 >&2
fi

printf '== the managed git settings still resolve ==\n'

gitconf="$repo_dir/git/gitconfig"
read_git_conf() {
  git -c include.path="$gitconf" config --path --get "$1" 2>/dev/null || true
}

hooks_path="$(read_git_conf core.hooksPath)"
signing_key="$(read_git_conf user.signingkey)"
allowed_signers="$(read_git_conf gpg.ssh.allowedSignersFile)"

home_dir="$HOME"

for pair in \
  "core.hooksPath:$hooks_path" \
  "user.signingkey:$signing_key" \
  "gpg.ssh.allowedSignersFile:$allowed_signers"; do
  label="${pair%%:*}"
  value="${pair#*:}"
  if [ -z "$value" ]; then
    fail "$label is set in the managed gitconfig"
  elif [ "${value#"$home_dir"/}" != "$value" ]; then
    ok "$label expands to the current home directory"
  else
    fail "$label expands to the current home directory (got '$value')"
  fi
done

printf '== the managed ssh command stays portable ==\n'

ssh_command="$(git -c include.path="$gitconf" config --get core.sshCommand 2>/dev/null || true)"
if [ -z "$ssh_command" ]; then
  fail "core.sshCommand is set in the managed gitconfig"
elif grep -qE '/home/[a-zA-Z0-9_-]+/' <<<"$ssh_command"; then
  fail "core.sshCommand carries no absolute home path (got '$ssh_command')"
else
  ok "core.sshCommand carries no absolute home path"
fi

# Git runs core.sshCommand through the shell, so a leading '~' in the
# identity path is expanded there. Prove it rather than assume it.
identity="${ssh_command##* }"
expanded="$(sh -c "echo $identity" 2>/dev/null || true)"
if [ -n "$expanded" ] && [ "${expanded#"$home_dir"/}" != "$expanded" ]; then
  ok "the shell expands the identity path git hands to ssh"
else
  fail "the shell expands the identity path git hands to ssh (got '${expanded:-<none>}')"
fi

printf '\n'
if [ "$failures" -eq 0 ]; then
  printf 'installed defaults: ok\n'
  exit 0
fi
printf 'installed defaults: %d failure(s)\n' "$failures" >&2
exit 1
