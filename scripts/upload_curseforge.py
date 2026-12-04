#!/usr/bin/env python3
"""Upload BountyMaster AddOn ZIP to CurseForge via the WoW Upload API."""

import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request
import uuid


def get_changelog(tag: str) -> str:
    try:
        tags = subprocess.check_output(
            ["git", "tag", "--sort=-v:refname"], text=True, encoding="utf-8"
        ).splitlines()
        prev_tag = next((t.strip() for t in tags if t.strip() and t.strip() != tag), None)
        cmd = (
            ["git", "log", f"{prev_tag}..HEAD", "--pretty=format:- %s", "--no-merges"]
            if prev_tag
            else ["git", "log", "-n", "10", "--pretty=format:- %s", "--no-merges"]
        )
        lines = [ln.strip() for ln in subprocess.check_output(cmd, text=True, encoding="utf-8").splitlines() if ln.strip()]
        if lines:
            return f"### Bounty Master {tag}\n\n" + "\n".join(lines)
    except Exception as exc:
        print(f"Warning: could not build git changelog: {exc}")
    return f"Release {tag}"


def main() -> int:
    token = os.environ.get("CF_API_KEY", "").strip()
    if not token:
        print("BOUNTY_API secret not set - skipping CurseForge upload.")
        return 0

    project_id = os.environ.get("CF_PROJECT_ID", "1850896").strip()
    tag = os.environ.get("RELEASE_TAG", "").strip()
    zip_path = os.environ.get("CF_ZIP_PATH", f"dist/BountyMaster-{tag}-CurseForge.zip")

    if not os.path.isfile(zip_path):
        print(f"::error::CurseForge ZIP not found at {zip_path}")
        return 1

    toc = open(os.path.join("BountyMaster", "BountyMaster.toc"), encoding="utf-8").read()
    m = re.search(r"##\s*Interface:\s*(\d+)", toc)
    iface = int(m.group(1)) if m else 16001
    game_ver = f"{iface // 10000}.{(iface % 10000) // 100}.{iface % 100}"
    slug_ver = game_ver.replace(".", "-")
    print(f"Looking up CurseForge gameVersion for Interface {iface} ({game_ver})...")

    headers = {
        "X-Api-Token": token,
        "User-Agent": "BountyMaster-Release/1.0",
        "Accept": "application/json",
    }
    req = urllib.request.Request("https://wow.curseforge.com/api/game/versions", headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            versions = json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        body = exc.read().decode("utf-8", errors="replace")[:400]
        print(f"::error::CurseForge /api/game/versions HTTP {exc.code}: {body}")
        return 1
    except Exception as exc:
        print(f"::error::CurseForge /api/game/versions error: {exc}")
        return 1

    matched = [
        int(v["id"])
        for v in versions
        if str(v.get("name", "")).strip() == game_ver or str(v.get("slug", "")).strip() == slug_ver
    ]
    if not matched:
        sample = [
            v.get("name")
            for v in versions
            if str(v.get("name", "")).startswith("1.6") or "forever" in str(v.get("name", "")).lower()
        ][:15]
        print(f"::error::No CurseForge gameVersion matched '{game_ver}'. Related versions: {sample}")
        return 1
    print(f"Matched CurseForge gameVersions ID(s): {matched}")

    metadata = {
        "changelog": get_changelog(tag),
        "changelogType": "markdown",
        "displayName": os.path.basename(zip_path),
        "gameVersions": matched,
        "releaseType": "release",
    }
    meta_bytes = json.dumps(metadata, ensure_ascii=False).encode("utf-8")
    zip_bytes = open(zip_path, "rb").read()
    filename = os.path.basename(zip_path)

    boundary = "----BountyMasterCF" + uuid.uuid4().hex
    parts = [
        (
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="metadata"\r\n'
            f"Content-Type: application/json; charset=utf-8\r\n\r\n"
        ).encode("utf-8")
        + meta_bytes
        + b"\r\n",
        (
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="file"; filename="{filename}"\r\n'
            f"Content-Type: application/zip\r\n\r\n"
        ).encode("utf-8")
        + zip_bytes
        + b"\r\n",
        f"--{boundary}--\r\n".encode("utf-8"),
    ]
    payload = b"".join(parts)

    up_headers = {
        "X-Api-Token": token,
        "User-Agent": "BountyMaster-Release/1.0",
        "Content-Type": f"multipart/form-data; boundary={boundary}",
        "Content-Length": str(len(payload)),
    }
    up_url = f"https://wow.curseforge.com/api/projects/{project_id}/upload-file"
    print(f"Uploading {filename} ({len(zip_bytes)} bytes) to {up_url}...")
    up_req = urllib.request.Request(up_url, data=payload, headers=up_headers, method="POST")
    try:
        with urllib.request.urlopen(up_req, timeout=60) as resp:
            res_body = resp.read().decode("utf-8", errors="replace")
            print(f"CurseForge upload SUCCESS (HTTP {resp.status}): {res_body}")
            return 0
    except urllib.error.HTTPError as exc:
        body = exc.read().decode("utf-8", errors="replace")[:500]
        print(f"::error::CurseForge upload HTTP {exc.code}: {body}")
        return 1
    except Exception as exc:
        print(f"::error::CurseForge upload error: {exc}")
        return 1


if __name__ == "__main__":
    sys.exit(main())
