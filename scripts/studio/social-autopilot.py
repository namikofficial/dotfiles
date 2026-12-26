#!/usr/bin/env python3
"""Queue a cycle via the local Studio API when draft automation is enabled."""

import json
import sys
from urllib.error import HTTPError, URLError
from urllib.request import ProxyHandler, Request, build_opener


BASE = "http://127.0.0.1:4311/api/autopilot"


def main():
    client = build_opener(ProxyHandler({}))
    try:
        with client.open(BASE + "/config", timeout=10) as response:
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
    request = Request(BASE + "/trigger", data=b'{"mode":"cycle","force":false}',
                      headers={"Content-Type": "application/json"})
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
