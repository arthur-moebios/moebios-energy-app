#!/usr/bin/env python3
"""Refuse a release whose version or build is not newer than the published one.

The SideStore receiver also rejects out-of-order publications; this check runs
first so a doomed release does not spend a macOS and an Android build.

    check_release_order.py --application-id com.moebiosenergy.mobile \
        --version 1.1.0 --build 1001000
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys

SOURCE_URL = "https://app.moebiosenergy.com.br/sidestore/source.json"
ANDROID_LATEST_URL = "https://app.moebiosenergy.com.br/sidestore/apps/android/{application_id}/latest.json"
VERSION_PATTERN = re.compile(r"^\d+\.\d+\.\d+$")


def version_key(version: str) -> tuple[int, int, int]:
    if not VERSION_PATTERN.fullmatch(version):
        raise SystemExit(f"Unsupported version format: {version!r}")
    major, minor, patch = (int(part) for part in version.split("."))
    return major, minor, patch


def download_json(url: str, what: str, missing_ok: bool = False) -> dict | None:
    result = subprocess.run(
        [
            "curl", "--silent", "--show-error", "--max-time", "60",
            "--user-agent", "MoebiosReleaseOrder/1.0",
            "--write-out", "\n%{http_code}", url,
        ],
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        raise SystemExit(f"Could not download {what}: {result.stderr.strip()}")
    body, _, status = result.stdout.rpartition("\n")
    if status == "404" and missing_ok:
        return None
    if status != "200":
        raise SystemExit(f"Could not download {what}: HTTP {status}.")
    return json.loads(body)


def published_android(application_id: str, android_url: str) -> tuple[tuple[int, int, int], int] | None:
    latest = download_json(android_url.format(application_id=application_id), "the published APK metadata", missing_ok=True)
    if latest is None:
        return None
    if latest.get("applicationId") != application_id:
        raise SystemExit("The published APK metadata belongs to a different application ID.")
    return version_key(str(latest["version"])), int(latest["buildVersion"])


def published_releases(source_url: str, application_id: str) -> list[tuple[tuple[int, int, int], int]]:
    source = download_json(source_url, "the published catalog")
    matches = [app for app in source.get("apps", []) if app.get("bundleIdentifier") == application_id]
    if len(matches) != 1:
        raise SystemExit(f"The published catalog must have exactly one entry for {application_id}.")
    return [
        (version_key(str(entry["version"])), int(entry["buildVersion"]))
        for entry in matches[0].get("versions", [])
    ]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--application-id", required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--build", required=True, type=int)
    parser.add_argument("--source-url", default=SOURCE_URL)
    parser.add_argument("--android-latest-url", default=ANDROID_LATEST_URL)
    args = parser.parse_args()

    new_version = version_key(args.version)
    published = published_releases(args.source_url, args.application_id)
    android = published_android(args.application_id, args.android_latest_url)
    if android is not None:
        published.append(android)
    if not published:
        print("No published release yet; any version is in order.")
        return 0
    latest_version = max(version for version, _ in published)
    latest_build = max(build for _, build in published)
    shown = ".".join(str(part) for part in latest_version)
    if new_version <= latest_version:
        print(f"Version {args.version} must be greater than the published {shown}.", file=sys.stderr)
        return 1
    if args.build <= latest_build:
        print(f"Build {args.build} must be greater than the published build {latest_build}.", file=sys.stderr)
        return 1
    print(f"In order: {args.version} ({args.build}) follows the published {shown} ({latest_build}).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
