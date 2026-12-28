# NVIDIA + Hyprland Runbook

Use this when you want one clean apply/verify flow with persistent logs.

## 3 Commands Only

```bash
sudo ./setup/pre-reboot-apply.sh
sudo reboot
./setup/post-reboot-verify.sh
```

## One-time Safety Setup (recommended)

```bash
sudo ./setup/configure-timeshift.sh
```

This enables daily Timeshift automation and keeps only the latest 5 daily snapshots.

## Flow

```mermaid
flowchart TD
  A[pre-reboot-apply.sh] --> B[Writes pre-reboot log]
  B --> C[Reboot]
  C --> D[post-reboot-verify.sh]
  D --> E[Writes post-reboot log + PASS/WARN]
```

## Log Locations

- `~/Documents/code/dotfiles/logs/pre-reboot-latest.log`
- `~/Documents/code/dotfiles/logs/post-reboot-latest.log`
- `~/Documents/code/dotfiles/logs/health-latest.log`

## What The Scripts Check

| Script | Purpose |
|---|---|
| `pre-reboot-apply.sh` | Normalizes boot args, sets default entry, ensures helper packages, snapshots current boot config |
| `post-reboot-verify.sh` | Verifies NVIDIA runtime, Vulkan/VA-API, Hypr plugin state, browser default, zsh keybinds, and boot hang signatures |
| `weekly-health-check.sh` | Weekly PASS/FAIL audit: portals, GPU/VAAPI/Vulkan, journal errors grouped by service, disk/SMART state |

## Secrets: Key Rotation & History Purge Runbook

Local secrets are never stored in tracked dotfiles. `zshrc` sources the optional
`~/.config/dotfiles/secrets.env` (`0600`) when it exists and is readable, and
warns on stderr if its permissions are looser than `600`. Materialize that file
from the optional SOPS/age templates in the `private/scripts` submodule (all
repository checks pass when the submodule is absent).

### Per-project direnv template

Secrets that are only needed inside one repository can stay project-local
instead of being exported globally:

```bash
# ~/.config/dotfiles/direnv.env.example (copy to <project>/.envrc)
# Use direnv's standard .envrc (untracked or allowlisted per repo)
dotenv_if_exists ~/.config/dotfiles/secrets.env
# or, per variable:
export TINYFISH_API_KEY="$(...)"   # prefer values from secrets.env/SOPS, never literals
```

Add `direnv allow` in each project after editing `.envrc`. Never commit
`.envrc` values containing real credentials; only the template goes in the
repository.

### Manual key rotation (must be done by the key owner)

1. Revoke the leaked key in the provider dashboard (for example the TinyFish
   console) and create a replacement key.
2. Write the new value only into the untracked local secret store, e.g.
   `~/.config/dotfiles/secrets.env` (or the SOPS ciphertext in
   `private/scripts/`):
   ```bash
   install -m 600 /dev/null ~/.config/dotfiles/secrets.env
   # edit with an editor; do not echo the value into shell history
   chmod 600 ~/.config/dotfiles/secrets.env
   ```
3. Confirm the new value loads in a fresh interactive shell:
   ```bash
   zsh -ic '[[ -n "${TINYFISH_API_KEY:-}" ]] && echo loaded || echo missing'
   ```
4. Confirm no tracked file contains the old or new literal:
   ```bash
   git grep -n -I -i -E 'api[_-]?key|secret|token' -- .
   ```

### Manual git history purge (only with explicit owner sign-off)

> Do **not** run history rewriting automatically. Coordinate with every clone
> and remotes first; history rewrites invalidate all existing clones.

1. Rotate the exposed key first (above). A history purge does **not** revoke a
   leaked credential.
2. Install `git-filter-repo` (`pacman -S git-filter-repo` or `pipx install
   git-filter-repo`).
3. Take a full backup / note the current HEAD before rewriting.
4. In a fresh clone or already-mirrored working copy, remove the literal from
   history (adjust the expression to the leaked literal; keep it out of shell
   history):
   ```bash
   git filter-repo --replace-text <(printf '%s==>REMOVED\n' "$LEAKED_LITERAL")
   ```
   or drop the whole file path from history only if appropriate:
   ```bash
   git filter-repo --invert-paths --path zshrc
   ```
5. Inspect rewritten history for leftovers (`git grep` across all commits,
   e.g. `git log -p -S "$LEAKED_LITERAL"`).
6. Re-run the verification gates (`./setup/check-shell.sh --all`,
   `zsh -n zshrc`, and a secret-pattern `git grep`), then force-push only after
   explicit confirmation from the owner and after all collaborators have been
   notified to re-clone.
7. If a remote provider caches objects, contact support to request garbage
   collection of unreferenced blobs.
