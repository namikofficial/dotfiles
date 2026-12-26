#!/usr/bin/env python3
"""Queue a cycle via the local Studio API when draft automation is enabled."""

import json
import os
import sys
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.request import ProxyHandler, Request, build_opener


BASE = "http://127.0.0.1:4311/api/internal/autopilot"


def load_internal_token() -> str:
    env_path = Path(
        os.environ.get("NOXCTL_GROWTH_OS_ENV")
        or (Path.home() / ".config" / "noxctl" / "growth-os.env")
    )
    if not env_path.is_file():
        return ""
    for raw in env_path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        if key.strip() == "NOX_INTERNAL_TOKEN":
            return value.strip().strip('"').strip("'")
    return ""


def main():
    client = build_opener(ProxyHandler({}))
    token = load_internal_token()
    headers = {"X-Nox-Internal-Token": token} if token else {}
    try:
        with client.open(Request(BASE + "/config", headers=headers), timeout=10) as response:
            status = json.load(response)
    except URLError as error:
        if not isinstance(error, HTTPError) and isinstance(error.reason, ConnectionRefusedError):
            print("Social Studio is not running. Autopilot cycle skipped.")
            return 0
        raise
    if status.get("ok") is not True or not isinstance(status.get("config"), dict):
        raise ValueError("invalid Social Studio configuration response")
    config = status["config"]
    if config.get("paused") or config.get("mode") not in {"review", "research", "production"}:
        print("Draft automation is inactive. Autopilot cycle skipped.")
        return 0
    post_headers = {"Content-Type": "application/json", **headers}
    request = Request(BASE + "/trigger", data=b'{"mode":"cycle","force":false}',
                      headers=post_headers)
    try:
        with client.open(request, timeout=10) as response:
            if response.status != 202 or json.load(response).get("ok") is not True:
                raise ValueError("Social Studio did not accept the cycle")
    except HTTPError as error:
        if error.code != 409:
            raise
        print("Social Studio paused the cycle or reached its budget.")
        return 0
    print("Queued a Social Studio autopilot cycle.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (URLError, ValueError, TimeoutError) as error:
        print(f"Social Studio autopilot failed: {error}", file=sys.stderr)
        sys.exit(1)
