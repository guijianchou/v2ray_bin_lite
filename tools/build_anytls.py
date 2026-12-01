#!/usr/bin/env python3
"""Rebuild the verified-TLS Merlin client from pinned anytls-go sources.

Linux/WSL: python3 tools/build_anytls.py [--go /path/to/go1.23.12/bin/go]
The default fetches the checksum-pinned Go toolchain into a temporary directory.
Source/ remains read-only. No remote source is executed before checksum validation.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
COMMIT = "9666872946857b50a74fdb692896d77b53773cb2"
SOURCE_URL = f"https://codeload.github.com/anytls/anytls-go/tar.gz/{COMMIT}"
SOURCE_SHA = "53806a6373492066390e9ba4cdfef065d5b426904b91506b349a9e172d27d9b1"
GO_URL = "https://go.dev/dl/go1.23.12.linux-amd64.tar.gz"
GO_SHA = "d3847fef834e9db11bf64e3fb34db9c04db14e068eeb064f49af747010454f90"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def fetch(url, expected, destination):
    with urllib.request.urlopen(url, timeout=60) as response:
        destination.write_bytes(response.read())
    if sha(destination) != expected:
        raise RuntimeError(f"Checksum mismatch: {url}")


def build(go=None):
    with tempfile.TemporaryDirectory(prefix="merlin-anytls-build-") as temporary:
        directory = Path(temporary)
        archive = directory / "source.tgz"
        fetch(SOURCE_URL, SOURCE_SHA, archive)
        with tarfile.open(archive) as source:
            source.extractall(directory, filter="data")
        source_dir = directory / f"anytls-go-{COMMIT}"
        if go is None:
            archive = directory / "go.tgz"
            fetch(GO_URL, GO_SHA, archive)
            with tarfile.open(archive) as toolchain:
                toolchain.extractall(directory, filter="data")
            go = str(directory / "go/bin/go")
        version = subprocess.check_output([go, "version"], text=True).strip()
        if "go1.23.12 " not in version:
            raise RuntimeError("Go 1.23.12 is required for reproducibility and Linux 2.6.36 compatibility")
        module = source_dir / "go.mod"
        original = module.read_text()
        assert "go 1.24.0" in original
        module.write_text(original.replace("go 1.24.0", "go 1.23.0"))
        overlays = {}
        for patch in sorted((ROOT / "tools/anytls").glob("*.go")):
            overlays[patch.relative_to(ROOT).as_posix()] = sha(patch)
            shutil.copyfile(patch, source_dir / "cmd/client" / patch.name)
        output = directory / "anytls"
        environment = {**os.environ, "CGO_ENABLED": "0", "GOOS": "linux", "GOARCH": "arm", "GOARM": "5", "GOTOOLCHAIN": "local"}
        subprocess.run([go, "build", "-mod=readonly", "-trimpath", "-buildvcs=false", "-ldflags=-s -w -buildid=", "-o", str(output), "./cmd/client"], cwd=source_dir, env=environment, check=True)
        destination = ROOT / "shadowsocks/bin/anytls"
        shutil.copyfile(output, destination)
        destination.chmod(0o755)
        # Keep the upstream license with the reproducible overlay.
        for filename in ("LICENSE", "LICENSE.md", "LICENSE.txt"):
            license_file = source_dir / filename
            if license_file.exists():
                shutil.copyfile(license_file, ROOT / "tools/anytls/LICENSE")
                break
        lock = {"name": "anytls", "version": "v0.0.13-merlin.1", "source_url": SOURCE_URL, "source_commit": COMMIT,
                "source_sha256": SOURCE_SHA, "go_version": "go1.23.12", "go_toolchain_sha256": GO_SHA,
                "target": "linux/arm GOARM=5 CGO_ENABLED=0", "overlays": overlays, "binary_sha256": sha(destination)}
        (ROOT / "tools/anytls/build-lock.json").write_text(json.dumps(lock, indent=2) + "\n")
        print(json.dumps(lock, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--go")
    build(parser.parse_args().go)
