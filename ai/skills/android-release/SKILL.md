---
name: android-release
description: Use when preparing or debugging Android release builds, signing setup, or AAB/APK artifacts. Not for debug/Metro issues (use react-native-debug).
---

# Android release

## Inputs required

App variant, signing setup, CI or local path, and the failing step.

## Process

1. Validate versioning, env vars, signing, and Gradle task selection.
2. Check release-only flags and asset bundling.
3. Confirm the expected artifact output path and type (AAB vs APK).

## Repo gates

- Clean build before any signed AAB (nox-rings/NGK pattern: verify the
  pinned kit commit is reachable on the public remote first).
- Private signing material stays in the dotfiles private tree — never
  in the app repo. Play upload is the user's step after internal QA
  unless explicitly delegated; verify Play track state separately.

## Output

Release checklist and exact command sequence.

## Guardrails

Never print or commit signing secrets or keystore passwords.
