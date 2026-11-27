#!/usr/bin/env python3
"""Check that the public HTTPS URLs serve exactly the packages that were built.

Used by the release workflow after publishing to the SideStore service and
runnable by hand against the current release:

    verify_public_release.py --application-id com.moebiosenergy.mobile \
        --version 1.0.1 --build 4 --ipa moebios.ipa --apk app-release.apk

For every URL it requires HTTP 200 without redirects, a non-HTML content type,
a Content-Length equal to the local file, an identical SHA-256, a Cache-Control
header and the expected package container (zip with Payload/ or the Android
manifest). It then checks the newest entry of source.json against the IPA.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import subprocess
import sys
import tempfile
import time
import zipfile
from pathlib import Path

DEFAULT_BASE_URL = "https://app.moebiosenergy.com.br/sidestore"
USER_AGENT = "MoebiosReleaseVerifier/1.0"


class VerificationError(Exception):
    """Raised when a public URL does not match the build output."""


def sha256_of(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def fetch(url: str, directory: Path, name: str) -> tuple[Path, dict[str, str]]:
    body = directory / name
    header_file = directory / f"{name}.headers"
    result = subprocess.run(
        [
            "curl", "--silent", "--show-error", "--max-time", "600",
            "--user-agent", USER_AGENT,
            "--dump-header", str(header_file),
            "--output", str(body),
            "--write-out", "%{http_code}",
            url,
        ],
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        raise VerificationError(f"{url}: curl failed: {result.stderr.strip()}")
    if result.stdout.strip() != "200":
        raise VerificationError(f"{url}: expected HTTP 200 without redirects, got {result.stdout.strip()}.")
    blocks = [block for block in header_file.read_text(encoding="latin-1").split("\r\n\r\n") if block.strip()]
    headers: dict[str, str] = {}
    for line in blocks[-1].splitlines()[1:]:
        key, _, value = line.partition(":")
        headers[key.strip().lower()] = value.strip()
    return body, headers


def check_common(url: str, body: Path, headers: dict[str, str]) -> None:
    if "text/html" in headers.get("content-type", "").lower():
        raise VerificationError(f"{url}: served HTML instead of a package.")
    if not headers.get("cache-control"):
        raise VerificationError(f"{url}: missing Cache-Control header.")
    length = headers.get("content-length")
    if length is not None and int(length) != body.stat().st_size:
        raise VerificationError(f"{url}: Content-Length does not match the downloaded bytes.")


def check_package(url: str, expected: Path, kind: str, directory: Path, name: str) -> None:
    body, headers = fetch(url, directory, name)
    check_common(url, body, headers)
    if body.stat().st_size != expected.stat().st_size:
        raise VerificationError(f"{url}: size differs from the built package.")
    if sha256_of(body) != sha256_of(expected):
        raise VerificationError(f"{url}: SHA-256 differs from the built package.")
    try:
        with zipfile.ZipFile(body) as archive:
            names = archive.namelist()
    except zipfile.BadZipFile as error:
        raise VerificationError(f"{url}: not a valid {kind} package.") from error
    marker = "AndroidManifest.xml" if kind == "APK" else "Payload/"
    if not any(entry == marker or entry.startswith(marker) for entry in names):
        raise VerificationError(f"{url}: {kind} package has no {marker}.")
    print(f"OK {kind} {url} ({body.stat().st_size} bytes)")


def check_source(base_url: str, args: argparse.Namespace, ipa: Path, directory: Path) -> None:
    url = f"{base_url}/source.json?check={args.cache_buster}"
    body, headers = fetch(url, directory, "source.json")
    check_common(url, body, headers)
    source = json.loads(body.read_text(encoding="utf-8"))
    matches = [app for app in source.get("apps", []) if app.get("bundleIdentifier") == args.application_id]
    if len(matches) != 1:
        raise VerificationError("source.json does not have exactly one entry for this app.")
    versions = matches[0].get("versions", [])
    if not versions:
        raise VerificationError("source.json lists no versions for this app.")
    newest = versions[0]
    if newest.get("version") != args.version or str(newest.get("buildVersion")) != args.build:
        raise VerificationError("The newest source.json entry is not the published version/build.")
    expected_url = f"{base_url}/apps/{args.application_id}/{args.version}/{args.build}.ipa"
    if newest.get("downloadURL") != expected_url:
        raise VerificationError("source.json downloadURL is not the versioned IPA URL.")
    if int(newest.get("size", -1)) != ipa.stat().st_size or newest.get("sha256") != sha256_of(ipa):
        raise VerificationError("source.json size or SHA-256 does not match the built IPA.")
    print(f"OK source.json lists {args.version} ({args.build}) with the IPA size and SHA-256")


def verify_once(args: argparse.Namespace) -> None:
    base_url = args.base_url.rstrip("/")
    ipa, apk = Path(args.ipa), Path(args.apk)
    android = f"{base_url}/apps/android/{args.application_id}"
    with tempfile.TemporaryDirectory() as directory_name:
        directory = Path(directory_name)
        check_package(f"{base_url}/apps/{args.application_id}/{args.version}/{args.build}.ipa", ipa, "IPA", directory, "ios.ipa")
        check_package(f"{android}/{args.version}/{args.build}.apk", apk, "APK", directory, "versioned.apk")
        check_package(f"{android}/latest.apk?check={args.cache_buster}", apk, "APK", directory, "latest.apk")
        check_source(base_url, args, ipa, directory)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--application-id", required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--build", required=True)
    parser.add_argument("--ipa", required=True)
    parser.add_argument("--apk", required=True)
    parser.add_argument("--base-url", default=DEFAULT_BASE_URL)
    parser.add_argument("--cache-buster", default=str(int(time.time())))
    parser.add_argument("--attempts", type=int, default=6)
    parser.add_argument("--delay", type=int, default=10)
    args = parser.parse_args()
    for attempt in range(1, args.attempts + 1):
        try:
            verify_once(args)
            print("Public packages and catalog match the build output.")
            return 0
        except VerificationError as error:
            print(f"Attempt {attempt}/{args.attempts} failed: {error}", file=sys.stderr)
            if attempt == args.attempts:
                return 1
            time.sleep(args.delay)
    return 1


if __name__ == "__main__":
    sys.exit(main())
