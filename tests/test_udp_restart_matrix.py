"""UDP tier combinations, FORWARD/OUTPUT order, and repeated apply/stop cycles."""
import unittest

from test_546_udp_guard import STOP_STUBS
from xray_udp_support import apply_xray_chn, run_xray_case


class UdpRestartMatrixTests(unittest.TestCase):
    def test_udp_tier_off_installs_tcp_only(self):
        _, rules, log, state = apply_xray_chn(ss_basic_udp_sync="0", ss_basic_quic_auto="0")
        self.assertNotIn("-j TPROXY", log)
        self.assertFalse(any(name.startswith("SHADOWSOCKS") for name in state["tables"]["mangle"]))
        self.assertEqual(rules.verdict("nat", "PREROUTING", proto="tcp"), "REDIRECT")

    def test_full_udp_tier_hooks_all_lan_udp(self):
        _, rules, log, _ = apply_xray_chn(ss_basic_udp_sync="1", ss_basic_quic_auto="0",
                                          ss_basic_v2ray_network_flow="")
        self.assertIn("-I PREROUTING 1 -i br+ -p udp -j SHADOWSOCKS", log)
        self.assertEqual(rules.verdict("mangle", "PREROUTING", proto="udp", port=12345), "TPROXY")
        self.assertEqual(rules.verdict("mangle", "PREROUTING", proto="udp", port=53), "RETURN")

    def test_quic_and_game_tier_keeps_non_quic_udp_direct_except_game_and_blacklist(self):
        _, rules, log, _ = apply_xray_chn(
            ss_basic_udp_sync="3",
            ss_basic_udp_sync_game_port="27015,7777-7778",
            ss_basic_quic_auto="1",
        )
        self.assertIn("--dport 443 -j SHADOWSOCKS", log)
        self.assertEqual(rules.verdict("mangle", "PREROUTING", proto="udp", port=9999), "RETURN")
        self.assertEqual(rules.verdict("mangle", "PREROUTING", proto="udp", port=7777), "TPROXY")
        self.assertEqual(
            rules.verdict("mangle", "PREROUTING", proto="udp", port=12345, sets={"black_list"}),
            "TPROXY",
        )

    def test_output_and_forward_hook_order(self):
        _, rules, log, state = apply_xray_chn()
        output = state["tables"]["nat"]["OUTPUT"]
        self.assertTrue(any("SHADOWSOCKS_OUT" in row for row in output), output)
        forward = [" ".join(row) for row in state["tables"]["filter"]["FORWARD"]]
        quic = next(i for i, row in enumerate(forward) if "SHADOWSOCKS_QUIC_GUARD" in row)
        fwd = next(i for i, row in enumerate(forward) if row.endswith("SHADOWSOCKS_FWD") or " SHADOWSOCKS_FWD" in row)
        self.assertLess(quic, fwd)
        self.assertEqual(rules.verdict("nat", "OUTPUT", proto="tcp", port=22), "RETURN")
        self.assertIn("-A OUTPUT -p tcp -j SHADOWSOCKS_OUT", log)
        self.assertIn("-I FORWARD 1 -i br+ -j SHADOWSOCKS_FWD", log)

    def test_repeated_flush_apply_stop_cycles_leave_no_plugin_chains(self):
        out, _, _, state = run_xray_case(STOP_STUBS + """
for i in 1 2 3; do
  apply_nat_rules || exit 1
  flush_nat || exit 2
done
apply_nat_rules || exit 3
disable_ss || exit 4
printf 'CYCLES_OK\\n'
""")
        self.assertIn("CYCLES_OK", out)
        leftover = []
        for table, chains in state["tables"].items():
            for name, rows in chains.items():
                if name.startswith("SHADOWSOCKS") or name.startswith("SS_"):
                    leftover.append(f"{table}:{name}")
                if name in ("PREROUTING", "OUTPUT", "FORWARD"):
                    leftover.extend(f"{table}:{name}:{row}" for row in rows if "SHADOWSOCKS" in row)
        self.assertEqual(leftover, [])

    def test_interrupted_apply_then_stop_clears_partial_udp_hooks(self):
        out, _, log, state = run_xray_case(STOP_STUBS + """
FAIL_RULE='-I PREROUTING 1 -i br+ -p udp --dport 443'
if apply_nat_rules; then echo APPLY_OK; else echo APPLY_FAIL; fi
printf 'MANGLE_AFTER=%s\\n' "$mangle"
FAIL_RULE=''
flush_nat || exit 2
disable_ss || exit 3
printf 'RECOVERED\\n'
""")
        # UDP hook failure degrades to TCP instead of aborting the whole apply.
        self.assertIn("APPLY_OK", out)
        self.assertIn("MANGLE_AFTER=", out)
        self.assertIn("RECOVERED", out)
        self.assertIn("iptables -t mangle -I PREROUTING 1 -i br+ -p udp --dport 443 -j SHADOWSOCKS", log)
        self.assertIn("iptables -t mangle -D PREROUTING 1", log)
        mangle_hooks = [row for row in state["tables"]["mangle"].get("PREROUTING", []) if "SHADOWSOCKS" in row]
        self.assertEqual(mangle_hooks, [])

    def test_route_table_310_survives_reapply_without_duplicate_rules(self):
        out, _, log, _ = run_xray_case("""
apply_nat_rules || exit 1
flush_nat keep_chnroute || exit 2
apply_nat_rules || exit 3
printf 'RULES=%s\\n' "$RULES"
""")
        rules = out.split("RULES=", 1)[1].strip().splitlines()[0]
        self.assertEqual(rules, "100: from all fwmark 0x7 lookup 310")
        self.assertEqual(rules.count("lookup 310"), 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)
