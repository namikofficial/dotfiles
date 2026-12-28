#!/usr/bin/env python3
"""Blur API-key-like tokens in a screenshot using tesseract word boxes.

Usage: redact.py <input.png> <output.png>
Prints `redacted=<n>` on success so the capture card can report the count.
"""

import re
import shutil
import subprocess
import sys

SENSITIVE_TOKEN = re.compile(
    r"(sk-[A-Za-z0-9_-]{12,}"
    r"|gh[pousr]_[A-Za-z0-9]{16,}"
    r"|github_pat_[A-Za-z0-9_]{20,}"
    r"|AKIA[0-9A-Z]{16}"
    r"|AIza[0-9A-Za-z_-]{20,}"
    r"|xox[baprs]-[A-Za-z0-9-]{10,}"
    r"|Bearer\s+[A-Za-z0-9._~+/=-]{12,}"
    r"|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{6,})",
    re.IGNORECASE,
)

SENSITIVE_LABEL = re.compile(
    r"(api[ _-]?key|secret|token|password|passwd|credential|private[ _-]?key)\s*[:=]",
    re.IGNORECASE,
)


def die(message: str) -> None:
    print(f"redact: {message}", file=sys.stderr)
    sys.exit(1)


def main() -> int:
    if len(sys.argv) != 3:
        die("usage: redact.py <input.png> <output.png>")
    src, dst = sys.argv[1], sys.argv[2]
    if shutil.which("tesseract") is None:
        die("tesseract is not installed")
    try:
        from PIL import Image, ImageFilter
    except Exception as exc:  # pragma: no cover - depends on host packages
        die(f"Pillow is unavailable: {exc}")

    try:
        img = Image.open(src).convert("RGB")
    except Exception as exc:
        die(f"cannot open image: {exc}")

    try:
        proc = subprocess.run(
            ["tesseract", src, "stdout", "--psm", "11", "tsv"],
            capture_output=True,
            text=True,
            timeout=30,
            check=False,
        )
    except Exception as exc:
        die(f"tesseract failed: {exc}")

    lines = {}
    for row in (proc.stdout or "").splitlines()[1:]:
        cols = row.split("\t")
        if len(cols) < 12:
            continue
        try:
            level = int(cols[0])
        except ValueError:
            continue
        if level != 5:
            continue
        text = cols[11].strip()
        if not text:
            continue
        try:
            left, top, width, height = int(cols[6]), int(cols[7]), int(cols[8]), int(cols[9])
        except ValueError:
            continue
        if width <= 0 or height <= 0:
            continue
        key = (cols[1], cols[2], cols[3], cols[4])
        lines.setdefault(key, []).append({"text": text, "box": (left, top, left + width, top + height)})

    redacted_lines = 0
    for words in lines.values():
        full = " ".join(w["text"] for w in words)
        flagged = bool(SENSITIVE_TOKEN.search(full) or SENSITIVE_LABEL.search(full))
        if not flagged:
            continue
        redacted_lines += 1
        for word in words:
            x0, y0, x1, y1 = word["box"]
            pad = max(2, int((y1 - y0) * 0.15))
            box = (
                max(0, x0 - pad),
                max(0, y0 - pad),
                min(img.width, x1 + pad),
                min(img.height, y1 + pad),
            )
            if box[2] <= box[0] or box[3] <= box[1]:
                continue
            region = img.crop(box)
            radius = max(6, int((box[3] - box[1]) / 2))
            img.paste(region.filter(ImageFilter.GaussianBlur(radius=radius)), box)

    try:
        img.save(dst, "PNG")
    except Exception as exc:
        die(f"cannot write output: {exc}")
    print(f"redacted={redacted_lines}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
