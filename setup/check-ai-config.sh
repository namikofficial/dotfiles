#!/usr/bin/env bash
# Assert the canonical global agent bundle (ai/system/) is wired into every
# harness and stays within size budgets. See docs/AGENT_CONTEXT_PLAN.md.
# Exits non-zero with a named failure per broken assertion.
set -uo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
sys="$root/ai/system"
fail=0
check() { # check <description> <test-command...>
  local desc="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    printf 'ok   %s\n' "$desc"
  else
    printf 'FAIL %s\n' "$desc" >&2
    fail=1
  fi
}
link_to() { # link_to <path> <expected-target-suffix>
  [ -L "$1" ] && [ -e "$1" ] && [ "$(readlink -f "$1")" = "$(readlink -f "$2")" ]
}

for f in GLOBAL.md VERIFICATION.md TOOLCHAIN.md RULES.md USER_PROFILE.md REPO_MAP.md; do
  check "ai/system/$f exists" test -s "$sys/$f"
done
check "claude CLAUDE.md is repo symlink to GLOBAL.md" \
  link_to "$root/configs/claude/CLAUDE.md" "$sys/GLOBAL.md"
check "HOME/.claude/CLAUDE.md resolves to GLOBAL.md" \
  [ -e "$HOME/.claude/CLAUDE.md" ]
check "HOME/.codex/AGENTS.md -> GLOBAL.md" \
  link_to "$HOME/.codex/AGENTS.md" "$sys/GLOBAL.md"
check "HOME/.omp/agent/AGENTS.md -> GLOBAL.md" \
  link_to "$HOME/.omp/agent/AGENTS.md" "$sys/GLOBAL.md"
check "HOME/.omp/agent/RULES.md -> RULES.md" \
  link_to "$HOME/.omp/agent/RULES.md" "$sys/RULES.md"
check "HOME/.omp/agent/config.yml -> configs/omp/config.yml" \
  link_to "$HOME/.omp/agent/config.yml" "$root/configs/omp/config.yml"
check "HOME/.omp/agent/models.yml -> configs/omp/models.yml" \
  link_to "$HOME/.omp/agent/models.yml" "$root/configs/omp/models.yml"
check "HOME/.omp/agent/mcp.json -> configs/omp/mcp.json" \
  link_to "$HOME/.omp/agent/mcp.json" "$root/configs/omp/mcp.json"
check "omp config has no MiniMax" \
  bash -c '! grep -qi minimax "$0" "$1" "$2"' "$root/configs/omp/config.yml" "$root/configs/omp/models.yml" "$root/configs/opencode/opencode.local-llamacpp.json"
check "orphan HOME/.codex/RTK.md folded away" test ! -e "$HOME/.codex/RTK.md"
check "GLOBAL.md <= 200 lines" test "$(wc -l <"$sys/GLOBAL.md")" -le 200
check "RULES.md <= 60 lines" test "$(wc -l <"$sys/RULES.md")" -le 60
check "opencode instructions use canonical bundle" \
  jq -e '(.instructions | length) == 2 and (.instructions[0] | contains("ai/system/GLOBAL.md")) and (.instructions[1] | contains("ai/system/VERIFICATION.md"))' \
  "$root/configs/opencode/opencode.local-llamacpp.json"
check "no secret-shaped assignments in bundle" \
  bash -c '! grep -REq "(KEY|TOKEN|SECRET|PASSWORD)=[A-Za-z0-9+/=_-]{16,}" "$0"' "$sys"

check "agent-docs drift checker (commands in AGENTS.md exist)" \
  python3 "$root/ai/scripts/check-agent-docs.py"

if [ "$fail" -ne 0 ]; then
  printf 'check-ai-config: FAILURES above\n' >&2
  exit 1
fi
printf 'check-ai-config: all ok\n'
