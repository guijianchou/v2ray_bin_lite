"""Offline package contract checks; does not mutate the real source or package."""

import hashlib
import importlib.util
import io
import json
import struct
import tarfile
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path


spec = importlib.util.spec_from_file_location(
    "build_package", Path(__file__).resolve().parents[1] / "tools/build_package.py")
builder = importlib.util.module_from_spec(spec)
spec.loader.exec_module(builder)


class PackageContractTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.original = builder.ROOT, builder.SOURCE, builder.PACKAGE, builder.VERSIONED
        builder.ROOT = self.root
        builder.SOURCE = self.root / "Source/v2ray_bin-main"
        builder.PACKAGE = self.root / "shadowsocks"
        builder.VERSIONED = {"hysteria": "hysteria"}
        (builder.SOURCE / "shadowsocks/bin").mkdir(parents=True)
        (builder.PACKAGE / "bin").mkdir(parents=True)
        (builder.PACKAGE / "ss").mkdir()
        (builder.PACKAGE / "ss/binaries.list").write_text("hysteria\n")
        (builder.PACKAGE / "install.sh").write_bytes(b"#!/bin/sh\necho test\n")
        (builder.PACKAGE / "data.txt").write_bytes(b"test-data\n")
        header = bytearray(52)
        header[:6] = b"\x7fELF\x01\x01"
        struct.pack_into("<H", header, 18, 40)
        self.binary = bytes(header)
        self.source = builder.SOURCE / "380_armv5/hysteria/v2.14.0/hysteria"
        self.source.parent.mkdir(parents=True)
        self.source.write_bytes(self.binary)
        self.source.parent.parent.joinpath("latest.txt").write_text("v2.14.0\n")
        self.source.parent.joinpath("md5sum.txt").write_text(
            hashlib.md5(self.binary).hexdigest() + "  hysteria\n")
        (builder.PACKAGE / "bin/hysteria").write_bytes(self.binary)

    def tearDown(self):
        builder.ROOT, builder.SOURCE, builder.PACKAGE, builder.VERSIONED = self.original
        self.temp.cleanup()

    def test_archive_is_reproducible_and_has_linux_modes(self):
        manifest = builder.binaries()
        first, second = self.root / "first.tar.gz", self.root / "second.tar.gz"
        with redirect_stdout(io.StringIO()):
            builder.build(first, manifest)
            builder.build(second, manifest)
        self.assertEqual(first.read_bytes(), second.read_bytes())
        with tarfile.open(first) as archive:
            self.assertEqual(archive.getmember("shadowsocks/install.sh").mode, 0o755)
            self.assertEqual(archive.getmember("shadowsocks/bin/hysteria").mode, 0o755)
            self.assertEqual(archive.getmember("shadowsocks/data.txt").mode, 0o644)
            self.assertEqual(archive.extractfile("shadowsocks/data.txt").read(), b"test-data\n")
            self.assertTrue(all(m.uid == 0 and m.gid == 0 for m in archive))
        sidecar = json.loads(first.with_name(first.name + ".binaries.json").read_text())
        self.assertEqual(sidecar["binaries"][0]["sha256"], hashlib.sha256(self.binary).hexdigest())

    def test_verify_rejects_stale_binary_and_sync_repairs_it(self):
        destination = builder.PACKAGE / "bin/hysteria"
        destination.write_bytes(b"stale")
        with self.assertRaisesRegex(ValueError, "Stale packaged binary"):
            builder.binaries()
        with redirect_stdout(io.StringIO()):
            builder.binaries(sync=True)
        self.assertEqual(destination.read_bytes(), self.binary)

    def test_anytls_verified_overlay_survives_sync_and_requires_provenance(self):
        (builder.PACKAGE / "ss/binaries.list").write_text("anytls\n")
        (builder.PACKAGE / "bin/hysteria").unlink()
        destination = builder.PACKAGE / "bin/anytls"
        destination.write_bytes(self.binary)
        overlay = self.root / "tools/anytls/main.go"
        overlay.parent.mkdir(parents=True)
        overlay.write_text("verified TLS overlay")
        lock = {"version": "v0.0.13-merlin.1", "binary_sha256": hashlib.sha256(self.binary).hexdigest(),
                "overlays": {"tools/anytls/main.go": hashlib.sha256(overlay.read_bytes()).hexdigest()}}
        (overlay.parent / "build-lock.json").write_text(json.dumps(lock))
        (builder.SOURCE / "shadowsocks/bin/anytls").write_bytes(self.binary + b"insecure upstream")
        rows = builder.binaries(sync=True)["binaries"]
        self.assertEqual(destination.read_bytes(), self.binary)
        self.assertEqual(rows[0]["provenance"], lock)
        overlay.write_text("unbuilt change")
        with self.assertRaisesRegex(ValueError, "overlay changed"):
            builder.binaries(sync=True)
        overlay.write_text("verified TLS overlay")
        destination.write_bytes(self.binary + b"unexpected")
        with self.assertRaisesRegex(ValueError, "missing or stale"):
            builder.binaries(sync=True)

    def test_corrupt_source_is_rejected_before_copy(self):
        self.source.write_bytes(self.binary + b"corrupted")
        with self.assertRaisesRegex(ValueError, "Source checksum mismatch"):
            builder.binaries(sync=True)
        self.assertEqual((builder.PACKAGE / "bin/hysteria").read_bytes(), self.binary)

    def test_missing_binary_is_rejected_and_sync_restores_it(self):
        destination = builder.PACKAGE / "bin/hysteria"
        destination.unlink()
        with self.assertRaisesRegex(ValueError, "Stale packaged binary"):
            builder.binaries()
        with redirect_stdout(io.StringIO()):
            builder.binaries(sync=True)
        self.assertEqual(destination.read_bytes(), self.binary)

    def test_missing_source_binaries_are_reported_before_packaging(self):
        # Preflight must list every unpulled Source binary at once, before
        # any sync/copy happens, instead of failing on the first one.
        (builder.PACKAGE / "ss/binaries.list").write_text("hysteria\nbase64_encode\n")
        (builder.PACKAGE / "bin/base64_encode").write_bytes(self.binary)
        self.source.unlink()
        with self.assertRaisesRegex(
                ValueError, r"Source binaries not pulled yet \(2 missing: base64_encode, hysteria\)"):
            builder.binaries(sync=True)
        self.assertEqual((builder.PACKAGE / "bin/hysteria").read_bytes(), self.binary)
        self.assertEqual((builder.PACKAGE / "bin/base64_encode").read_bytes(), self.binary)
        # Pulling the missing folders makes the same call pass.
        self.source.write_bytes(self.binary)
        (builder.SOURCE / "shadowsocks/bin/base64_encode").write_bytes(self.binary)
        rows = builder.binaries(sync=True)["binaries"]
        self.assertEqual([row["name"] for row in rows], ["base64_encode", "hysteria"])

    def test_source_legacy_and_new_binaries_are_not_redistributed(self):
        for name in ("haproxy", "udp2raw", "speederv1", "speederv2", "client_linux_arm5", "koolgame", "pdu", "new-tool"):
            (builder.SOURCE / "shadowsocks/bin" / name).write_bytes(self.binary)
        with redirect_stdout(io.StringIO()):
            manifest = builder.binaries(sync=True)
        self.assertEqual([row["name"] for row in manifest["binaries"]], ["hysteria"])
        self.assertEqual([path.name for path in (builder.PACKAGE / "bin").iterdir()], ["hysteria"])

    def test_unlisted_binary_is_rejected_even_when_present_in_source(self):
        (builder.SOURCE / "shadowsocks/bin/haproxy").write_bytes(self.binary)
        (builder.PACKAGE / "bin/haproxy").write_bytes(self.binary)
        with self.assertRaisesRegex(ValueError, "not in binaries.list"):
            builder.binaries(sync=True)

    def test_retired_scripts_and_pages_cannot_reenter_archive(self):
        manifest = builder.binaries()
        for relative in builder.RETIRED_FILES:
            with self.subTest(relative=relative):
                retired = builder.PACKAGE / relative
                retired.parent.mkdir(parents=True, exist_ok=True)
                retired.write_bytes(b"retired\n")
                output = self.root / "bad.tar.gz"
                with self.assertRaisesRegex(ValueError, "Retired feature file"):
                    builder.build(output, manifest)
                self.assertFalse(output.exists())
                retired.unlink()

    def test_distribution_list_rejects_duplicates_and_paths(self):
        for contents in ("", "hysteria\nhysteria\n", "../hysteria\n", "hysteria\n# comment\n"):
            (builder.PACKAGE / "ss/binaries.list").write_text(contents)
            with self.assertRaisesRegex(ValueError, "Invalid binary distribution list"):
                builder.binaries()

    def test_wrong_architecture_is_rejected(self):
        data = bytearray(self.binary)
        struct.pack_into("<H", data, 18, 62)  # x86-64
        self.source.write_bytes(data)
        self.source.parent.joinpath("md5sum.txt").unlink()
        with self.assertRaisesRegex(ValueError, "ARM ELF"):
            builder.binaries(sync=True)

    def test_shell_crlf_is_rejected(self):
        (builder.PACKAGE / "install.sh").write_bytes(b"#!/bin/sh\r\necho test\r\n")
        with self.assertRaisesRegex(ValueError, "requires LF"):
            builder.build(self.root / "bad.tar.gz", builder.binaries())

    def test_output_cannot_overwrite_source_or_package(self):
        for tree in (builder.PACKAGE, builder.SOURCE):
            with self.assertRaisesRegex(ValueError, "outside"):
                builder.build(tree / "bad.tar.gz", builder.binaries())

    def test_versioned_alias_binary_resolves_source_name(self):
        (builder.PACKAGE / "ss/binaries.list").write_text("hysteria\nss-curl\n")
        curl_src = builder.SOURCE / "380_armv5/curl/v8.10.1/curl"
        curl_src.parent.mkdir(parents=True)
        curl_src.write_bytes(self.binary)
        curl_src.parent.parent.joinpath("latest.txt").write_text("v8.10.1\n")
        curl_src.parent.joinpath("md5sum.txt").write_text(
            hashlib.md5(self.binary).hexdigest() + "  curl\n")
        with redirect_stdout(io.StringIO()):
            manifest = builder.binaries(sync=True)
        self.assertEqual((builder.PACKAGE / "bin/ss-curl").read_bytes(), self.binary)
        rows = {row["name"]: row for row in manifest["binaries"]}
        self.assertEqual(rows["ss-curl"]["version"], "v8.10.1")
        self.assertEqual(rows["ss-curl"]["source"], "Source/v2ray_bin-main/380_armv5/curl/v8.10.1/curl")


if __name__ == "__main__":
    unittest.main()
