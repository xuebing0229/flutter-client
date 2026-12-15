"""Bounded uploads to the dedicated private Standard R2 bucket.

Only publish the mutable root manifest after the public Worker verifies all
immutable release objects. Keep the latest three completed builds; never
delete unknown keys. GitHub Actions serializes all bucket-changing workflows.
"""
import argparse
import hashlib
import json
import os
import re
import subprocess
import tempfile
import urllib.request
from pathlib import Path

BUCKET = "adventurers-guild-releases"
ORIGIN = "https://guild-download.apixb.top"
CAP = 3_000_000_000
FILES = (
    "app-internal-arm64-v8a.apk", "app-internal-armeabi-v7a.apk",
    "app-internal-x86_64.apk", "app-windows-internal.zip",
    "app-windows-internal-setup.exe", "app-pwa-internal.zip",
)
def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()

def s3(*args):
    account = os.environ["R2_ACCOUNT_ID"]
    if not re.fullmatch(r"[a-fA-F0-9]{32}", account):
        raise SystemExit("Invalid R2 account ID")
    for name in ("AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY"):
        if not os.environ.get(name):
            raise SystemExit(f"Missing {name}")
    result = subprocess.run(
        ["aws", "--endpoint-url", f"https://{account}.r2.cloudflarestorage.com",
         "s3api", *args, "--output", "json"],
        check=True, stdout=subprocess.PIPE, text=True,
    )
    return json.loads(result.stdout) if result.stdout.strip() else {}

def inventory():
    return s3("list-objects-v2", "--bucket", BUCKET).get("Contents", [])

def put(key, path, content_type, version=None):
    metadata = ("--metadata", f"version={version}") if version else ()
    s3("put-object", "--bucket", BUCKET, "--key", key, "--body", str(path),
       "--content-type", content_type, "--storage-class", "STANDARD", *metadata)

def get(key, dest):
    s3("get-object", "--bucket", BUCKET, "--key", key, str(dest))

def manifest_for(old, directory):
    result = json.loads(json.dumps(old))
    build = result["build"]
    if result["channel"] != "internal" or not result["published"] or not isinstance(build, int) or build <= 0:
        raise SystemExit("Invalid internal manifest")
    base = f"{ORIGIN}/releases/{build}/"
    def entry(name):
        path = directory / name
        if not path.is_file() or path.stat().st_size <= 0:
            raise SystemExit(f"Missing artifact {name}")
        return dict(download_url=base + name, size_bytes=path.stat().st_size, sha256=digest(path))
    apks = {abi: entry(f"app-internal-{abi}.apk") for abi in ("arm64-v8a", "armeabi-v7a", "x86_64")}
    win = entry("app-windows-internal.zip")
    installer = entry("app-windows-internal-setup.exe")
    pwa = entry("app-pwa-internal.zip")
    result.update(apks["arm64-v8a"], android_apks=apks,
        windows_download_url=win["download_url"], windows_size_bytes=win["size_bytes"],
        windows_sha256=win["sha256"], windows_installer_url=installer["download_url"],
        windows_installer_size_bytes=installer["size_bytes"], windows_installer_sha256=installer["sha256"],
        pwa_download_url=pwa["download_url"], pwa_size_bytes=pwa["size_bytes"], pwa_sha256=pwa["sha256"])
    return result

def upload(manifest_path, directory, output):
    original = json.loads(manifest_path.read_text(encoding="utf-8"))
    manifest = manifest_for(original, directory)
    prefix = f"releases/{manifest['build']}/"
    output.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    local = {prefix + name: directory / name for name in FILES}
    local[prefix + "version.json"] = output
    items = inventory()
    existing = {item["Key"]: item["Size"] for item in items}
    # Conservative: count even overwritten bytes and the future root manifest.
    total = sum(existing.values()) + sum(p.stat().st_size for p in local.values()) + output.stat().st_size
    if total > CAP:
        raise SystemExit(f"R2 upload blocked: projected {total} bytes exceeds {CAP} byte cap")
    # No multipart uploads: each package is small enough for a single put.
    # Existing immutable objects may only be reused if byte-identical.
    with tempfile.TemporaryDirectory() as tmp:
        check = Path(tmp) / "verify"
        for key, path in local.items():
            if key not in existing:
                put(key, path, "application/json" if key.endswith(".json") else "application/octet-stream", manifest["version"])
            get(key, check)
            if check.stat().st_size != path.stat().st_size or digest(check) != digest(path):
                raise SystemExit(f"Object verification failed: {key}")
            check.unlink()
            print(f"Verified {key}")
    print(f"Storage preflight: {total}/{CAP} bytes; no active manifest changed")

def public_open(url, *, method="GET", headers=None):
    request = urllib.request.Request(url, method=method, headers={
        "User-Agent": "adventurers-guild-release-verifier/1",
        **(headers or {}),
    })
    response = urllib.request.urlopen(request, timeout=120)
    if response.geturl() != url:
        response.close()
        raise SystemExit(f"Unexpected public download redirect: {url}")
    return response

def public_verify(manifest_path, directory):
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    base = f"{ORIGIN}/releases/{manifest['build']}/"
    for name in FILES:
        path = directory / name
        url = base + name
        with public_open(url, method="HEAD") as res:
            if res.geturl() != url or int(res.headers.get("Content-Length", "0")) != path.stat().st_size:
                raise SystemExit(f"Public HEAD mismatch: {name}")
        with public_open(url, headers={"Range": "bytes=0-31"}) as res:
            with path.open("rb") as stream:
                if res.status != 206 or res.headers.get("Content-Range") != f"bytes 0-31/{path.stat().st_size}" or res.read(33) != stream.read(32):
                    raise SystemExit(f"Public range verification failed: {name}")
        with public_open(url) as res:
            actual = hashlib.sha256()
            received = 0
            while chunk := res.read(1024 * 1024):
                actual.update(chunk)
                received += len(chunk)
            if res.status != 200 or received != path.stat().st_size or actual.hexdigest() != digest(path):
                raise SystemExit(f"Full public download verification failed: {name}")
            print(f"Full public download verified: {name}")
    with public_open(base + "version.json") as res:
        if json.load(res) != manifest:
            raise SystemExit("Public staged manifest mismatch")
    print("Public download, resume and manifest verification passed")

def activate(manifest_path):
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    with tempfile.TemporaryDirectory() as tmp:
        existing = inventory()
        if any(item["Key"] == "version.json" for item in existing):
            current = Path(tmp) / "current"
            get("version.json", current)
            old = json.loads(current.read_text(encoding="utf-8"))
            if old["build"] > manifest["build"]:
                raise SystemExit("Refusing version rollback")
        if sum(item["Size"] for item in existing) + manifest_path.stat().st_size > CAP:
            raise SystemExit("R2 activation blocked by capacity limit")
        put("version.json", manifest_path, "application/json")
    with public_open(ORIGIN + "/version.json") as res:
        if json.load(res) != manifest:
            raise SystemExit("Public active manifest mismatch")

def prune(active_build):
    items = inventory()
    complete = {int(m.group(1)) for item in items
        if (m := re.fullmatch(r"releases/([1-9][0-9]*)/version\.json", item["Key"])) and int(m.group(1)) <= active_build}
    keep = set(sorted(complete, reverse=True)[:3]) | {active_build}
    for item in items:
        key = item["Key"]
        m = re.fullmatch(r"releases/([1-9][0-9]*)/([^/]+)", key)
        if m and int(m.group(1)) in complete - keep and m.group(2) in (*FILES, "version.json"):
            s3("delete-object", "--bucket", BUCKET, "--key", key)
            print(f"Pruned {key}")

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["upload", "verify", "activate", "prune"])
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--dist", type=Path, default=Path("dist"))
    parser.add_argument("--output", type=Path, default=Path("r2-version.json"))
    args = parser.parse_args()
    if args.action == "upload":
        upload(args.manifest, args.dist, args.output)
    elif args.action == "verify":
        public_verify(args.manifest, args.dist)
    elif args.action == "activate":
        activate(args.manifest)
    else:
        prune(json.loads(args.manifest.read_text(encoding="utf-8"))["build"])
