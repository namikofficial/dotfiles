# Package profiles

These manifests are the package installer source of truth. `base` and
`desktop` are selected by default; additional profiles are selected with
`--profile NAME`. Package drift reporting is read-only and never uninstalls.

The profile labels are: base, desktop, development, android,
game-development, local-ai, virtualization, recovery, optional-applications.
`*-aur.txt` files contain AUR packages for the matching profile. See
`setup/package-drift.sh` for read-only comparison with pacman state.
