#!/usr/bin/env python3
"""Synchronize Merlin 380 binaries from Source, then build a verified offline tarball.

Uses only Python's standard library. Run from any directory:
  python3 tools/build_package.py sync
  python3 tools/build_package.py verify
  python3 tools/build_package.py build --output dist/shadowsocks-27.1.2.tar.gz

Source is read-only. Only shadowsocks/ss/binaries.list entries are distributed;
versioned ARM builds take precedence over the older source shadowsocks/bin
snapshot. A successful ELF/hash check is not a router smoke test.
"""

import argparse
import gzip
import hashlib
import json
import re
import shutil
import struct
import sys
import tarfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "Source/v2ray_bin-main"
PACKAGE = ROOT / "shadowsocks"
MANIFEST = ROOT / "tools/binary-manifest.json"
VERSIONED = {
    "anytls": "anytls",
    "hysteria": "hysteria",
    "naive": "naive",
    "ss-local": "shadowsocks-libev",
    "ss-redir": "shadowsocks-libev",
    "ss-tunnel": "shadowsocks-libev",
    "trojan-go": "trojan-go",
    "xray": "xray",
}
RETIRED_FILES = {
    "scripts/ss_online_update.sh",
    "scripts/ss_fix_conf.sh",
    "scripts/ss_lb_config.sh",
    "scripts/ss_udp_status.sh",
    "webs/Main_Ss_LoadBlance.asp",
    "webs/Main_SsXray_Aggregate.asp",
    "res/ss_udp_status.htm",
    "res/gameV2.png",
}


def digest(path, algorithm="sha256"):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, algorithm).hexdigest()


def arm_elf(path):
    with path.open("rb") as stream:
        header = stream.read(52)
    if (len(header) < 52 or header[:6] != b"\x7fELF\x01\x01"
            or struct.unpack_from("<H", header, 18)[0] != 40):
        raise ValueError(f"Not a 32-bit little-endian ARM ELF: {path}")
    return "ELF32 little-endian ARM"


def latest_directory(component):
    folder = SOURCE / "380_armv5" / component
    marker = folder / "latest.txt"
    if marker.is_file():
        version = marker.read_text(encoding="utf-8-sig").strip()
        if not re.fullmatch(r"v[0-9]+(?:\.[0-9]+)+(?:-[0-9]+)?", version):
            raise ValueError(f"Invalid version marker: {marker}")
    else:
        versions = [p.name for p in folder.iterdir() if p.is_dir()
                    and re.fullmatch(r"v[0-9]+(?:\.[0-9]+)+(?:-[0-9]+)?", p.name)]
        if not versions:
            raise ValueError(f"No versioned builds: {folder}")
        version = max(versions, key=lambda v: tuple(map(int, re.findall(r"\d+", v))))
    result = folder / version
    if not result.is_dir():
        raise ValueError(f"Missing source version: {result}")
    return result, version


def source_path(name):
    """Where a distributed binary must be pulled from in the Source tree."""
    if name in VERSIONED:
        folder, version = latest_directory(VERSIONED[name])
        return folder / name, version
    if name == "ss-curl":
        folder, version = latest_directory("curl")
        return folder / "curl", version
    if name == "obfs-local":
        return SOURCE / "380_armv5/simple-obfs/obfs-local", "source-package"
    return SOURCE / "shadowsocks/bin" / name, "source-package"


def missing_source_binaries(names):
    """Preflight: every Source binary must be pulled before sync/verify/build.

    AnyTLS is pinned by tools/anytls/build-lock.json instead of Source.
    Returns the sorted names whose Source file is absent or unresolvable,
    so a partial pull is reported in full instead of one binary at a time.
    """
    missing = []
    for name in sorted(names):
        if name == "anytls":
            continue
        try:
            path, _version = source_path(name)
        except (OSError, ValueError):
            missing.append(name)
            continue
        if not path.is_file() or path.is_symlink():
            missing.append(name)
    return missing


def source_binary(name):
    # AnyTLS upstream's sample client skips TLS verification. This pinned,
    # reproducible overlay is intentionally not overwritten by Source sync.
    if name == "anytls":
        lock = json.loads((ROOT / "tools/anytls/build-lock.json").read_text())
        path = PACKAGE / "bin/anytls"
        for filename, expected in lock["overlays"].items():
            if digest(ROOT / filename) != expected:
                raise ValueError("AnyTLS overlay changed; rebuild with tools/build_anytls.py")
        if not path.is_file() or digest(path) != lock["binary_sha256"]:
            raise ValueError("Verified-TLS AnyTLS missing or stale; run tools/build_anytls.py")
        return path, lock["version"], None
    path, version = source_path(name)
    if not path.is_file() or path.is_symlink():
        raise ValueError(f"Missing regular source binary: {path}")
    check = path.parent / "md5sum.txt"
    source_md5 = None
    if check.is_file():
        for line in check.read_text(encoding="utf-8-sig").splitlines():
            fields = line.split()
            if len(fields) == 2 and fields[1].lstrip("*") == path.name:
                source_md5 = fields[0].lower()
                break
        if source_md5 is None or digest(path, "md5") != source_md5:
            raise ValueError(f"Source checksum mismatch or absent entry: {check}, {path.name}")
    return path, version, source_md5


def distributed_binaries():
    path = PACKAGE / "ss/binaries.list"
    names = path.read_text(encoding="utf-8").splitlines()
    if (not names or len(names) != len(set(names))
            or any(not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_-]*", name) for name in names)):
        raise ValueError(f"Invalid binary distribution list: {path}")
    return set(names)


def binaries(sync=False):
    rows = []
    names = distributed_binaries()
    missing = missing_source_binaries(names)
    if missing:
        raise ValueError(
            "Source binaries not pulled yet (%d missing: %s); pull only each "
            "binary's folder from the upstream tree into %s first"
            % (len(missing), ", ".join(missing), SOURCE))
    for existing in (PACKAGE / "bin").iterdir():
        if existing.name not in names:
            raise ValueError(f"Packaged binary is not in binaries.list: {existing}")
    for name in sorted(names):
        destination = PACKAGE / "bin" / name
        if destination.is_symlink() or (destination.exists() and not destination.is_file()):
            raise ValueError(f"Unexpected binary directory entry: {destination}")
        source, version, source_md5 = source_binary(destination.name)
        architecture = arm_elf(source)
        sha256 = digest(source)
        changed = not destination.exists() or digest(destination) != sha256
        if changed and sync:
            shutil.copyfile(source, destination)
            print(f"Updated {destination.name}: {version}")
        if not destination.exists() or digest(destination) != sha256:
            raise ValueError(f"Stale packaged binary: {destination}; run sync first")
        row = {
            "name": destination.name,
            "version": version,
            "source": source.relative_to(ROOT).as_posix(),
            "destination": destination.relative_to(ROOT).as_posix(),
            "bytes": destination.stat().st_size,
            "sha256": sha256,
            "source_md5": source_md5,
            "architecture": architecture,
        }
        if name == "anytls":
            row["source"] = "tools/anytls/build-lock.json"
            row["provenance"] = json.loads((ROOT / "tools/anytls/build-lock.json").read_text())
        rows.append(row)
    return {
        "target": "Netgear R7000 / Merlin 380 / ARMv7 / Linux 2.6.36.4",
        "source_root": SOURCE.relative_to(ROOT).as_posix(),
        "distribution_list": "shadowsocks/ss/binaries.list",
        "validation_limit": "ELF and hashes checked locally; router runtime is not validated by this manifest.",
        "notes": [
            "This tool does not execute binaries; version directories and checksums identify Source builds, with the pinned verified-TLS AnyTLS overlay recorded separately.",
            "shadowsocks-libev v3.3.6 targets arm-uclibc-linux-2.6.36; requires firmware uClibc libraries and router smoke testing.",
            "koolbox needs libptcsrv.so; scripts must not rely on its netstat on firmware lacking that library.",
            "UPX-packed ELF headers may hide dynamic-library requirements; ELF inspection alone does not prove static linkage.",
        ],
        "binaries": rows,
    }


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")


def build(output, manifest):
    if output.is_relative_to(PACKAGE) or output.is_relative_to(SOURCE):
        raise ValueError("Output must be outside the package and Source trees")
    entries = [PACKAGE] + sorted(PACKAGE.rglob("*"))
    for entry in entries:
        if entry.relative_to(PACKAGE).as_posix() in RETIRED_FILES:
            raise ValueError(f"Retired feature file cannot be packaged: {entry}")
        if entry.is_symlink() or not (entry.is_dir() or entry.is_file()):
            raise ValueError(f"Unexpected package entry: {entry}")
        if entry.suffix == ".sh":
            data = entry.read_bytes()
            if b"\r" in data or data.startswith(b"\xef\xbb\xbf"):
                raise ValueError(f"Shell script requires LF and no BOM: {entry}")
    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open("wb") as raw, gzip.GzipFile(filename="", mode="wb", fileobj=raw, mtime=0) as gz:
        with tarfile.open(fileobj=gz, mode="w", format=tarfile.USTAR_FORMAT) as archive:
            for entry in entries:
                relative = entry.relative_to(ROOT).as_posix()
                info = archive.gettarinfo(str(entry), arcname=relative)
                info.uid = info.gid = 0
                info.uname = info.gname = "root"
                info.mtime = 0
                executable = entry.is_dir() or entry.suffix == ".sh" or entry.parent == PACKAGE / "bin"
                info.mode = 0o755 if executable else 0o644
                if info.isfile():
                    with entry.open("rb") as contents:
                        archive.addfile(info, contents)
                else:
                    archive.addfile(info)
    with tarfile.open(output, "r:gz") as archive:
        members = archive.getmembers()
        if len(members) != len(entries):
            raise ValueError("Archive member count mismatch")
        for member, entry in zip(members, entries):
            if member.name != entry.relative_to(ROOT).as_posix():
                raise ValueError(f"Archive path mismatch: {member.name}")
            if member.isfile():
                with archive.extractfile(member) as stream:
                    actual = hashlib.file_digest(stream, "sha256").hexdigest()
                if actual != digest(entry):
                    raise ValueError(f"Archive content mismatch: {member.name}")
    write_json(output.with_name(output.name + ".binaries.json"), manifest)
    checksum = digest(output)
    output.with_name(output.name + ".sha256").write_text(f"{checksum}  {output.name}\n", encoding="ascii")
    print(f"Built and verified {output} ({output.stat().st_size} bytes, {len(entries)} entries)")
    print(f"SHA256 {checksum}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("sync", "verify", "build"))
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if args.action == "build" and args.output is None:
        parser.error("build requires --output")
    try:
        manifest = binaries(sync=args.action in ("sync", "build"))
        if args.action in ("sync", "build"):
            write_json(MANIFEST, manifest)
        print(f"Verified {len(manifest['binaries'])} binaries against Source and pinned AnyTLS provenance")
        if args.action == "build":
            build(args.output.resolve(), manifest)
    except ValueError as error:
        print(f"error: {error}", file=sys.stderr)
        if not SOURCE.is_dir():
            print("hint: prepare the local upstream tree at Source/v2ray_bin-main "
                  "(from https://github.com/cary-sas/v2ray_bin) before running "
                  "sync/verify/build", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
