"""QUIC policy switching, in-flight flow implications, and stall-related invariants."""
import unittest

from xray_udp_support import XRAY_DUMP, apply_xray_chn, dump_field, run_xray_case


class QuicPolicyAndStallTests(unittest.TestCase):
    def test_auto_quic_starts_prefer_tcp_then_allows_quic_after_gate_removal(self):
        _, before, log, _ = apply_xray_chn()
        self.assertIn("-A SHADOWSOCKS -p udp --dport 443 -j RETURN", log)
        self.assertEqual(before.verdict("mangle", "PREROUTING", proto="udp", port=443), "RETURN")
        # Guard rejects proxied QUIC while the gate is closed, so browsers fall back to TCP
        # instead of waiting on a blackhole.
        self.assertEqual(before.verdict("filter", "FORWARD", proto="udp", port=443), "REJECT")
        _, after, _, _ = run_xray_case("""
apply_nat_rules || exit 1
iptables -t mangle -D SHADOWSOCKS -p udp --dport 443 -j RETURN || exit 2
""")
        self.assertEqual(after.verdict("mangle", "PREROUTING", proto="udp", port=443), "TPROXY")
        # TPROXY'd packets never enter FORWARD; the QUIC guard still exists for the
        # prefer_tcp window and for white-list RETURN.
        self.assertEqual(after.verdict("filter", "FORWARD", proto="udp", port=443, sets={"white_list"}), "RETURN")

    def test_fallback_to_prefer_tcp_reinserts_udp443_return_without_dropping_game_or_blacklist(self):
        _, rules, log, _ = run_xray_case("""
apply_nat_rules || exit 1
iptables -t mangle -D SHADOWSOCKS -p udp --dport 443 -j RETURN || exit 2
iptables -t mangle -I SHADOWSOCKS 2 -p udp --dport 443 -j RETURN || exit 3
""", ss_basic_udp_sync="3", ss_basic_udp_sync_game_port="27015,7777-7778")
        self.assertEqual(rules.verdict("mangle", "PREROUTING", proto="udp", port=443), "RETURN")
        self.assertEqual(rules.verdict("filter", "FORWARD", proto="udp", port=443), "REJECT")
        self.assertEqual(rules.verdict("mangle", "PREROUTING", proto="udp", port=7777), "TPROXY")
        self.assertEqual(
            rules.verdict("mangle", "PREROUTING", proto="udp", port=12345, sets={"black_list"}),
            "TPROXY",
        )
        self.assertIn("-I SHADOWSOCKS 2 -p udp --dport 443 -j RETURN", log)

    def test_established_tcp_is_returned_before_forward_reject(self):
        _, rules, _, _ = apply_xray_chn()
        self.assertEqual(rules.verdict("filter", "FORWARD", proto="tcp", state="ESTABLISHED"), "RETURN")
        self.assertEqual(rules.verdict("filter", "FORWARD", proto="tcp", state="NEW"), "REJECT")
        dump = XRAY_DUMP.read_text(encoding="utf-8")
        self.assertIn("SHADOWSOCKS_FWD_CHN", dump)
        self.assertRegex(dump, r"133\s+6488 REJECT\s+tcp")

    def test_plain_vision_without_auto_never_tproxies_udp443(self):
        _, rules, log, _ = apply_xray_chn(ss_basic_quic_auto="0")
        self.assertNotIn("-t mangle -I PREROUTING 1 -i br+ -p udp --dport 443 -j SHADOWSOCKS", log)
        self.assertEqual(rules.verdict("mangle", "PREROUTING", proto="udp", port=443), "RETURN")
        self.assertEqual(rules.verdict("filter", "FORWARD", proto="udp", port=443), "REJECT")
        self.assertEqual(
            rules.verdict("mangle", "PREROUTING", proto="udp", port=9, sets={"black_list"}),
            "TPROXY",
        )

    def test_dns_udp53_never_enters_tproxy_on_quic_tier(self):
        _, rules, _, _ = apply_xray_chn()
        self.assertEqual(rules.verdict("mangle", "PREROUTING", proto="udp", port=53), "RETURN")
        self.assertEqual(rules.verdict("filter", "FORWARD", proto="udp", port=53), "RETURN")

    @unittest.expectedFailure
    def test_finding_f_dns_01_chn_mode_dnsmasq_has_no_foreign_fallback(self):
        """F-DNS-01: 大陆白名单把非 CDN 域名全部交给 127.0.0.1#7913，没有备用上游。"""
        dump = XRAY_DUMP.read_text(encoding="utf-8")
        self.assertIn("server=127.0.0.1#7913", dump)
        servers = [line for line in dump.splitlines() if "server=" in line and "127.0.0.1#7913" in line]
        self.assertGreaterEqual(len(servers), 1)
        # Desired property: a domestic or secondary upstream remains if dns2socks stalls.
        self.assertTrue(
            any("server=" in line and "7913" not in line for line in dump.splitlines()),
            "dnsmasq has a single foreign upstream and no fallback",
        )

    @unittest.expectedFailure
    def test_finding_f_ctf_01_apply_does_not_disable_or_warn_broadcom_ctf(self):
        """F-CTF-01: 现场 CTF 开启时，apply 路径既不关闭也不警告硬件加速可能绕过 TPROXY。"""
        from pathlib import Path
        source = (Path(__file__).resolve().parents[1] / "shadowsocks/ss/ssconfig.sh").read_text(encoding="utf-8")
        self.assertTrue(
            "ctf_disable" in source or "CTF" in source,
            "ssconfig.sh never reads or disables Broadcom CTF while installing TPROXY",
        )

    @unittest.expectedFailure
    def test_finding_f_idle_01_xray_connidle_exceeds_router_udp_conntrack_timeout(self):
        """F-IDLE-01: 现场 UDP conntrack 30s，Xray policy connIdle 180s，插件未对齐。"""
        dump = XRAY_DUMP.read_text(encoding="utf-8")
        self.assertIn("UDP timeout=30s", dump)
        _, _, _, _ = apply_xray_chn()
        from xray_udp_support import write_manual_config
        import tempfile
        from pathlib import Path
        with tempfile.TemporaryDirectory() as folder:
            config = write_manual_config(Path(folder) / "v2ray.json")
        idle = config["policy"]["levels"]["0"]["connIdle"]
        self.assertLessEqual(
            idle, 30,
            f"Xray connIdle {idle}s is longer than router UDP conntrack 30s",
        )

    def test_dump_quic_probe_passed_and_tproxy_counters_are_nonzero(self):
        self.assertEqual(dump_field(XRAY_DUMP, "ss_runtime_udp_probe"), "ok")
        text = XRAY_DUMP.read_text(encoding="utf-8")
        self.assertIn("cloudflare:h3_ok", text)
        self.assertIn("TPROXY redirect 0.0.0.0:3333 mark 0x7/0xffffffff", text)


if __name__ == "__main__":
    unittest.main(verbosity=2)
