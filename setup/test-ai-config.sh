#!/usr/bin/env bash
# Validate the canonical AI configuration: OpenCode, OMP, pi, llama-router
# lane parity, the AI truth table, and the flat skills catalog.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
opencode="$root/configs/opencode/opencode.local-llamacpp.json"

if [[ ! -s "$root/ai/README.md" ]]; then
  printf 'missing AI truth table: ai/README.md\n' >&2
  exit 1
fi

# OpenCode: model refs, agent routing, V1/V2 boundaries, instructions, skills.
if ! jq -e '
  def model_ref: type == "string" and test("^[^/]+/.+$");
  def allowed_agent: ["description", "mode", "model", "fallback_models", "variant", "steps", "color", "permission", "prompt", "disable", "npm", "options", "tool_call", "modalities"];
  def allowed_provider: ["name", "npm", "options", "models", "env", "api", "baseURL"];
  def allowed_model: ["name", "tool_call", "modalities", "limit", "options", "reasoning"];
  def allowed_command: ["description", "template", "agent"];
  def allowed_server: ["type", "command", "environment", "timeout", "url", "headers", "enabled"];
  . as $config
  | (.model | model_ref)
    and (.small_model | model_ref)
    and (.instructions | type == "array" and length == 2
      and (.[0] | endswith("ai/system/GLOBAL.md"))
      and (.[1] | endswith("ai/system/VERIFICATION.md")))
    and (.skills | type == "array" and index("~/.config/opencode/skills") != null)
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
    and ([.agent[] | keys_unsorted[] | . as $k | select((allowed_agent | index($k)) == null)] | length == 0)
    and ([.provider[] | keys_unsorted[] | . as $k | select((allowed_provider | index($k)) == null)] | length == 0)
    and ([.provider[].models[] | keys_unsorted[] | . as $k | select((allowed_model | index($k)) == null)] | length == 0)
    and ([.commands[] | keys_unsorted[] | . as $k | select((allowed_command | index($k)) == null)] | length == 0)
    and (.mcp | keys == ["servers"])
    and (.mcp.servers | type == "object" and length > 0)
    and ([.mcp.servers[] | keys_unsorted[] | . as $k | select((allowed_server | index($k)) == null)] | length == 0)
    and ([.mcp.servers[] | select(has("timeout")) | .timeout
      | ((keys | sort) == ["catalog", "execution"])
        and (.catalog | type == "number")
        and (.execution | type == "number")]
      | all)
' "$opencode" >/dev/null; then
  printf 'OpenCode config check failed: model refs, agent routing, V1/V2 shape, instructions, or skills\n' >&2
  exit 1
fi

# Config paths intentionally use a literal ~ prefix.
# shellcheck disable=SC2088
while IFS= read -r instruction; do
  case "$instruction" in
    '~/.config/dotfiles/repo/'*) instruction="$root/${instruction#'~/.config/dotfiles/repo/'}" ;;
    '~/'*) instruction="$HOME/${instruction#'~/'}" ;;
  esac
  if [[ ! -f "$instruction" ]]; then
    printf 'missing OpenCode instruction file: %s\n' "$instruction" >&2
    exit 1
  fi
done < <(jq -r '.instructions[]' "$opencode")

python3 - "$root" <<'PY'
import json
import os
import re
import sys
from pathlib import Path

import yaml

root = Path(sys.argv[1])
errors = []


def fail(message):
    errors.append(message)


def load_yaml(rel):
    path = root / rel
    try:
        return yaml.safe_load(path.read_text(encoding="utf-8")), path.read_text(encoding="utf-8")
    except (OSError, yaml.YAMLError) as exc:
        fail(f"{rel}: {exc}")
        return {}, ""


def load_json(rel):
    path = root / rel
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        fail(f"{rel}: {exc}")
        return {}


# --- OpenCode / OMP / pi / llama-router lane parity -----------------------
opencode = load_json("configs/opencode/opencode.local-llamacpp.json")
opencode_raw = (root / "configs/opencode/opencode.local-llamacpp.json").read_text(encoding="utf-8")
omp_cfg, omp_cfg_raw = load_yaml("configs/omp/config.yml")
omp_models, omp_models_raw = load_yaml("configs/omp/models.yml")
omp_mcp = load_json("configs/omp/mcp.json")
pi_models = load_json("configs/pi/models.json")

model_ref_re = re.compile(r"^([^/\s]+)/(.+)$")


def check_ref(ref, label):
    match = model_ref_re.match(ref) if isinstance(ref, str) else None
    if not match:
        fail(f"{label}: invalid model reference {ref!r}")
        return None
    return match.group(1), match.group(2)


if not isinstance(omp_cfg, dict):
    fail("configs/omp/config.yml: expected a mapping")
    omp_cfg = {}
roles = omp_cfg.get("modelRoles")
if not isinstance(roles, dict) or not roles:
    fail("configs/omp/config.yml: missing modelRoles mapping")
    roles = {}
retry = omp_cfg.get("retry")
chains = retry.get("fallbackChains") if isinstance(retry, dict) else None
if not isinstance(chains, dict) or not chains:
    fail("configs/omp/config.yml: missing retry.fallbackChains mapping")
    chains = {}

for role, ref in roles.items():
    check_ref(ref, f"configs/omp/config.yml modelRoles.{role}")
missing_chains = sorted(set(roles) - set(chains))
if missing_chains:
    fail(f"configs/omp/config.yml: roles without fallbackChains: {', '.join(missing_chains)}")

omp_providers = omp_models.get("providers") if isinstance(omp_models, dict) else None
if not isinstance(omp_providers, dict) or not omp_providers:
    fail("configs/omp/models.yml: missing providers mapping")
    omp_providers = {}
else:
    for provider_name, provider in omp_providers.items():
        if not isinstance(provider, dict) or not isinstance(provider.get("models"), list) or not provider["models"]:
            fail(f"configs/omp/models.yml provider {provider_name}: missing models list")
            continue
        seen = set()
        for model in provider["models"]:
            if not isinstance(model, dict) or not isinstance(model.get("id"), str):
                fail(f"configs/omp/models.yml provider {provider_name}: model without string id")
                continue
            model_id = model["id"]
            if model_id in seen:
                fail(f"configs/omp/models.yml provider {provider_name}: duplicate model id {model_id}")
            seen.add(model_id)
            if provider_name == "llama-cpp":
                for key in ("contextWindow", "maxTokens"):
                    if not isinstance(model.get(key), int) or model[key] <= 0:
                        fail(f"configs/omp/models.yml llama-cpp/{model_id}: invalid {key}")
                if "text" not in (model.get("input") or []):
                    fail(f"configs/omp/models.yml llama-cpp/{model_id}: missing text input")

llama_provider = omp_providers.get("llama-cpp", {})
if not isinstance(llama_provider, dict) or llama_provider.get("baseUrl") != "http://127.0.0.1:8080":
    fail("configs/omp/models.yml llama-cpp: baseUrl must be http://127.0.0.1:8080")

chain_refs = []
for chain_name, refs in chains.items():
    if not isinstance(refs, list) or not refs:
        fail(f"configs/omp/config.yml fallbackChains.{chain_name}: expected non-empty list")
        continue
    for ref in refs:
        parsed = check_ref(ref, f"configs/omp/config.yml fallbackChains.{chain_name}")
        if parsed:
            chain_refs.append((f"fallbackChains.{chain_name}", ref, parsed))

for role, ref in roles.items():
    parsed = check_ref(ref, f"configs/omp/config.yml modelRoles.{role}")
    if parsed:
        chain_refs.append((f"modelRoles.{role}", ref, parsed))

for label, ref, (provider_name, rest) in chain_refs:
    provider = omp_providers.get(provider_name)
    if not isinstance(provider, dict):
        continue
    model_id = rest.rsplit(":", 1)[0] if ":" in rest else rest
    ids = {m.get("id") for m in provider.get("models", []) if isinstance(m, dict)}
    if model_id not in ids:
        fail(f"configs/omp/config.yml {label}: {provider_name}/{model_id} is not in models.yml")

if not isinstance(omp_mcp, dict) or not isinstance(omp_mcp.get("mcpServers"), dict) or not omp_mcp["mcpServers"]:
    fail("configs/omp/mcp.json: missing mcpServers mapping")

for rel, text in (
    ("configs/omp/config.yml", omp_cfg_raw),
    ("configs/omp/models.yml", omp_models_raw),
    ("configs/omp/mcp.json", (root / "configs/omp/mcp.json").read_text(encoding="utf-8")),
    ("configs/opencode/opencode.local-llamacpp.json", opencode_raw),
):
    if "minimax" in text.lower():
        fail(f"{rel}: MiniMax entries are not allowed")
    if re.search(r"/home/[A-Za-z0-9_-]+/", text):
        fail(f"{rel}: absolute home path is not allowed")

# pi models
pi_providers = pi_models.get("providers") if isinstance(pi_models, dict) else None
if not isinstance(pi_providers, dict) or not isinstance(pi_providers.get("llama-cpp"), dict):
    fail('configs/pi/models.json: missing providers."llama-cpp"')
    pi_providers = {}
pi_llama = pi_providers.get("llama-cpp", {})
if pi_llama.get("baseUrl") != "http://127.0.0.1:8080/v1":
    fail("configs/pi/models.json llama-cpp: baseUrl must be http://127.0.0.1:8080/v1")
pi_lane_list = pi_llama.get("models")
if not isinstance(pi_lane_list, list) or not pi_lane_list:
    fail("configs/pi/models.json llama-cpp: missing models list")
    pi_lane_list = []
pi_lanes = {}
for model in pi_lane_list:
    if not isinstance(model, dict) or not isinstance(model.get("id"), str):
        fail("configs/pi/models.json llama-cpp: model without string id")
        continue
    model_id = model["id"]
    if model_id in pi_lanes:
        fail(f"configs/pi/models.json llama-cpp: duplicate model id {model_id}")
    for key in ("contextWindow", "maxTokens"):
        if not isinstance(model.get(key), int) or model[key] <= 0:
            fail(f"configs/pi/models.json llama-cpp/{model_id}: invalid {key}")
    if "text" not in (model.get("input") or []):
        fail(f"configs/pi/models.json llama-cpp/{model_id}: missing text input")
    pi_lanes[model_id] = (
        model.get("contextWindow"),
        model.get("maxTokens"),
    )

# OpenCode local provider
oc_providers = opencode.get("provider", {}) if isinstance(opencode, dict) else {}
oc_llama = oc_providers.get("llama-cpp", {}) if isinstance(oc_providers, dict) else {}
oc_models = oc_llama.get("models", {}) if isinstance(oc_llama, dict) else {}
if oc_llama.get("options", {}).get("baseURL") != "http://127.0.0.1:8080/v1":
    fail("OpenCode llama-cpp provider: baseURL must be http://127.0.0.1:8080/v1")
oc_lanes = {}
for model_id, model in oc_models.items():
    limit = model.get("limit", {}) if isinstance(model, dict) else {}
    oc_lanes[model_id] = (limit.get("context"), limit.get("output"))

# llama-router template lanes
template = root / "system/llama-router/models.ini.template"
router_lanes = {}
try:
    for raw_line in template.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "|" not in line:
            continue
        parts = [part.strip() for part in line.split("|")]
        if len(parts) >= 3 and re.fullmatch(r"[A-Za-z0-9._-]+", parts[0]) and parts[2].isdigit():
            router_lanes[parts[0]] = int(parts[2])
except OSError as exc:
    fail(f"system/llama-router/models.ini.template: {exc}")

if set(pi_lanes) != set(oc_lanes):
    fail("llama lanes differ between configs/pi/models.json and OpenCode provider")
if set(pi_lanes) != set(router_lanes):
    fail("llama lanes differ between configs/pi/models.json and llama-router template")
if pi_lanes != oc_lanes:
    fail("llama lane context/output ceilings differ between pi and OpenCode")
for model_id, (ctx, _) in pi_lanes.items():
    if router_lanes.get(model_id) != ctx:
        fail(f"llama lane {model_id}: pi context {ctx} != router {router_lanes.get(model_id)}")

omp_lanes = {}
for model in omp_providers.get("llama-cpp", {}).get("models", []) if isinstance(omp_providers.get("llama-cpp"), dict) else []:
    if isinstance(model, dict) and isinstance(model.get("id"), str):
        omp_lanes[model["id"]] = (model.get("contextWindow"), model.get("maxTokens"))
if omp_lanes != pi_lanes:
    fail("llama lane ceilings differ between configs/omp/models.yml and configs/pi/models.json")

# --- Instruction/spec retirement -----------------------------------------
instructions_dir = root / "configs/opencode/instructions"
worker_contract = instructions_dir / "worker_contract.md"
if not worker_contract.is_file():
    fail("missing configs/opencode/instructions/worker_contract.md")
if "worker_contract.md" not in opencode_raw:
    fail("OpenCode config does not reference worker_contract.md")
if instructions_dir.is_dir():
    for entry in sorted(instructions_dir.iterdir()):
        if entry.is_file() and entry.name not in opencode_raw:
            fail(f"orphaned OpenCode instruction: configs/opencode/instructions/{entry.name}")

for rel in ("configs/claude/skills", "configs/opencode/skills", ".opencode/opencode.json"):
    if (root / rel).exists() or (root / rel).is_symlink():
        fail(f"retired AI location still present: {rel}")
for spec in sorted((root / "configs/opencode").glob("*_SPEC.md")):
    fail(f"orphaned OpenCode spec still present: configs/opencode/{spec.name}")

# --- Canonical skills catalog --------------------------------------------
catalog = root / "ai/skills"
entries = []
if not catalog.is_dir():
    fail("missing canonical skills catalog: ai/skills")
else:
    for entry in sorted(catalog.iterdir()):
        if entry.is_symlink():
            fail(f"ai/skills/{entry.name}: symlinks are not allowed in the catalog")
            continue
        if not entry.is_dir():
            fail(f"ai/skills/{entry.name}: unexpected loose file (want ai/skills/<name>/SKILL.md)")
            continue
        entries.append(entry)
        skill_file = entry / "SKILL.md"
        if not skill_file.is_file() or skill_file.stat().st_size == 0:
            fail(f"ai/skills/{entry.name}: missing or empty SKILL.md")
            continue
        text = skill_file.read_text(encoding="utf-8")
        match = re.match(r"^---\r?\n(.*?)\r?\n---\r?\n", text, re.S)
        if not match:
            fail(f"ai/skills/{entry.name}/SKILL.md: missing YAML frontmatter")
            continue
        try:
            meta = yaml.safe_load(match.group(1))
        except yaml.YAMLError as exc:
            fail(f"ai/skills/{entry.name}/SKILL.md: invalid frontmatter: {exc}")
            continue
        if not isinstance(meta, dict):
            fail(f"ai/skills/{entry.name}/SKILL.md: frontmatter must be a mapping")
            continue
        if meta.get("name") != entry.name:
            fail(f"ai/skills/{entry.name}: frontmatter name {meta.get('name')!r} != directory")
        description = meta.get("description")
        if not isinstance(description, str) or not description.strip():
            fail(f"ai/skills/{entry.name}: missing non-empty description")
        for dirpath, dirnames, filenames in os.walk(entry, followlinks=False):
            for item in dirnames + filenames:
                item_path = Path(dirpath) / item
                if item_path.is_symlink():
                    fail(f"ai/skills/{entry.name}: symlink not allowed ({item_path.relative_to(catalog)})")
                elif item_path.is_file() and re.search(
                    rb"/home/[A-Za-z0-9_-]+/", item_path.read_bytes()
                ):
                    fail(f"ai/skills/{entry.name}: absolute home path in {item_path.relative_to(catalog)}")

required = {
    "android-release",
    "code-review",
    "expo-data-fetching",
    "expo-dev-client",
    "expo-native-ui",
    "expo-overview",
    "expo-router",
    "expo-upgrade",
    "express-mikroorm-api",
    "find-skills",
    "git-commit-fixer",
    "hyprland-debug",
    "noxcrm-architecture",
    "omp-offload",
    "postgres-query-debug",
    "react-native-debug",
}
present = {entry.name for entry in entries}
missing = sorted(required - present)
if missing:
    fail(f"ai/skills: missing required skills: {', '.join(missing)}")
if not entries:
    fail("ai/skills: catalog is empty")

if errors:
    for error in errors:
        print(f"test-ai-config: {error}", file=sys.stderr)
    sys.exit(1)
print(f"AI config checks passed ({len(entries)} canonical skills)")
PY

node --test "$root/configs/opencode/plugins/__tests__/quota-command-filter.test.mjs" >/dev/null
