"""Replay the 2026-12-29 router dumps for chain order, counters, and runtime fields."""
import unittest

from xray_udp_support import (
    HY2_DUMP, XRAY_DUMP, chain_targets, dump_field, dump_rule_packets, parse_dump_chains,
)


class DumpReplayDetailTests(unittest.TestCase):
    def test_xray_dump_nat_output_and_dns_hook_order(self):
        chains = parse_dump_chains(XRAY_DUMP)
        self.assertEqual(chain_targets(chains["nat:PREROUTING"])[:2], ["SHADOWSOCKS", "SHADOWSOCKS_DNS_0"])
        self.assertEqual(chain_targets(chains["nat:OUTPUT"]), ["SHADOWSOCKS_OUT"])
        self.assertEqual(chain_targets(chains["nat:SHADOWSOCKS"]), ["RETURN", "RETURN", "SHADOWSOCKS_CHN"])
        self.assertGreater(dump_rule_packets(XRAY_DUMP, "nat:SHADOWSOCKS", "SHADOWSOCKS_CHN"), 1000)
        self.assertGreater(dump_rule_packets(XRAY_DUMP, "nat:PREROUTING", "SHADOWSOCKS_DNS_0"), 1000)

    def test_xray_dump_quic_allowed_mangle_has_no_udp443_return(self):
        chains = parse_dump_chains(XRAY_DUMP)
        self.assertEqual(chain_targets(chains["mangle:SHADOWSOCKS"]), ["RETURN", "RETURN", "SHADOWSOCKS_CHN"])
        self.assertNotIn("RETURN", chain_targets(chains["mangle:SHADOWSOCKS_CHN"]))
        self.assertGreater(dump_rule_packets(XRAY_DUMP, "mangle:PREROUTING", "SHADOWSOCKS", "dpt:443"), 1000)
        self.assertGreater(dump_rule_packets(XRAY_DUMP, "mangle:SHADOWSOCKS_CHN", "TPROXY", "! match-set chnroute"), 1000)

    def test_xray_dump_forward_established_precedes_mode_reject(self):
        chains = parse_dump_chains(XRAY_DUMP)
        fwd = chains["filter:SHADOWSOCKS_FWD"]
        established = next(i for i, row in enumerate(fwd) if "ESTABLISHED" in row)
        mode = next(i for i, row in enumerate(fwd) if "SHADOWSOCKS_FWD_CHN" in row)
        self.assertLess(established, mode)
        self.assertGreater(dump_rule_packets(XRAY_DUMP, "filter:SHADOWSOCKS_FWD", "RETURN", "ESTABLISHED"), 1000)
        self.assertEqual(dump_rule_packets(XRAY_DUMP, "filter:SHADOWSOCKS_FWD_CHN", "REJECT", "tcp-reset"), 133)

    def test_xray_dump_runtime_dns_quic_and_conntrack_fields(self):
        text = XRAY_DUMP.read_text(encoding="utf-8")
        self.assertEqual(dump_field(XRAY_DUMP, "ss_runtime_udp_state"), "quic")
        self.assertEqual(dump_field(XRAY_DUMP, "ss_runtime_quic_policy"), "quic_allowed")
        self.assertIn("UDP timeout=30s, stream=180s", text)
        self.assertIn("flow=[xtls-rprx-vision]", text)
        self.assertIn("udp_flow=[xtls-rprx-vision-udp443]", text)
        self.assertIn("dns2socks", text)

    def test_hy2_dump_has_tcp_path_but_no_mangle_tproxy_section(self):
        chains = parse_dump_chains(HY2_DUMP)
        self.assertIn("nat:SHADOWSOCKS_CHN", chains)
        self.assertFalse(any(key.startswith("mangle:") for key in chains))
        self.assertEqual(dump_field(HY2_DUMP, "ss_runtime_udp_state"), "off")
        self.assertGreater(dump_rule_packets(HY2_DUMP, "filter:SHADOWSOCKS_FWD_CHN", "REJECT", "udp dpt:443"), 0)
        self.assertEqual(dump_rule_packets(HY2_DUMP, "filter:SHADOWSOCKS_FWD_CHN", "REJECT", "tcp-reset"), 2)


if __name__ == "__main__":
    unittest.main(verbosity=2)
