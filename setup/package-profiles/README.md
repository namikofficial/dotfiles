# Package profiles

The package lists are currently kept in the legacy installer manifests. This
folder records opt-in profile boundaries for drift review; it does not mutate
installed packages. `base` is the shell/CLI workstation, `desktop` is the
Hyprland/NoxFlow runtime, and specialty profiles are opt-in.

The profile labels are: base, desktop, development, android,
game-development, local-ai, virtualization, recovery, optional-applications.
See `setup/package-drift.sh` for read-only comparison with pacman state.
