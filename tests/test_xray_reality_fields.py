"""VLESS+Reality field combinations, generator boundaries, and packaged xray -test."""
import json
from pathlib import Path
import tempfile
import unittest

from xray_udp_support import write_manual_config, xray_test_config


PUBKEY = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"


class XrayRealityFieldTests(unittest.TestCase):
    def generate(self, extra=None, **kwargs):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        path = Path(folder.name) / "v2ray.json"
        config = write_manual_config(path, extra=extra, **kwargs)
        return path, config

    def outbound(self, config):
        return config["outbounds"][0]

    def reality(self, config):
        return self.outbound(config)["streamSettings"]["realitySettings"]

    def user(self, config):
        return self.outbound(config)["settings"]["vnext"][0]["users"][0]

    def assert_xray_ok(self, path):
        result = xray_test_config(path)
        if result is None:
            self.skipTest("packaged ARM Xray requires qemu-arm/qemu-arm-static")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Configuration OK", result.stdout)

    def test_valid_boundary_fields_generate_and_pass_xray_test(self):
        cases = [
            {"ss_basic_xray_shortId": ""},
            {"ss_basic_xray_shortId": "0123456789abcdef"},
            {"ss_basic_fingerprint": "firefox"},
            {"ss_basic_fingerprint": ""},
            {"ss_basic_v2ray_network_flow": "xtls-rprx-vision-udp443"},
            {"ss_basic_v2ray_network_flow": ""},
            {"ss_basic_port": "1"},
            {"ss_basic_port": "65535"},
            {"ss_basic_server": "  node.example  "},
            {"ss_basic_v2ray_network_tlshost": "  www.apple.com  "},
            {"ss_basic_v2ray_network": "grpc", "ss_basic_v2ray_serviceName": "GunService"},
        ]
        for extra in cases:
            with self.subTest(extra=extra):
                path, config = self.generate(extra=extra, quic_auto="0")
                self.assertEqual(self.reality(config)["publicKey"], PUBKEY)
                self.assertEqual(self.reality(config)["spiderX"], "")
                self.assert_xray_ok(path)

    def test_invalid_reality_fields_are_rejected_by_generator(self):
        for extra in (
            {"ss_basic_xray_publicKey": ""},
            {"ss_basic_xray_publicKey": "short"},
            {"ss_basic_xray_publicKey": "A" * 42},
            {"ss_basic_xray_publicKey": "A" * 44},
            {"ss_basic_xray_shortId": "abc"},
            {"ss_basic_xray_shortId": "0123456789abcdef00"},
            {"ss_basic_xray_shortId": "a1b2,c3d4"},
            {"ss_basic_xray_shortId": "zzzz"},
            {"ss_basic_port": "0"},
            {"ss_basic_port": "65536"},
            {"ss_basic_port": "0443"},
            {"ss_basic_server": ""},
            {"ss_basic_v2ray_uuid": ""},
            {"ss_basic_v2ray_network": "ws"},
            {"ss_basic_v2ray_headtype_tcp": "http"},
        ):
            with self.subTest(extra=extra):
                folder = tempfile.TemporaryDirectory()
                self.addCleanup(folder.cleanup)
                with self.assertRaises(AssertionError):
                    write_manual_config(Path(folder.name) / "bad.json", extra=extra)

    def test_mux_is_forced_off_when_vision_flow_is_set(self):
        _, config = self.generate(extra={"ss_basic_v2ray_mux_enable": "1"}, quic_auto="0")
        self.assertEqual(self.outbound(config)["mux"]["enabled"], False)
        self.assertEqual(self.user(config)["flow"], "xtls-rprx-vision")

    def test_grpc_reality_strips_vision_flow(self):
        _, config = self.generate(
            extra={"ss_basic_v2ray_network": "grpc", "ss_basic_v2ray_serviceName": "GunService"},
            quic_auto="0",
        )
        self.assertNotIn("flow", self.user(config))
        self.assertEqual(self.outbound(config)["streamSettings"]["network"], "grpc")

    def test_quic_auto_clones_udp_outbound_for_vision_udp443_input_flow(self):
        path, config = self.generate(
            extra={"ss_basic_v2ray_network_flow": "xtls-rprx-vision-udp443"},
            quic_auto="1", udp="1",
        )
        self.assertEqual([o["tag"] for o in config["outbounds"]], ["agentout", "agentout-udp"])
        self.assertEqual(self.user(config)["flow"], "xtls-rprx-vision-udp443")
        self.assertEqual(config["outbounds"][1]["settings"]["vnext"][0]["users"][0]["flow"], "xtls-rprx-vision-udp443")
        self.assert_xray_ok(path)

    def test_node_switch_rewrites_server_uuid_and_sni(self):
        _, first = self.generate(quic_auto="0")
        _, second = self.generate(extra={
            "ss_basic_server": "other.example",
            "ss_basic_v2ray_uuid": "22222222-2222-4222-8222-222222222222",
            "ss_basic_v2ray_network_tlshost": "www.microsoft.com",
            "ss_basic_port": "8443",
        }, quic_auto="0")
        self.assertEqual(first["outbounds"][0]["settings"]["vnext"][0]["address"], "node.example")
        dest = second["outbounds"][0]["settings"]["vnext"][0]
        self.assertEqual(dest["address"], "other.example")
        self.assertEqual(dest["port"], 8443)
        self.assertEqual(dest["users"][0]["id"], "22222222-2222-4222-8222-222222222222")
        self.assertEqual(second["outbounds"][0]["streamSettings"]["realitySettings"]["serverName"], "www.microsoft.com")

    def test_repeated_generation_is_stable(self):
        _, first = self.generate(quic_auto="1")
        _, second = self.generate(quic_auto="1")
        self.assertEqual(first, second)

    def test_policy_timeouts_are_emitted(self):
        _, config = self.generate(quic_auto="0")
        level = config["policy"]["levels"]["0"]
        self.assertEqual(level["handshake"], 4)
        self.assertEqual(level["connIdle"], 180)
        self.assertEqual(level["uplinkOnly"], 1)
        self.assertEqual(level["downlinkOnly"], 2)

    @unittest.expectedFailure
    def test_finding_f_fp_01_reality_fingerprint_none_fails_xray_test(self):
        """F-FP-01: Reality 把 fingerprint=none 原样写入，包内 Xray 拒绝加载。"""
        path, config = self.generate(extra={"ss_basic_fingerprint": "none"}, quic_auto="0")
        self.assertEqual(self.reality(config)["fingerprint"], "none")
        result = xray_test_config(path)
        if result is None:
            self.skipTest("packaged ARM Xray requires qemu-arm/qemu-arm-static")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    @unittest.expectedFailure
    def test_finding_f_sni_01_empty_reality_servername_is_accepted(self):
        """F-SNI-01: Reality serverName 为空时生成器仍写出配置，且 xray -test 通过。"""
        path, config = self.generate(extra={"ss_basic_v2ray_network_tlshost": ""}, quic_auto="0")
        self.assertEqual(self.reality(config)["serverName"], "")
        self.assert_xray_ok(path)
        self.fail("empty Reality serverName should be rejected before apply")

    @unittest.expectedFailure
    def test_finding_f_uuid_01_invalid_uuid_is_accepted(self):
        """F-UUID-01: 非法 UUID 未被生成器拒绝，xray -test 也通过。"""
        path, config = self.generate(extra={"ss_basic_v2ray_uuid": "not-a-uuid"}, quic_auto="0")
        self.assertEqual(self.user(config)["id"], "not-a-uuid")
        self.assert_xray_ok(path)
        self.fail("invalid VLESS UUID should be rejected")

    @unittest.expectedFailure
    def test_finding_f_ipv6_01_ipv6_server_is_accepted_on_ipv4_only_plugin(self):
        """F-IPV6-01: 插件声明仅 IPv4，但生成器接受 IPv6 节点地址。"""
        path, config = self.generate(extra={"ss_basic_server": "2001:db8::1"}, quic_auto="0")
        self.assertEqual(config["outbounds"][0]["settings"]["vnext"][0]["address"], "2001:db8::1")
        self.assert_xray_ok(path)
        self.fail("IPv6 node address should be rejected on the IPv4-only plugin")

    @unittest.expectedFailure
    def test_finding_f_pkt_01_generated_user_has_no_packet_encoding(self):
        """F-PKT-01: 生成的 VLESS 用户没有 packetEncoding/xudp 字段。"""
        _, config = self.generate(quic_auto="1")
        self.assertIn("packetEncoding", self.user(config))


if __name__ == "__main__":
    unittest.main(verbosity=2)
