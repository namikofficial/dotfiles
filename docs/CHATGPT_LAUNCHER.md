# ChatGPT desktop activation

The desktop entry runs `/usr/bin/chatgpt`, the entry point installed by
`chatgpt-bin`. The absolute path works from the NoxFlow session without
depending on the terminal's `PATH`. The entry forwards URLs through `%U`.

The optional `chatgpt-launcher.sh` wrapper makes manual activation idempotent: if a
Hyprland client with class `chatgpt` exists, it focuses that client. If none
exists, it starts the native Wayland binary.

Arguments such as `codex://connector/oauth_callback` are passed to the real
binary when no ChatGPT process owns the profile. When an existing visible
instance is found, the wrapper focuses it without replaying the callback so a
second profile process cannot be created.

Before launching, the wrapper also checks for a ChatGPT main process using the
Codex profile. If a main process has no Hyprland window, it is treated as a
failed startup and replaced under an activation lock. If a visible window
exists, it is focused; callbacks are acknowledged without starting another
profile process.

Install and verify with:

```sh
./setup/bootstrap.sh
desktop-file-validate xdg/applications/chatgpt.desktop
uwsm app -t service -- chatgpt.desktop
./hypr/scripts/test-chatgpt-launcher.sh
```
