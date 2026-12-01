"""Exercise the production UDP probe after runtime routing/TPROXY drift.

Router commands are mocked by test_routing; no host routes or firewall change.
"""
import unittest

import test_routing as routing


class UDPProbeDriftTests(unittest.TestCase):
    def probe(self, **kwargs):
        return routing.ProbeTests().probe(**kwargs)

    def test_overlapping_policy_rule_after_startup(self):
        rules = "100: from all fwmark 0x1/0x1 lookup 100\n32765: from all fwmark 0x7 lookup 310"
        out = self.probe(rules=rules)
        self.assertIn("PROBE=fail", out)
        self.assertIn("其它策略规则", out)
        startup, _ = routing.run_shell(
            'setup_udp_route || printf "DEGRADE=%s\\n" "$SS_UDP_DEGRADE"',
            values={"RULES": rules, "ROUTES": "local default dev lo scope host"})
        self.assertIn("DEGRADE=fwmark", startup)

    def test_more_specific_route_after_startup(self):
        routes = "local default dev lo scope host\n43.128.86.0/24 dev eth0"
        out = self.probe(extra={"ROUTES": routes})
        self.assertIn("PROBE=fail", out)
        self.assertIn("table310中存在其它路由", out)
        startup, _ = routing.run_shell(
            'setup_udp_route || printf "DEGRADE=%s\\n" "$SS_UDP_DEGRADE"',
            values={"RULES": "32765: from all fwmark 0x7 lookup 310", "ROUTES": routes})
        self.assertIn("DEGRADE=table310", startup)

    def test_tproxy_wrong_mark_after_startup(self):
        out = self.probe(tp_rules="-A SHADOWSOCKS_CHN -p udp -j TPROXY --on-port 3333 --tproxy-mark 0x8")
        self.assertIn("PROBE=fail", out)
        self.assertIn("标记0x07", out)

    def test_valid_rule_does_not_hide_broken_other_mode(self):
        rules = "-A SHADOWSOCKS_GFW -p udp -j TPROXY --on-port 3333 --tproxy-mark 0x7\n"
        rules += "-A SHADOWSOCKS_CHN -p udp -j TPROXY --on-port 3333 --tproxy-mark 0x8"
        self.assertIn("PROBE=fail", self.probe(tp_rules=rules))

    def test_tproxy_port_and_mark_must_match_on_same_rule(self):
        rules = "-A SHADOWSOCKS_GFW -p udp -j TPROXY --on-port 3333 --tproxy-mark 0x8\n"
        rules += "-A SHADOWSOCKS_CHN -p udp -j TPROXY --on-port 4444 --tproxy-mark 0x7"
        self.assertIn("PROBE=fail", self.probe(tp_rules=rules))

    def test_foreign_table310_rule_after_startup(self):
        rules = "100: from 10.0.0.0/8 lookup 310\n32765: from all fwmark 0x7 lookup 310"
        self.assertIn("PROBE=fail", self.probe(rules=rules))

    def test_healthy_with_unrelated_policy_and_full_mark_mask(self):
        rules = "50: from all fwmark 0x8/0xff lookup 100\n100: from all fwmark 0x7/0xffffffff lookup 310"
        for mark in ["7", "0x07", "0x7/0xffffffff"]:
            with self.subTest(mark=mark):
                targets = (
                    "-A SHADOWSOCKS_CHN -p udp -j TPROXY --on-port 3333 "
                    "--on-ip 0.0.0.0 --tproxy-mark " + mark)
                expected = "-A PREROUTING -i br+ -p udp --dport 443 -j SHADOWSOCKS\n"
                expected += "-A SHADOWSOCKS -p udp --dport 53 -j RETURN\n-A SHADOWSOCKS -p udp -j SHADOWSOCKS_CHN\n" + targets
                out = self.probe(rules=rules, tp_rules=targets, expected_rules=expected)
                self.assertIn("PROBE=ok", out)
                self.assertIn("本次采样尚无新增命中", out)
                self.assertIn("此检查不验证远端UDP应答", out)


if __name__ == "__main__":
    unittest.main(verbosity=2)
