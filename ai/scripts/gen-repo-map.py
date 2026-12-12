#!/usr/bin/env python3
"""Generate REPO_MAP.md from repo manifests (read-only).

Discovers git repos under ~/Documents/code (depth <= 3), reads manifest
metadata only (package.json scripts/packageManager, Cargo.toml, justfile
recipe names, docker-compose ports, AGENTS.md presence, .env.example
presence). Never reads .env values or any secret material.

Usage: gen-repo-map.py [--root DIR] [--out FILE]
Default out: ../system/REPO_MAP.md relative to this script.
"""
import argparse
import json
import os
import re
import sys
from datetime import date
from pathlib import Path

VERIFY_KEYS = ["dev", "build", "test", "lint", "typecheck", "check"]
SKIP_DIRS = {"node_modules", "target", ".git", "__pycache__", "dist", "build", ".venv"}


def find_repos(root: Path):
    repos = []
    for dirpath, dirnames, filenames in os.walk(root):
        p = Path(dirpath)
        rel = p.relative_to(root)
        depth = len(rel.parts)
        dirnames[:] = [
            d for d in dirnames
            if d not in SKIP_DIRS and not d.startswith(".") and not d.endswith("-wt")
        ]
        if ".git" in dirnames or (p / ".git").exists():
            repos.append(p)
            dirnames[:] = []  # do not descend into a repo looking for nested repos
            continue
        if depth >= 3:
            dirnames[:] = []
    return sorted(repos)


def stack_of(p: Path) -> str:
    tags = []
    if (p / "package.json").exists():
        tags.append("node")
    if (p / "Cargo.toml").exists():
        tags.append("rust")
    if (p / "project.godot").exists():
        tags.append("godot")
    if (p / "build.gradle.kts").exists() or (p / "build.gradle").exists() or (p / "android").is_dir():
        tags.append("android")
    if (p / "docker-compose.yml").exists() or (p / "docker-compose.yaml").exists():
        tags.append("compose")
    return "+".join(tags) or "—"


def pkg_info(p: Path):
    f = p / "package.json"
    if not f.exists():
        return "—", []
    try:
        d = json.loads(f.read_text(errors="ignore"))
    except Exception:
        return "unparseable", []
    pm = d.get("packageManager") or "—"
    engines = (d.get("engines") or {}).get("node", "")
    if engines:
        pm = f"{pm} node{engines}"
    scripts = d.get("scripts") or {}
    present = [k for k in VERIFY_KEYS if k in scripts]
    return pm, present


def just_recipes(p: Path):
    f = p / "justfile"
    if not f.exists():
        f = p / "Justfile"
    if not f.exists():
        return None
    names = re.findall(r"^([a-zA-Z][a-zA-Z0-9_-]*)(?:\s[^:=]*)?:", f.read_text(errors="ignore"), re.M)
    return [n for n in names if n not in ("set", "export")]


def compose_ports(p: Path):
    ports = set()
    for name in ("docker-compose.yml", "docker-compose.yaml", "docker-compose.dev.yml"):
        f = p / name
        if f.exists():
            text = f.read_text(errors="ignore")
            ports.update(re.findall(r'"?(\d{2,5}):\d{2,5}"?', text))
    return ",".join(sorted(ports, key=int)) or "—"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=str(Path.home() / "Documents/code"))
    ap.add_argument("--out", default=str(Path(__file__).resolve().parent.parent / "system" / "REPO_MAP.md"))
    args = ap.parse_args()
    root = Path(args.root).expanduser().resolve()
    rows = []
    for p in find_repos(root):
        rel = p.relative_to(root).as_posix()
        pm, present = pkg_info(p)
        recipes = just_recipes(p)
        verify = ",".join(present) if present else "—"
        if recipes:
            verify += f" | just:{','.join(recipes[:6])}"
        agents = p / "AGENTS.md"
        agents_s = str(len(agents.read_text(errors="ignore").splitlines())) if agents.exists() else "none"
        env_s = "Y" if (p / ".env.example").exists() else "—"
        rows.append(
            f"| `{rel}` | {stack_of(p)} | {pm} | {verify} | {compose_ports(p)} | {agents_s} | {env_s} |"
        )
    out = Path(args.out).expanduser()
    body = f"""# Repo map (GENERATED — do not hand-edit)

Generated {date.today()} by `dotfiles/ai/scripts/gen-repo-map.py` from
manifests under `~/Documents/code`. Regenerate after adding/removing a
repo or changing a package-manager pin. Commands shown are *present* in
manifests, not an endorsement that every repo has a full verify gate —
`—` in Verify scripts means the agent must report `NOT_CONFIGURED`
(see `VERIFICATION.md`), not invent a check.

| Path | Stack | Package manager / node | Verify scripts present | Compose ports | AGENTS.md lines | .env.example |
|---|---|---|---|---|---|---|
{chr(10).join(rows)}
"""
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(body)
    print(f"wrote {out} ({len(rows)} repos)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
