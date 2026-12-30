"""Batch-1 guards: VLESS xudp, empty SNI, IPv6 rejection, loose UUID."""
import json
from pathlib import Path
import tempfile
import unittest

from xray_udp_support import write_manual_config, xray_test_config


class Batch1XrayGuardTests(unittest.TestCase):
    def generate(self, extra=None, **kwargs):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        path = Path(folder.name) / "v2ray.json"
        config = write_manual_config(path, extra=extra, **kwargs)
        return path, config

    def user(self, config, index=0):
        return config["outbounds"][index]["settings"]["vnext"][0]["users"][0]

    def assert_xray_ok(self, path):
        result = xray_test_config(path)
        if result is None:
            self.skipTest("packaged ARM Xray requires qemu-arm/qemu-arm-static")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Configuration OK", result.stdout)

    def test_vless_xudp_is_written_on_primary_and_quic_clone(self):
        path, config = self.generate(quic_auto="1")
        self.assertEqual(self.user(config)["packetEncoding"], "xudp")
        self.assertEqual(self.user(config, 1)["packetEncoding"], "xudp")
        self.assert_xray_ok(path)

    def test_vless_mux_without_flow_does_not_write_xudp(self):
        path, config = self.generate(extra={
            "ss_basic_v2ray_network_security": "tls",
            "ss_basic_v2ray_network_flow": "",
            "ss_basic_v2ray_mux_enable": "1",
        }, quic_auto="0")
        self.assertTrue(config["outbounds"][0]["mux"]["enabled"])
        self.assertNotIn("packetEncoding", self.user(config))
        self.assert_xray_ok(path)

    def test_vmess_does_not_get_packet_encoding(self):
        import shlex
        import subprocess
        from xray_udp_support import HELPER, VLESS_REALITY, packaged_jq_prefix

        values = dict(VLESS_REALITY)
        values.update({
            "ss_basic_v2ray_protocol": "vmess",
            "ss_basic_v2ray_network_security": "tls",
            "ss_basic_v2ray_network_flow": "",
        })
        script = packaged_jq_prefix() + f". {shlex.quote(str(HELPER))}\n"
        script += "echo_date(){ echo \"$*\" >&2; }\n"
        script += "\n".join(f"{k}={shlex.quote(str(v))}" for k, v in values.items()) + "\n"
        script += "ss_xray_outbounds vmess\n"
        result = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        user = json.loads(result.stdout)[0]["settings"]["vnext"][0]["users"][0]
        self.assertNotIn("packetEncoding", user)

    def test_empty_reality_sni_is_rejected(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        with self.assertRaises(AssertionError) as caught:
            write_manual_config(Path(folder.name) / "bad.json", extra={"ss_basic_v2ray_network_tlshost": ""})
        self.assertIn("SNI", str(caught.exception))

    def test_ipv6_server_is_rejected(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        for server in ("2001:db8::1", "[2001:db8::1]"):
            with self.subTest(server=server):
                with self.assertRaises(AssertionError) as caught:
                    write_manual_config(Path(folder.name) / "bad.json", extra={"ss_basic_server": server})
                self.assertIn("IPv6", str(caught.exception))

    def test_nonstandard_uuid_still_passes_generator_and_xray(self):
        path, config = self.generate(extra={"ss_basic_v2ray_uuid": "not-a-uuid"}, quic_auto="0")
        self.assertEqual(self.user(config)["id"], "not-a-uuid")
        self.assert_xray_ok(path)

    def test_custom_json_keeps_user_packet_encoding_and_adds_xudp_when_missing(self):
        from xray_udp_support import HELPER, packaged_jq_prefix
        import shlex
        import subprocess

        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        raw = Path(folder.name) / "raw.json"
        out = Path(folder.name) / "out.json"
        raw.write_text(json.dumps({
            "outbounds": [{
                "tag": "proxy",
                "protocol": "vless",
                "settings": {"vnext": [{"address": "node.example", "port": 443, "users": [
                    {"id": "not-a-uuid", "encryption": "none", "flow": "xtls-rprx-vision", "packetEncoding": "packetaddr"}
                ]}]},
                "streamSettings": {"network": "tcp", "security": "reality", "realitySettings": {
                    "serverName": "www.apple.com", "fingerprint": "chrome",
                    "publicKey": "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA", "shortId": "a1b2"
                }},
            }]
        }), encoding="utf-8")
        script = packaged_jq_prefix() + f". {shlex.quote(str(HELPER))}\n"
        script += "echo_date(){ echo \"$*\" >&2; }\n"
        script += f"ss_xray_write_custom {shlex.quote(str(raw))} {shlex.quote(str(out))} 23456 1 1 '' 1 23461 23462\n"
        result = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        config = json.loads(out.read_text(encoding="utf-8"))
        self.assertEqual(self.user(config)["packetEncoding"], "packetaddr")
        self.assertEqual(self.user(config, 1)["packetEncoding"], "packetaddr")
        self.assert_xray_ok(out)


if __name__ == "__main__":
    unittest.main()
