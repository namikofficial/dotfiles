#!/usr/bin/env python3
"""Drift checker: commands named in AGENTS.md must exist in that repo.

For each scoped repo, collects:
  - script names from every package.json (node_modules excluded)
  - recipe names from every justfile/Justfile/Makefile (union)
Then scans AGENTS.md code spans + fenced blocks for `pnpm <script>`,
`npm run <script>`, and `just <recipe>` invocations and reports any
name not in the union. Prose like "pnpm workspaces" is ignored (only
code spans / fenced command lines are scanned).

Scope default: repos touched by AGENT_CONTEXT_PLAN Phases 1-3.
Override: positional repo paths relative to ~/Documents/code.

Exit 1 if any named command is missing. Read-only.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path.home() / "Documents/code"
DEFAULT_SCOPE = [
    "noxorigin",  # umbrella (no manifest; only checks AGENTS exists is handled by caller)
    "noxorigin/seo-marketing-automation",
    "noxorigin/noxorigin-docs",
    "noxorigin/noxorigin",
    "noxorigin/noxorigin-website",
    "noxorigin/nox-game-kit",
    "ai", "threadhawk", "trackMe", "noxloops", "noxplay",
    "nox-browser-bridge", "author-clipboard", "pmtc/pmtc-website",
    "healing-tuch", "dotfiles",
]
SKIP = {"node_modules", "target", ".git", "dist", "build", "__pycache__"}


def manifests(repo: Path):
    scripts, recipes = set(), set()
    for pj in repo.rglob("package.json"):
        if any(p in SKIP for p in pj.parts):
            continue
        try:
            scripts.update((json.loads(pj.read_text(errors="ignore")).get("scripts") or {}).keys())
        except Exception:
            pass
    for name in ("justfile", "Justfile"):
        for jf in repo.rglob(name):
            if any(p in SKIP for p in jf.parts):
                continue
            text = jf.read_text(errors="ignore")
            recipes.update(re.findall(r"^([a-zA-Z][a-zA-Z0-9_-]*)(?:\s[^:=]*)?:", text, re.M))
    mf = repo / "Makefile"
    if mf.exists():
        recipes.update(re.findall(r"^([a-zA-Z][a-zA-Z0-9_-]*):", mf.read_text(errors="ignore"), re.M))
    recipes.discard("set")
    recipes.discard("export")
    return scripts, recipes


def named_commands(text: str):
    spans = re.findall(r"`([^`\n]+)`", text)
    fenced = re.findall(r"```(?:sh|bash)?\n(.*?)```", text, re.S)
    lines = []
    for block in fenced:
        lines.extend(block.splitlines())
    hay = spans + [l.strip() for l in lines]
    pnpm, npm, just = set(), set(), set()
    for h in hay:
        for m in re.finditer(r"\bpnpm\s+(?!install\b)([a-z][a-z0-9:_-]*)", h):
            if not m.group(1).startswith("-"):
                pnpm.add(m.group(1))
        for m in re.finditer(r"\bnpm\s+run\s+([a-z][a-z0-9:_-]*)", h):
            npm.add(m.group(1))
        for m in re.finditer(r"(?:^|&&|\|\||;|\s)just\s+([a-z][a-z0-9-]*)", h):
            if m.group(1) not in ("--list",):
                just.add(m.group(1))
    return pnpm, npm, just


def main():
    scope = sys.argv[1:] or DEFAULT_SCOPE
    failures = 0
    for rel in scope:
        repo = ROOT / rel
        agents = repo / "AGENTS.md"
        if not agents.exists():
            print(f"FAIL {rel}: AGENTS.md missing")
            failures += 1
            continue
        scripts, recipes = manifests(repo)
        pnpm, npm, just = named_commands(agents.read_text(errors="ignore"))
        for tool, names, pool in (("pnpm", pnpm, scripts), ("npm run", npm, scripts), ("just", just, recipes)):
            for n in sorted(names):
                if n not in pool:
                    print(f"FAIL {rel}: AGENTS.md names `{tool} {n}` but no manifest defines it")
                    failures += 1
        print(f"ok   {rel}: {len(pnpm)} pnpm, {len(npm)} npm-run, {len(just)} just names checked")
    if failures:
        print(f"check-agent-docs: {failures} failure(s)")
        return 1
    print("check-agent-docs: all ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
