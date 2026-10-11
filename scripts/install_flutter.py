"""Install the pinned official Linux Flutter SDK with archive SHA-256 verification."""

import hashlib
import json
import sys
import tarfile
import urllib.request
from pathlib import Path

VERSION = "3.47.5"
MANIFEST = "https://storage.googleapis.com/flutter_infra_release/flutter/releases/releases_linux.json"


def main():
    destination = Path(sys.argv[1]).resolve()
    if destination.exists() and any(destination.iterdir()):
        raise SystemExit("Choose an empty SDK destination")
    destination.mkdir(parents=True, exist_ok=True)
    with urllib.request.urlopen(MANIFEST, timeout=60) as response:
        manifest = json.load(response)
    release = next(
        row for row in manifest["releases"]
        if row["version"] == VERSION and row["channel"] == "stable"
        and row.get("dart_sdk_arch", "x64") == "x64"
    )
    if manifest["base_url"] != "https://storage.googleapis.com/flutter_infra_release/flutter":
        raise SystemExit("Unexpected Flutter distribution origin")
    archive = destination / "sdk.tar.xz"
    with urllib.request.urlopen(manifest["base_url"] + "/" + release["archive"], timeout=120) as response, archive.open("wb") as output:
        digest = hashlib.sha256()
        while chunk := response.read(1024 * 1024):
            digest.update(chunk)
            output.write(chunk)
    if digest.hexdigest() != release["sha256"]:
        raise SystemExit("Flutter SDK checksum mismatch")
    with tarfile.open(archive) as bundle:
        bundle.extractall(destination, filter="data")
    archive.unlink()
    (destination / "release.json").write_text(json.dumps(release, indent=2) + "\n")
    print("Verified official Flutter", VERSION)


if __name__ == "__main__":
    main()
