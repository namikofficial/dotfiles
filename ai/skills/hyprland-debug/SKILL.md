---
name: hyprland-debug
description: Use for Hyprland, xdg-portal, Wayland, or compositor regressions on this workstation. Not for general Arch package issues.
---

# Hyprland debug

## Inputs required

Symptoms, logs (`journalctl --user`), recent package/config changes.
Workstation config lives in `~/Documents/code/dotfiles` — edit there.

## Process

1. Classify: compositor, portal, input, or app-specific.
2. Check config, service state, and session env in that order
   (dotfiles `docs/` has shell/compositor runbooks — grep them first).
3. Prefer reversible fixes and reloads (`hypr-reload-safe.sh`) first.

## Output

Probable cause, config or service target, recovery command.

## Guardrails

Avoid destructive resets unless current config is backed up
(dotfiles is git — `git diff`/`stash` before sweeping changes).
