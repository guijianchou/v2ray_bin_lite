"""Xray VLESS+Reality config generation, UDP/QUIC inbounds, and packaged-core validation."""
import json
from pathlib import Path
import tempfile
import unittest

from xray_udp_support import (
    VLESS_REALITY, packaged_xray_command, write_manual_config, xray_test_config,
)


class XrayVlessRealityUdpTests(unittest.TestCase):
    def generate(self, **kwargs):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        path = Path(folder.name) / "v2ray.json"
        config = write_manual_config(path, **kwargs)
        return path, config

    def assert_xray_ok(self, path):
        result = xray_test_config(path)
        if result is None:
            self.skipTest("packaged ARM Xray requires qemu-arm/qemu-arm-static")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Configuration OK", result.stdout)

    def test_manual_reality_vision_quic_auto_builds_dual_outbound_and_udp_inbounds(self):
        path, config = self.generate(udp="1", dns="", quic_auto="1")
        tags = [item["tag"] for item in config["outbounds"]]
        self.assertEqual(tags, ["agentout", "agentout-udp"])
        tcp = config["outbounds"][0]
        udp = config["outbounds"][1]
        self.assertEqual(tcp["protocol"], "vless")
        self.assertEqual(tcp["streamSettings"]["security"], "reality")
        self.assertEqual(tcp["streamSettings"]["realitySettings"]["publicKey"], VLESS_REALITY["ss_basic_xray_publicKey"])
        self.assertEqual(tcp["settings"]["vnext"][0]["users"][0]["flow"], "xtls-rprx-vision")
        self.assertEqual(udp["settings"]["vnext"][0]["users"][0]["flow"], "xtls-rprx-vision-udp443")
        self.assertEqual(udp["streamSettings"]["security"], "reality")
        inbounds = {item["tag"]: item for item in config["inbounds"]}
        self.assertEqual(inbounds["in-redir"]["streamSettings"]["sockopt"]["tproxy"], "redirect")
        self.assertEqual(inbounds["in-redir"]["settings"]["network"], "tcp")
        self.assertEqual(inbounds["in-tproxy"]["streamSettings"]["sockopt"]["tproxy"], "tproxy")
        self.assertEqual(inbounds["in-tproxy"]["settings"]["network"], "udp")
        self.assertEqual(inbounds["in-tproxy"]["port"], 3333)
        self.assertTrue(inbounds["in-redir"]["sniffing"]["enabled"])
        self.assertEqual(inbounds["in-quic-probe-1"]["listen"], "127.0.0.1")
        self.assertEqual(inbounds["in-quic-probe-2"]["settings"]["network"], "udp")
        self.assertEqual(config["routing"]["rules"][0]["outboundTag"], "agentout-udp")
        self.assertEqual(
            config["routing"]["rules"][0]["inboundTag"],
            ["in-tproxy", "in-quic-probe-1", "in-quic-probe-2"],
        )
        self.assertEqual(config["policy"]["levels"]["0"]["handshake"], 4)
        self.assertEqual(config["policy"]["levels"]["0"]["connIdle"], 180)
        self.assert_xray_ok(path)

    def test_quic_auto_off_keeps_plain_vision_without_udp_outbound(self):
        path, config = self.generate(udp="1", quic_auto="0")
        self.assertEqual([item["tag"] for item in config["outbounds"]], ["agentout"])
        self.assertEqual(config["outbounds"][0]["settings"]["vnext"][0]["users"][0]["flow"], "xtls-rprx-vision")
        tags = {item["tag"] for item in config["inbounds"]}
        self.assertIn("in-tproxy", tags)
        self.assertNotIn("in-quic-probe-1", tags)
        self.assertNotIn("routing", config)
        self.assert_xray_ok(path)

    def test_udp_tier_off_omits_tproxy_inbound(self):
        path, config = self.generate(udp="0", quic_auto="1")
        tags = {item["tag"] for item in config["inbounds"]}
        self.assertIn("in-redir", tags)
        self.assertNotIn("in-tproxy", tags)
        self.assertNotIn("in-quic-probe-1", tags)
        self.assertEqual([item["tag"] for item in config["outbounds"]], ["agentout"])
        self.assert_xray_ok(path)

    def test_v2ray_dns_inbound_is_loopback_udp_dns(self):
        path, config = self.generate(udp="1", dns="7913", quic_auto="1", socks="")
        inbounds = {item["tag"]: item for item in config["inbounds"]}
        self.assertNotIn("in-socks", inbounds)
        dns = inbounds["in-dns"]
        self.assertEqual(dns["listen"], "127.0.0.1")
        self.assertEqual(dns["port"], 7913)
        self.assertEqual(dns["settings"], {"address": "8.8.8.8", "port": 53, "network": "udp"})
        self.assert_xray_ok(path)

    def test_reality_rejects_websocket_and_short_public_key(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        path = Path(folder.name) / "bad.json"
        with self.assertRaises(AssertionError):
            write_manual_config(path, extra={"ss_basic_v2ray_network": "ws"})
        with self.assertRaises(AssertionError):
            write_manual_config(path, extra={"ss_basic_xray_publicKey": "short"})

    def test_dump_xray_summary_matches_generated_vision_reality_shape(self):
        dump = (Path(__file__).resolve().parent / "fixtures/status_xray_chn_quic_20261229.txt").read_text(encoding="utf-8")
        self.assertIn("protocol=[vless]", dump)
        self.assertIn("security=[reality]", dump)
        self.assertIn("flow=[xtls-rprx-vision]", dump)
        self.assertIn("udp_flow=[xtls-rprx-vision-udp443]", dump)
        self.assertIn("sniffing=[on]", dump)
        _, config = self.generate()
        self.assertEqual(config["outbounds"][0]["protocol"], "vless")
        self.assertEqual(config["outbounds"][0]["streamSettings"]["security"], "reality")
        self.assertEqual(config["outbounds"][1]["settings"]["vnext"][0]["users"][0]["flow"], "xtls-rprx-vision-udp443")

    def test_packaged_xray_is_runnable_under_qemu_when_available(self):
        command = packaged_xray_command()
        if not command:
            self.skipTest("packaged ARM Xray requires qemu-arm/qemu-arm-static")
        import subprocess
        result = subprocess.run(command + ["version"], text=True, capture_output=True, timeout=20)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Xray 26.6.1", result.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
