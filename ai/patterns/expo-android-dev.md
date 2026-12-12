# Pattern: Expo / React Native + Android device loop

Applies to: `noxorigin/noxorigin` (`apps/app`), `noxplay/apps/mobile`,
`trackMe/frontend`. Per-repo AGENTS.md ports/AVDs override this file.

## The loop (in order)

1. **PATH first** (agent shells lack platform-tools):
   `export PATH="$HOME/Android/Sdk/platform-tools:$PATH"`
2. **API + DB up** via the repo's own recipe (e.g. noxorigin
   `just up`, trackMe `just db-up`/`just api` on port 4000).
3. **Metro once**, on the repo's port (default 8081). For monorepo
   apps set `EXPO_NO_METRO_WORKSPACE_ROOT=1` so Metro's root stays in
   `apps/app` (verified: noxorigin justfile `_expo-dev`). Double Metro
   instances are the #1 cause of "changes don't show".
4. **Device mapping:** `adb reverse tcp:<api> tcp:<api>` and
   `adb reverse tcp:8081 tcp:8081` (noxorigin justfile applies the
   API 3001 reverse itself). Emulator localhost = host via reverse;
   trackMe physical/emulator fallback base is `10.0.2.2`.
5. **One** emulator/device: probe `adb devices` once. AVDs in use:
   noxorigin `NoxOrigin_Dedicated_36` (:5570 in sessions),
   trackMe `Noxflow_API_36` (`just emulator`).
6. Launch via the repo recipe (`just android`, Expo dev client —
   native modules like BLE/printers need dev client, not Expo Go).

## Failure rules (from session history)

- No device/emulator available is **normal**: finish at local gates
  (typecheck/lint/unit/screenshot) and report `BLOCKED` for the device
  leg. Do not loop `adb` probes across turns.
- "Code changed, app unchanged" → check Metro instance count and
  `adb reverse` state before debugging app code; stale bundle looks
  exactly like a code bug.
- Re-exporting emulator envs (`NOXORIGIN_EMULATOR_AVD`, `ANDROID_SERIAL`)
  every session is waste — the repo justfile owns them; use its recipes.
- Maestro flows: only hand-written smoke journeys that exist in the
  repo (`tests/android/` in noxorigin). Don't invent flow suites.

## Stub (in repo AGENTS.md)

```markdown
Expo: Metro :<port> once (EXPO_NO_METRO_WORKSPACE_ROOT=1 in monorepo).
API port <n>; adb reverse via <recipe>. AVD <name>. No device = BLOCKED.
```
