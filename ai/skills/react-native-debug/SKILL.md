---
name: react-native-debug
description: Use for React Native crashes, Metro issues, native bridge bugs, or native build failures. Not for release signing (use android-release).
---

# React Native debug

## Inputs required

Platform, logs, recent changes, reproduction steps.

## Process

1. Classify the failure: JS, native, build, or environment.
2. Environment first: Metro running once on the right port?
   `adb reverse` set? PATH includes platform-tools? (See
   `dotfiles/ai/patterns/expo-android-dev.md`.)
3. Inspect the smallest failing path first.
4. Suggest the minimal verification step that proves the fix.

## Output

Root cause, likely file(s), next debug or fix step.

## Guardrails

Do not guess device-specific behaviour without logs. No device =
local gates + `BLOCKED` for the device leg, not probe loops.
