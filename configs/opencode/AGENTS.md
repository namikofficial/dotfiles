# OpenCode configuration guidance

`opencode.local-llamacpp.json` is canonical and is linked to
`~/.config/opencode/opencode.json`. OpenCode 2.0.16 normalizes this file
internally; the file is deliberately mixed, and each nested block is
internally consistent. `mcp.servers`, `permissions`, `instructions`, `skills`,
`commands`, `compaction`, and `share` use native V2 shapes, while `agent` and
`provider` stay entirely in V1 (`prompt`, `permission`, `disable`, `variant`,
`npm`, `options`, `tool_call`, `modalities`). OpenCode does not infer formats
recursively inside individual agents, providers, commands, or models, so never
mix V2 members into one of those entries. A V2 `timeout` object inside the old
V1 `mcp.<name>` layout is rejected as malformed and silently drops the whole
server — that is why the block moved to `mcp.servers`. Use the redacted
path-only config check below for source loading and the filtered resolved-agent
check below for roles and permission order; raw config debug output can contain
MCP headers.

Keep the harness direct:

- Build and plan use the configured primary model. Named workers provide
  opt-in model choices, named by function (`explorer`, `scout`, `worker`,
  `worker-long`, `worker-wide`, `worker-local`), never by model.
  `worker-vision` is the opt-in paid vision lane.
- build has all configured tools; build, plan, and workers see all installed
  skills;
- depth one; workers cannot launch children;
- `ai/system/GLOBAL.md` and `ai/system/VERIFICATION.md` are the global
  instructions referenced by `instructions`; `worker_contract.md` is read by
  each explorer and worker on spawn and is never added to `instructions`;
- `tmux-tools` uses the system `nox` socket and shares the `nox` session;
  killing that shared session is refused;
- MCP integrations are Nox Browser Bridge and Maestro.
- Native Expo tasks can use the six official Expo skills in the canonical
  `ai/skills/` catalog linked by `setup/sync-skills.sh`.


Prompts are task contracts, not personality prose. A worker needs a goal,
paths, required behavior, non-goals, one validation command, and a short return
schema. The primary `build` agent can spawn a named explorer or worker without
leaving the session; use one only when its model/cost tradeoff is intentional.

Validate changes with:

```sh
 jq empty configs/opencode/opencode.local-llamacpp.json
 ./setup/test-ai-config.sh
 ./setup/sync-skills.sh --check
 opencode debug config | jq -r '.[].path'
opencode debug config | jq -r '.[0].info.agents | keys[]'
opencode debug config | jq '.[0].info.mcp.servers | map_values(.timeout)'
git diff --check
```

`opencode debug config` is served by the running background service and kept
returning pre-change values after edits to the linked config file, so verify
resolved settings after `opencode service restart` rather than trusting a
stale response. Do not use `PATCH /api/experimental/config` to force a reload:
it writes to the highest-precedence global document, which is this file through
its symlink.

Do not commit, push, or alter credentials. Authentication remains user-owned;
sensitive-path read denies remain in force even though build has all tools.
