"""大陆白名单 + Xray QUIC path: apply, dump fixtures, idempotent teardown."""
import unittest

from test_546_udp_guard import STOP_STUBS
from xray_udp_support import (
    HY2_DUMP, XRAY_DUMP, apply_xray_chn, chain_targets, dump_field,
    parse_dump_chains, run_xray_case,
)


class UdpChnApplyTeardownTests(unittest.TestCase):
    def test_xray_dump_runtime_fields_match_owner_session(self):
        self.assertEqual(dump_field(XRAY_DUMP, "ss_runtime_udp_state"), "quic")
        self.assertEqual(dump_field(XRAY_DUMP, "ss_runtime_quic_policy"), "quic_allowed")
        self.assertEqual(dump_field(XRAY_DUMP, "ss_runtime_quic_state"), "passed")
        self.assertEqual(dump_field(XRAY_DUMP, "ss_runtime_dns_state"), "default")
        text = XRAY_DUMP.read_text(encoding="utf-8")
        self.assertIn("大陆白名单模式", text)
        self.assertIn("dns2socks", text)
        self.assertIn("server=127.0.0.1#7913", text)
        self.assertIn("UDP timeout=30s", text)
        self.assertIn("ctf_disable=[0]", text)
        self.assertIn("100:\tfrom all fwmark 0x7 lookup 310", text)

    def test_generated_chn_nat_mangle_filter_match_xray_dump_shape(self):
        _, rules, log, _ = apply_xray_chn()
        dump = parse_dump_chains(XRAY_DUMP)
        self.assertEqual(
            chain_targets(dump["nat:SHADOWSOCKS"]),
            ["RETURN", "RETURN", "SHADOWSOCKS_CHN"],
        )
        self.assertEqual(
            chain_targets(dump["nat:SHADOWSOCKS_CHN"]),
            ["RETURN", "REDIRECT", "REDIRECT"],
        )
        self.assertEqual(rules.verdict("nat", "PREROUTING", proto="tcp"), "REDIRECT")
        self.assertEqual(rules.verdict("nat", "PREROUTING", proto="tcp", sets={"white_list"}), "RETURN")
        self.assertEqual(rules.verdict("nat", "PREROUTING", proto="tcp", sets={"chnroute"}), "RETURN")
        # Auto QUIC starts in prefer_tcp: UDP/443 is hooked, then RETURNed until the probe passes.
        self.assertIn("-I PREROUTING 1 -i br+ -p udp --dport 443 -j SHADOWSOCKS", log)
        self.assertIn("-A SHADOWSOCKS -p udp --dport 443 -j RETURN", log)
        self.assertEqual(rules.verdict("mangle", "PREROUTING", proto="udp", port=443), "RETURN")
        self.assertEqual(rules.verdict("mangle", "PREROUTING", proto="udp", port=53), "RETURN")
        self.assertEqual(
            rules.verdict("mangle", "PREROUTING", proto="udp", port=12345, sets={"black_list"}),
            "TPROXY",
        )
        self.assertEqual(rules.verdict("filter", "FORWARD", proto="tcp", port=22), "RETURN")
        self.assertEqual(rules.verdict("filter", "FORWARD", proto="tcp", state="ESTABLISHED"), "RETURN")
        self.assertEqual(rules.verdict("filter", "FORWARD", proto="tcp", sets={"chnroute"}), "RETURN")
        self.assertEqual(rules.verdict("filter", "FORWARD", proto="tcp"), "REJECT")
        self.assertIn("SHADOWSOCKS_QUIC_GUARD", "".join(log.splitlines()))
        dump_fwd = chain_targets(dump["filter:SHADOWSOCKS_FWD_CHN"])
        self.assertEqual(dump_fwd[:4], ["REJECT", "REJECT", "RETURN", "REJECT"])

    def test_quic_allowed_gate_removal_matches_dump_mangle_tproxy(self):
        out, rules, log, _ = run_xray_case("""
apply_nat_rules || exit 1
iptables -t mangle -D SHADOWSOCKS -p udp --dport 443 -j RETURN || exit 2
""")
        self.assertEqual(rules.verdict("mangle", "PREROUTING", proto="udp", port=443), "TPROXY")
        self.assertEqual(
            rules.verdict("mangle", "PREROUTING", proto="udp", port=443, sets={"chnroute"}),
            "RETURN",
        )
        dump = parse_dump_chains(XRAY_DUMP)
        self.assertEqual(
            chain_targets(dump["mangle:SHADOWSOCKS"]),
            ["RETURN", "RETURN", "SHADOWSOCKS_CHN"],
        )
        self.assertEqual(
            chain_targets(dump["mangle:SHADOWSOCKS_CHN"]),
            ["TPROXY", "TPROXY"],
        )
        self.assertIn("iptables -t mangle -D SHADOWSOCKS -p udp --dport 443 -j RETURN", log)

    def test_repeated_apply_without_flush_does_not_silently_duplicate_hooks(self):
        out, rules, _, state = run_xray_case("""
apply_nat_rules || exit 1
if apply_nat_rules; then echo SECOND=ok; else echo SECOND=fail; fi
""")
        self.assertIn("SECOND=fail", out)
        nat_hooks = [row for row in state["tables"]["nat"]["PREROUTING"] if "SHADOWSOCKS" in row]
        self.assertEqual(len(nat_hooks), 1, nat_hooks)

    def test_flush_then_reapply_is_idempotent_and_stop_removes_udp_path(self):
        out, rules, _, state = run_xray_case(STOP_STUBS + """
apply_nat_rules || exit 1
flush_nat || exit 2
apply_nat_rules || exit 3
flush_nat || exit 4
disable_ss || exit 5
printf 'CLEAN=%s\\n' "$?"
""")
        leftover_chains = []
        for table, chains in state["tables"].items():
            for name in chains:
                if name.startswith("SHADOWSOCKS") or name.startswith("SHADOWSOCKS_Q"):
                    leftover_chains.append(f"{table}:{name}")
        self.assertEqual(leftover_chains, [])
        for table in ("nat", "mangle", "filter"):
            for chain in ("PREROUTING", "OUTPUT", "FORWARD"):
                rows = state["tables"][table].get(chain, [])
                self.assertFalse(any("SHADOWSOCKS" in row or "SS_HOLD" in row for row in rows), rows)

    def test_hy2_dump_and_runtime_keep_transparent_udp_off(self):
        self.assertEqual(dump_field(HY2_DUMP, "ss_runtime_udp_state"), "off")
        self.assertEqual(dump_field(HY2_DUMP, "ss_runtime_quic_policy"), "unavailable")
        text = HY2_DUMP.read_text(encoding="utf-8")
        self.assertIn("Hysteria2 透明UDP（已下线，非故障）", text)
        self.assertNotIn("mangle表 PREROUTING", text)
        out, rules, log, state = run_xray_case(
            "apply_nat_rules || exit 1\nprintf 'SYNC=%s MANGLE=%s\\n' \"$ss_basic_udp_sync\" \"$mangle\"\n",
            ss_basic_type="4",
            ss_basic_trojan_binary="Hysteria2",
            ss_basic_udp_sync="3",
            ss_basic_quic_auto="1",
        )
        self.assertIn("SYNC=0", out)
        self.assertNotIn("-j TPROXY", log)
        self.assertFalse(any(name.startswith("SHADOWSOCKS") for name in state["tables"]["mangle"]))
        self.assertEqual(rules.verdict("nat", "PREROUTING", proto="tcp"), "REDIRECT")
        self.assertEqual(rules.verdict("filter", "FORWARD", proto="udp", port=443), "REJECT")

    def test_setup_and_clear_udp_route_are_idempotent(self):
        out, _, log, _ = run_xray_case("""
apply_nat_rules || exit 1
setup_udp_route || exit 2
setup_udp_route || exit 3
printf 'RULES1=%s\\nROUTES1=%s\\n' "$RULES" "$ROUTES"
clear_udp_route || exit 4
clear_udp_route || exit 5
printf 'RULES2=%s\\nROUTES2=%s\\n' "$RULES" "$ROUTES"
""")
        self.assertIn("RULES1=100: from all fwmark 0x7 lookup 310", out)
        self.assertIn("ROUTES1=local default dev lo scope host", out)
        self.assertIn("RULES2=\nROUTES2=", out)
        self.assertEqual(log.count("ip rule add priority 100 fwmark 0x07 table 310"), 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)
