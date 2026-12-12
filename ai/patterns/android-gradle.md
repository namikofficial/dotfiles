# Pattern: Gradle / Android (Kotlin) builds

Applies to: `noxloops/android`, `nox-rings`, `noxorigin/apps/app/android`,
`noxplay` native builds. Godot wrappers still drive Gradle underneath.

## Canonical commands

```sh
export PATH="$HOME/Android/Sdk/platform-tools:$PATH"
export ANDROID_HOME="$(dirname "$(dirname "$(command -v adb)")")"
cd <android-root>
./gradlew :app:assembleDebug
./gradlew :app:testDebugUnitTest
./gradlew :app:connectedDebugAndroidTest   # device leg only
./gradlew lint
```

- Find the right Gradle root first — noxloops has **two**
  (`android/` is the app; `.ai-studio/` is a second project —
  editing the wrong one is a known session failure).
- `ANDROID_HOME` derivation above works only after the PATH export;
  in login shells `adb` may already resolve — verify with `command -v adb`.
- NDK version is pinned per repo (noxloops `ndk/28.1.13356709` via
  `ANDROID_NDK_HOME` default in its justfile) — don't upgrade casually.

## Verification tiers

1. Host: `:app:testDebugUnitTest` + lint (and screenshot tests where defined).
2. Device: `connectedDebugAndroidTest` / Maestro — probe once, then
   `BLOCKED` if no device. Never call host tests a device verify.

## Stub

```markdown
Gradle root: <path>. Module: :app. NDK: <pin>. Host gate: <cmd>.
```
