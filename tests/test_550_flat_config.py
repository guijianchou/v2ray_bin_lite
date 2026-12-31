"""5.5.0 flat settings: manual generation, legacy custom JSON auto-conversion
(vnext/servers -> flat), allowInsecure stripping, Xray v26.12.31 acceptance."""
import json
import shlex
import subprocess
import tempfile
import unittest
from pathlib import Path

from xray_udp_support import HELPER, packaged_jq_prefix, write_manual_config, xray_test_config


def write_custom(raw_obj, tmp):
    raw = Path(tmp) / "raw.json"
    out = Path(tmp) / "out.json"
    raw.write_text(json.dumps(raw_obj), encoding="utf-8")
    script = packaged_jq_prefix() + f". {shlex.quote(str(HELPER))}\n"
    script += "echo_date(){ echo \"$*\" >&2; }\nss_basic_xray_sniffing=0\n"
    script += f"ss_xray_write_custom {shlex.quote(str(raw))} {shlex.quote(str(out))} 23456 1 1 '' 0\n"
    result = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=30)
    if result.returncode:
        raise AssertionError(result.stderr + result.stdout)
    return out, json.loads(out.read_text(encoding="utf-8"))


class Flat550Tests(unittest.TestCase):
    def assert_xray_ok(self, path):
        result = xray_test_config(path)
        if result is None:
            self.skipTest("packaged ARM Xray requires qemu-arm/qemu-arm-static")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Configuration OK", result.stdout)

    def test_manual_vless_reality_generates_flat_and_passes_xray(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "v2ray.json"
            cfg = write_manual_config(out, quic_auto="1")
            for ob in cfg["outbounds"][:2]:
                self.assertNotIn("vnext", ob["settings"])
                self.assertIn("address", ob["settings"])
                self.assertIn("id", ob["settings"])
            self.assertEqual(cfg["outbounds"][1]["settings"]["flow"], "xtls-rprx-vision-udp443")
            self.assert_xray_ok(out)

    def test_legacy_vnext_custom_json_auto_converts_to_flat(self):
        with tempfile.TemporaryDirectory() as tmp:
            out, cfg = write_custom({"outbounds": [{
                "tag": "proxy", "protocol": "vless",
                "settings": {"vnext": [{"address": "node.example", "port": 443, "users": [
                    {"id": "11111111-1111-4111-8111-111111111111", "encryption": "none",
                     "flow": "xtls-rprx-vision", "packetEncoding": "xudp"}]}]},
                "streamSettings": {"network": "tcp", "security": "reality",
                                   "realitySettings": {"serverName": "www.example.com",
                                                       "fingerprint": "chrome",
                                                       "publicKey": "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
                                                       "shortId": "0123abcd"}},
            }]}, tmp)
            s = cfg["outbounds"][0]["settings"]
            self.assertNotIn("vnext", s)
            self.assertEqual(s["address"], "node.example")
            self.assertEqual(s["flow"], "xtls-rprx-vision")
            self.assertNotIn("packetEncoding", s)
            self.assert_xray_ok(out)

    def test_legacy_servers_custom_json_auto_converts_and_strips_allow_insecure(self):
        with tempfile.TemporaryDirectory() as tmp:
            out, cfg = write_custom({"outbounds": [{
                "tag": "proxy", "protocol": "trojan",
                "settings": {"servers": [{"address": "node.example", "port": 443, "password": "secret"}]},
                "streamSettings": {"network": "tcp", "security": "tls",
                                   "tlsSettings": {"serverName": "node.example", "allowInsecure": True}},
            }]}, tmp)
            s = cfg["outbounds"][0]["settings"]
            self.assertNotIn("servers", s)
            self.assertEqual(s["password"], "secret")
            self.assertNotIn("allowInsecure", cfg["outbounds"][0]["streamSettings"]["tlsSettings"])
            self.assert_xray_ok(out)

    def test_flat_custom_json_unchanged(self):
        with tempfile.TemporaryDirectory() as tmp:
            out, cfg = write_custom({"outbounds": [{
                "tag": "proxy", "protocol": "vless",
                "settings": {"address": "node.example", "port": 443,
                             "id": "11111111-1111-4111-8111-111111111111", "encryption": "none"},
                "streamSettings": {"network": "tcp", "security": "none"},
            }]}, tmp)
            self.assertEqual(cfg["outbounds"][0]["settings"]["address"], "node.example")
            self.assert_xray_ok(out)


if __name__ == "__main__":
    unittest.main()
