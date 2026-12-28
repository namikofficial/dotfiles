#!/usr/bin/env python3
"""Queue a cycle via the local Studio API when draft automation is enabled."""

import errno
import json
import os
import sys
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener


BASE = "http://127.0.0.1:4311/api/internal/autopilot"
MAX_RESPONSE_BYTES = 64 * 1024
TIMEOUT_SECONDS = 10
MODES = frozenset({"review", "research", "production"})


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise HTTPError(req.full_url, code, "Refusing redirect from local Studio API", headers, fp)


def load_internal_token() -> str:
    env_path = Path(
        os.environ.get("NOXCTL_GROWTH_OS_ENV")
        or (Path.home() / ".config" / "noxctl" / "growth-os.env")
    ).expanduser()
    try:
        if not env_path.is_file():
            return ""
        mode = env_path.stat().st_mode
    except OSError as error:
        raise ValueError(f"cannot inspect {env_path}: {error}") from error
    if mode & 0o077:
        print(f"Warning: {env_path} is readable by other users; expected 0600.", file=sys.stderr)
    try:
        lines = env_path.read_text(encoding="utf-8").splitlines()
    except (OSError, UnicodeError) as error:
        raise ValueError(f"cannot read {env_path}: {error}") from error
    token = ""
    for raw in lines:
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        if key.strip() == "NOX_INTERNAL_TOKEN":
            token = value.strip().strip('"').strip("'").strip()
            break
    if any(character in token for character in "\r\n\0"):
        raise ValueError("NOX_INTERNAL_TOKEN contains invalid control characters")
    return token


def read_json(response):
    raw = response.read(MAX_RESPONSE_BYTES + 1)
    if len(raw) > MAX_RESPONSE_BYTES:
        raise ValueError("Social Studio response exceeded size limit")
    try:
        payload = json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as error:
        raise ValueError("Social Studio returned invalid JSON") from error
    if not isinstance(payload, dict):
        raise ValueError("Social Studio returned unexpected JSON")
    return payload


def is_offline(error: URLError) -> bool:
    reason = error.reason
    if isinstance(reason, (ConnectionRefusedError, FileNotFoundError)):
        return True
    return isinstance(reason, OSError) and reason.errno in {errno.ECONNREFUSED, errno.ENOENT}


def main():
    client = build_opener(ProxyHandler({}), NoRedirect())
    token = load_internal_token()
    headers = {"X-Nox-Internal-Token": token} if token else {}
    try:
        with client.open(Request(BASE + "/config", headers=headers), timeout=TIMEOUT_SECONDS) as response:
            if response.status != 200:
                raise ValueError(f"Social Studio config request returned HTTP {response.status}")
            status = read_json(response)
    except URLError as error:
        if not isinstance(error, HTTPError) and is_offline(error):
            print("Social Studio is not running. Autopilot cycle skipped.")
            return 0
        raise
    except (ConnectionRefusedError, FileNotFoundError):
        print("Social Studio is not running. Autopilot cycle skipped.")
        return 0
    if status.get("ok") is not True or not isinstance(status.get("config"), dict):
        raise ValueError("invalid Social Studio configuration response")
    config = status["config"]
    if config.get("paused") is True or config.get("mode") not in MODES:
        print("Draft automation is inactive. Autopilot cycle skipped.")
        return 0
    post_headers = {"Content-Type": "application/json", **headers}
    data = json.dumps({"mode": "cycle", "force": False}, separators=(",", ":")).encode("utf-8")
    request = Request(BASE + "/trigger", data=data, headers=post_headers, method="POST")
    try:
        with client.open(request, timeout=TIMEOUT_SECONDS) as response:
            if response.status != 202 or read_json(response).get("ok") is not True:
                raise ValueError("Social Studio did not accept the cycle")
    except HTTPError as error:
        if error.code != 409:
            raise
        print("Social Studio paused the cycle or reached its budget.")
        return 0
    except URLError as error:
        if not isinstance(error, HTTPError) and is_offline(error):
            print("Social Studio stopped during the cycle. Autopilot trigger skipped.")
            return 0
        raise
    except (ConnectionRefusedError, FileNotFoundError):
        print("Social Studio stopped during the cycle. Autopilot trigger skipped.")
        return 0
    print("Queued a Social Studio autopilot cycle.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (URLError, ValueError, TimeoutError, OSError) as error:
        print(f"Social Studio autopilot failed: {error}", file=sys.stderr)
        sys.exit(1)
