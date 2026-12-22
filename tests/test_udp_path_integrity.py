"""Production UDP readiness against generated ACL paths and live IPv4 RPDB.

Firewall tests interpret generated rules; the optional RPDB test uses a fresh
unshare -Urn namespace. Neither changes host routes/firewall or needs a router.
"""
import shlex
import shutil
import subprocess
import tempfile
import unittest

from test_guard_packets import generated, Rules
from test_routing import ROOT, FUNCTIONS, run_shell
import test_routing as routing


def dump(rules):
    return "\n".join("-A " + chain + " " + shlex.join(row)
                     for chain, rows in rules.tables["mangle"].items() for row in rows)


def probe_generated(before, after=None, state="quic"):
    current = dump(before if after is None else after)
    hooks = "\n".join(row for row in current.splitlines() if row.startswith("-A PREROUTING "))
    return routing.ProbeTests().probe(state=state, hooks=hooks, current_rules=current, expected_rules=dump(before))


class UDPPathIntegrityTests(unittest.TestCase):
    def test_missing_active_chain_is_not_hidden_by_unused_chains(self):
        before, log = generated(sync="3")
        after = Rules(log + "\niptables -t mangle -F SHADOWSOCKS_CHN\n")
        self.assertEqual(before.verdict("mangle", "PREROUTING", port=7777), "TPROXY")
        self.assertEqual(after.verdict("mangle", "PREROUTING", port=7777), "RETURN")
        self.assertEqual(after.verdict("filter", "FORWARD", port=7777), "RETURN")
        self.assertIn("PROBE=ok", probe_generated(before, state="quic_game"))
        self.assertIn("PROBE=fail", probe_generated(before, after, state="quic_game"))

    def test_missing_acl_dispatch_and_early_return_are_detected(self):
        before, log = generated(default_mode="0", acl=[("192.168.1.8", "5", "443,7777")])
        for damage in ["iptables -t mangle -F SHADOWSOCKS",
                       "iptables -t mangle -I SHADOWSOCKS 1 -p udp -j RETURN"]:
            with self.subTest(damage=damage):
                self.assertIn("PROBE=fail", probe_generated(before, Rules(log + "\n" + damage)))
        after = Rules(log)
        after.tables["mangle"]["SHADOWSOCKS"] = [
            row for row in after.tables["mangle"]["SHADOWSOCKS"] if "SHADOWSOCKS_GLO" not in row]
        self.assertIn("PROBE=fail", probe_generated(before, after))

    def test_legal_acl_and_tier_boundaries_are_not_false_failures(self):
        cases = [
            dict(default_mode="0", acl=[("192.168.1.8", "0", "all")]),
            dict(default_mode="0", acl=[("192.168.1.8", "0", "80"), ("192.168.1.8", "2", "443")]),
            dict(default_mode="6", default_port="443,8443", acl=[("192.168.1.8", "5", "7777-7778")]),
            dict(sync="0", default_mode="0", acl=[("192.168.1.8", "3", "all"), ("192.168.1.9", "5", "all")]),
            dict(sync="1", default_mode="1", acl=[("192.168.1.8", "0", "all")]),
            dict(sync="3", default_mode="2", acl=[("192.168.1.8", "3", "443")], values={"ss_basic_type": "3"}),
        ]
        for options in cases:
            with self.subTest(options=options):
                before, _ = generated(**options)
                self.assertIn("PROBE=ok", probe_generated(before))

    def test_unused_chain_changes_do_not_affect_current_path(self):
        before, log = generated()
        after = Rules(log + "\niptables -t mangle -F SHADOWSOCKS_HOM\n")
        self.assertIn("PROBE=ok", probe_generated(before, after))

    def test_external_prerouting_termination_and_nested_drop_are_reported(self):
        before, log = generated(sync="3")
        for external in (
            "iptables -t mangle -I PREROUTING 1 -i br+ -p udp -j RETURN",
            "iptables -t mangle -I PREROUTING 1 -i br0 -p udp --dport 7777 -j ACCEPT",
            "iptables -t mangle -N VPN\niptables -t mangle -A VPN -p udp -j DROP\n"
            "iptables -t mangle -I PREROUTING 1 -i br+ -j VPN",
        ):
            with self.subTest(external=external):
                after = Rules(log + "\n" + external)
                self.assertIn("PROBE=fail", probe_generated(before, after, state="quic_game"))
                self.assertIn("外部规则", probe_generated(before, after, state="quic_game"))

    def test_unrelated_external_rules_do_not_hide_or_false_fail_udp(self):
        before, log = generated(sync="3")
        for external in (
            "iptables -t mangle -I PREROUTING 1 -i eth0 -p udp -j RETURN",
            "iptables -t mangle -I PREROUTING 1 -i br+ -p tcp -j RETURN",
            "iptables -t mangle -I PREROUTING 1 -i br+ -p udp --dport 53 -j RETURN",
            "iptables -t mangle -I PREROUTING 1 -i br+ -p udp -j MARK --set-mark 3",
            "iptables -t mangle -A PREROUTING -i br+ -p udp -j RETURN",
            "iptables -t mangle -N VPN\niptables -t mangle -A VPN -p udp -j RETURN\n"
            "iptables -t mangle -I PREROUTING 1 -i br+ -j VPN",
        ):
            with self.subTest(external=external):
                self.assertIn("PROBE=ok", probe_generated(before, Rules(log + "\n" + external), state="quic_game"))

    def test_hy2_outer_quic_never_enters_lan_guard_or_udp_tproxy(self):
        hy2, _ = generated(sync="0", values={"ss_basic_type": "4", "mangle": ""})
        self.assertEqual(hy2.verdict("mangle", "OUTPUT", port=443), "RETURN")
        self.assertEqual(hy2.verdict("mangle", "PREROUTING", port=443, **{"in": "eth0"}), "RETURN")
        self.assertEqual(hy2.verdict("filter", "OUTPUT", port=443), "RETURN")
        self.assertEqual(hy2.verdict("filter", "INPUT", port=443), "RETURN")
        # Switching from an active full-UDP node first detaches all plugin UDP
        # entries; a subsequent Xray/SS application can independently rebuild them.
        for node_type in ("0", "3"):
            active, log = generated(sync="1", values={"ss_basic_type": node_type})
            self.assertEqual(active.verdict("mangle", "PREROUTING", port=7777), "TPROXY")
            out, cleanup = run_shell('clear_udp_rules; clear_udp_route; echo CLEARED',
                                     values={"RULES": "100: from all fwmark 0x7 lookup 310"})
            self.assertIn("CLEARED", out)
            self.assertIn("-F SHADOWSOCKS_GAM", cleanup)
            self.assertIn("rule del priority 100 fwmark 0x07 table 310", cleanup)
            self.assertNotIn("-t filter -A OUTPUT", log + cleanup)
            self.assertNotIn("-t mangle -A OUTPUT", log + cleanup)

    def test_removed_mode_target_rule_is_detected_even_if_blacklist_remains(self):
        before, log = generated()
        after = Rules(log)
        after.tables["mangle"]["SHADOWSOCKS_CHN"] = [
            row for row in after.tables["mangle"]["SHADOWSOCKS_CHN"] if "chnroute" not in row]
        self.assertIn("PROBE=fail", probe_generated(before, after))

    def test_baseline_lifecycle_and_failed_capture(self):
        for action in ["setup_udp_route", "clear_udp_route", "clear_udp_rules"]:
            out, _ = run_shell('printf stale > "$SS_UDP_RULES_FILE"\n' + action +
                               '\n[ ! -e "$SS_UDP_RULES_FILE" ] && echo CLEAN',
                               values={"RULES": "50: from 192.168.1.0/24 lookup 100"})
            self.assertIn("CLEAN", out)
        out, log = routing.RoutingTests().apply(TP_RULES="")
        self.assertIn("STATE=degraded_kernel", out)
        self.assertIn("iptables -t mangle -F SHADOWSOCKS_CHN", log)
        self.assertNotIn("iptables -t nat -F SHADOWSOCKS", log)


class UDPPolicyOwnershipTests(unittest.TestCase):
    def test_explicit_priority_and_legacy_migration_preserve_other_rules(self):
        rules = "0: from all lookup local\n500: from 192.168.1.0/24 lookup 100\n32765: from all fwmark 0x7 lookup 310"
        out, log = run_shell('setup_udp_route\nprintf "RULES=%s\\n" "$RULES"',
                             values={"RULES": rules, "ROUTES": "local default dev lo scope host"})
        self.assertIn("100: from all fwmark 0x7 lookup 310", out)
        self.assertIn("500: from 192.168.1.0/24 lookup 100", out)
        self.assertNotIn("32765:", out)
        self.assertIn("ip rule del priority 32765 fwmark 0x07 table 310", log)
        self.assertNotIn("ip rule del priority 500", log)

    def test_early_source_interface_and_terminal_policies_fail_closed(self):
        for rule in ["50: from 192.168.1.0/24 lookup 100", "100: from all iif br0 lookup 100",
                     "50: from all lookup 100", "50: from all blackhole"]:
            with self.subTest(rule=rule):
                out, log = run_shell('setup_udp_route || echo "DEGRADE=$SS_UDP_DEGRADE"', values={"RULES": rule})
                self.assertIn("DEGRADE=fwmark", out)
                self.assertNotIn("ip rule del", log)
                self.assertNotIn("ip rule add", log)
                self.assertIn("PROBE=fail", routing.ProbeTests().probe(rules=rule + "\n100: from all fwmark 0x7 lookup 310"))

    def test_nonmatching_mark_and_later_source_policy_are_safe(self):
        rules = "0: from all lookup local\n50: from all fwmark 0x8/0xff lookup 100\n500: from 192.168.1.0/24 lookup 100"
        out, _ = run_shell('setup_udp_route && echo READY', values={"RULES": rules})
        self.assertIn("READY", out)
        self.assertIn("PROBE=ok", routing.ProbeTests().probe(rules=rules + "\n100: from all fwmark 0x7 lookup 310"))

    def test_same_priority_foreign_rule_is_never_deleted(self):
        rules = "32765: from all fwmark 0x7 lookup 310\n32765: from 192.168.1.8 fwmark 0x7 lookup 310"
        out, log = run_shell('clear_udp_route\nprintf "%s\\n" "$RULES"', values={"RULES": rules})
        self.assertEqual(out.strip(), rules)
        self.assertNotIn("ip rule del", log)
        self.assertNotIn("ip route del", log)

    def test_legacy_priority_requires_reapply_in_probe(self):
        self.assertIn("PROBE=fail", routing.ProbeTests().probe(rules="32765: from all fwmark 0x7 lookup 310"))


class UDPPolicyNamespaceTests(unittest.TestCase):
    def test_real_rpdb_pref_and_dynamic_source_conflict(self):
        if not shutil.which("unshare") or not shutil.which("ip"):
            self.skipTest("requires Linux unshare and iproute2")
        available = subprocess.run(["unshare", "-Urn", "true"], capture_output=True)
        if available.returncode:
            self.skipTest("unprivileged user/network namespaces unavailable")
        dummy = subprocess.run(
            ["unshare", "-Urn", "bash", "-c", "ip link add dummyprobe0 type dummy"],
            capture_output=True)
        if dummy.returncode:
            self.skipTest("kernel dummy device type unavailable")
        setup = """
ip link set lo up
sysctl -w net.ipv4.ip_forward=1 >/dev/null
ip link add br0 type dummy
ip link set br0 up
ip addr add 192.168.1.1/24 dev br0
ip link add auditwan type dummy
ip link set auditwan up
ip addr add 192.0.2.1/24 dev auditwan
ip route add default via 192.0.2.254 dev auditwan table 100
"""
        script = FUNCTIONS + '\necho_date(){ :; }\nset -e\n' + setup
        script += """
setup_udp_route || exit 90
echo INITIAL
ip route get 203.0.113.10 from 192.168.1.8 iif br0 mark 7
ip rule add priority 500 from 192.168.1.0/24 lookup 100
echo LATER_POLICY
ip route get 203.0.113.10 from 192.168.1.8 iif br0 mark 7
ip rule add priority 50 from 192.168.1.0/24 lookup 100
echo EARLIER_POLICY
ip route get 203.0.113.10 from 192.168.1.8 iif br0 mark 7
echo RULES_START
ip rule show
echo RULES_END
clear_udp_route
echo AFTER_CLEAR
ip rule show
"""
        with tempfile.TemporaryDirectory() as tmp:
            script = "SS_UDP_RULES_FILE=" + shlex.quote(tmp + "/udp.expected") + "\n" + script
            result = subprocess.run(["unshare", "-Urn", "bash"], input=script, text=True, capture_output=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertEqual(result.stdout.count("dev lo table 310 mark 7"), 2, result.stdout)
        self.assertIn("via 192.0.2.254 dev auditwan table 100 mark 7", result.stdout)
        rules = result.stdout.split("RULES_START\n")[1].split("RULES_END\n")[0]
        self.assertIn("PROBE=fail", routing.ProbeTests().probe(rules=rules))
        cleared = result.stdout.split("AFTER_CLEAR\n")[1]
        self.assertNotIn("lookup 310", cleared)
        self.assertIn("50:", cleared)
        self.assertIn("500:", cleared)


if __name__ == "__main__":
    unittest.main(verbosity=2)
