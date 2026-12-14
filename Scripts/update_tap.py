"""Advance the project tap only after checking the public stable release on macOS."""

import base64
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile


REPO = "YellowSeaa/DiskSee"
CASK = "repos/YellowSeaa/homebrew-tap/contents/Casks/disksee.rb"
ZIP = "DiskSee-macOS-universal.zip"
FILES = [ZIP, "DiskSee-macOS-universal.dmg", "SHA256SUMS"]
VERSION = r"[0-9]+\.[0-9]+\.[0-9]+"


def api(path, data=None):
    args = ["gh", "api", path]
    if data is not None:
        args += ["--method", "PUT", "--input", "-"]
    payload = json.dumps(data).encode() if data is not None else None
    return json.loads(subprocess.check_output(args, input=payload))


def bump(cask, version, digest):
    if not re.fullmatch(r"[0-9a-f]{64}", digest):
        raise ValueError("Expected a SHA-256 digest")
    previous = re.search(r'^  version "(' + VERSION + r')"$', cask, re.M)
    checksum = re.search(r'^  sha256 "([0-9a-f]{64})"$', cask, re.M)
    if not previous or not checksum or not re.fullmatch(VERSION, version):
        raise ValueError("Unexpected version or cask format")
    if tuple(map(int, version.split("."))) < tuple(map(int, previous[1].split("."))):
        raise ValueError("Refusing to downgrade the tap")
    if previous[1] == version and digest != checksum[1]:
        raise ValueError("The published checksum changed. Investigate before changing the tap.")
    text = cask.replace(previous[0], f'  version "{version}"', 1)
    return text.replace(checksum[0], f'  sha256 "{digest}"', 1)


def sync():
    release = api(f"repos/{REPO}/releases/latest")
    tag = release["tag_name"]
    if release["draft"] or release["prerelease"] or not re.fullmatch("v" + VERSION, tag):
        raise ValueError("Expected a stable vX.Y.Z release")
    assets = {item["name"]: item for item in release["assets"]}
    with tempfile.TemporaryDirectory() as folder:
        if any(assets.get(name, {}).get("state") != "uploaded" for name in FILES):
            raise ValueError(f"Missing or incomplete assets for {tag}")
        command = ["gh", "release", "download", tag, "--repo", REPO, "--dir", folder]
        for name in FILES:
            command.extend(["--pattern", name])
        subprocess.run(command, check=True)
        for name in FILES:
            digest = hashlib.sha256((Path(folder) / name).read_bytes()).hexdigest()
            if assets[name]["digest"] != "sha256:" + digest:
                raise ValueError(f"GitHub checksum mismatch for {name}")
        subprocess.run([Path(__file__).with_name("verify-package.sh"), folder, tag], check=True)

    current = api(CASK)
    text = base64.b64decode(current["content"]).decode()
    updated = bump(text, tag[1:], assets[ZIP]["digest"].split(":")[1])
    if text == updated:
        print(f"Homebrew already matches DiskSee {tag}.")
        return

    # Protect concurrent tap edits with the old blob SHA. No stored cross-repo token.
    user = api("user")
    login = user["login"]
    identity = {"name": login, "email": f"{user['id']}+{login}@users.noreply.github.com"}
    result = api(CASK, {
        "message": f"Update DiskSee to {tag}", "sha": current["sha"],
        "content": base64.b64encode(updated.encode()).decode(),
        "author": identity, "committer": identity,
    })
    print(result["commit"]["html_url"])


if __name__ == "__main__":
    sync()
