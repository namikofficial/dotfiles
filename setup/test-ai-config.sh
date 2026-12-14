#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
opencode="$root/configs/opencode/opencode.local-llamacpp.json"

if ! jq -e '
  def model_ref: type == "string" and test("^[^/]+/.+$");
  . as $config
  | (.model | model_ref)
    and (.small_model | model_ref)
    and ([.agent[] | select(.disable != true) | .model] | all(model_ref))
    and ([.model, .small_model, (.agent[] | .model // empty)]
      | all(
          split("/") as $ref
          | if $config.provider[$ref[0]] then
              ($config.provider[$ref[0]].models | has($ref[1:] | join("/")))
            else true end
        ))
    and (.agent.build.permission.subagent | to_entries
      | all(.[] | select(.value == "allow"); $config.agent[.key].mode == "subagent"))
    and ([.agent[] | select(.mode == "subagent")] | all(.permission.subagent == "deny"))
    and ([.commands[] | select(has("agent"))] | all($config.agent[.agent] != null))
    and (.instructions | type == "array" and length > 0)
' "$opencode" >/dev/null; then
  echo "invalid OpenCode model reference, agent routing, command owner, or instruction list" >&2
  exit 1
fi

while IFS= read -r instruction; do
  case "$instruction" in
    '~/.config/dotfiles/repo/'*) instruction="$root/${instruction#'~/.config/dotfiles/repo/'}" ;;
    '~/'*) instruction="$HOME/${instruction#'~/'}" ;;
  esac
  if [ ! -f "$instruction" ]; then
    printf 'missing OpenCode instruction file: %s\n' "$instruction" >&2
    exit 1
  fi
done < <(jq -r '.instructions[]' "$opencode")

node --test "$root/configs/opencode/plugins/__tests__/quota-command-filter.test.mjs" >/dev/null
printf 'OpenCode configuration checks passed\n'
