"""Evaluate packets against rules emitted by production shell functions.

This interpreter models only the iptables matches/targets used by these tests;
it checks ACL fallthrough and goto/RETURN semantics, not kernel compatibility.
"""
import ipaddress
import shlex
import unittest

from test_routing import run_shell


class Rules:
    def __init__(self, log):
        self.tables = {}
        for line in log.splitlines():
            words = shlex.split(line)
            if not words or words[0] != "iptables" or "-t" not in words:
                continue
            table = words[words.index("-t") + 1]
            chains = self.tables.setdefault(table, {})
            op = next((x for x in ["-N", "-F", "-X", "-A", "-I"] if x in words), None)
            if not op:
                continue
            pos = words.index(op)
            chain = words[pos + 1]
            if op in ("-N", "-F", "-X"):
                chains[chain] = []
            else:
                rule = words[pos + 2:]
                if op == "-I" and rule and rule[0].isdigit():
                    index = int(rule.pop(0)) - 1
                else:
                    index = 0
                if op == "-I":
                    chains.setdefault(chain, []).insert(index, rule)
                else:
                    chains.setdefault(chain, []).append(rule)

    @staticmethod
    def match(rule, packet):
        i = 0
        invert = False
        while i < len(rule):
            token = rule[i]
            if token == "!":
                invert = True
                i += 1
                continue
            result = None
            if token in ("-j", "-g"):
                return True, token, rule[i + 1]
            if token in ("-p", "-s", "-i", "-o", "--dport", "--dports", "--ctstate", "--state", "--match-set"):
                value = rule[i + 1]
                if token == "-p":
                    result = value == "all" or packet["proto"] == value
                elif token == "-s":
                    result = ipaddress.ip_address(packet["src"]) in ipaddress.ip_network(value, strict=False)
                elif token in ("-i", "-o"):
                    actual = packet.get("in" if token == "-i" else "out", "br0" if token == "-i" else "eth0")
                    result = actual.startswith(value[:-1]) if value.endswith("+") else actual == value
                elif token in ("--dport", "--dports"):
                    result = False
                    for segment in value.split(","):
                        ends = segment.split(":")
                        lo = int(ends[0]); hi = int(ends[-1])
                        result |= lo <= packet["port"] <= hi
                elif token in ("--ctstate", "--state"):
                    result = packet.get("state", "NEW") in value.split(",")
                else:
                    result = value in packet.get("sets", set())
                    i += 1  # dst
                if result == invert:
                    return False, None, None
                invert = False
                i += 2
                continue
            if token == "-m":
                i += 2
                continue
            raise AssertionError(f"Unmodelled match: {rule}")
        return True, None, None

    def verdict(self, table, chain, **packet):
        packet = {"src": "192.168.1.8", "proto": "udp", "port": 443, "sets": set(), **packet}
        def walk(name):
            for rule in self.tables.get(table, {}).get(name, []):
                matches, how, target = self.match(rule, packet)
                if not matches:
                    continue
                if target in ("RETURN", "REJECT", "DROP", "TPROXY", "REDIRECT", "ACCEPT"):
                    return target
                if target:
                    child = walk(target)
                    if child != "RETURN":
                        return child
                    if how == "-g":
                        return "RETURN"
            return "RETURN"
        return walk(chain)


def generated(*, mode="2", sync="2", default_mode="2", default_port="all", acl=None, values=None):
    settings = dict(ss_basic_type="0", ss_basic_mode=mode, ss_basic_udp_sync=sync,
                    ss_acl_default_mode=default_mode, ss_acl_default_port=default_port,
                    ss_basic_udp_sync_game_port="7777:7778".replace(":", "-"),
                    mangle="1", SS_UDP_REQ=sync, ip_prefix_hex="0xc0a80100/0xffffff00")
    db = {"ss_acl_default_mode": default_mode, "ss_acl_default_port": default_port}
    for index, (address, acl_mode, ports) in enumerate(acl or [], 1):
        db.update({f"ss_acl_ip_{index}": address, f"ss_acl_mode_{index}": acl_mode, f"ss_acl_port_{index}": ports})
    if any(row[1] == "3" for row in (acl or [])):
        settings["game_on"] = "3"
    settings.update(values or {})
    _, log = run_shell("apply_nat_rules; :", db=db, values=settings)
    return Rules(log), log


class GuardPacketTests(unittest.TestCase):
    def test_limited_host_fallback_and_default_direct(self):
        rules, _ = generated(sync="0", default_mode="0", acl=[("192.168.1.8", "2", "22,80,443")], values={"mangle": ""})
        self.assertEqual(rules.verdict("filter", "FORWARD"), "REJECT")
        self.assertEqual(rules.verdict("filter", "FORWARD", port=8443), "RETURN")
        self.assertEqual(rules.verdict("filter", "FORWARD", src="192.168.1.9"), "RETURN")

    def test_limited_default_keeps_in_scope_quic_fallback(self):
        rules, _ = generated(sync="0", default_port="22,80,443", values={"mangle": ""})
        self.assertEqual(rules.verdict("filter", "FORWARD"), "REJECT")
        self.assertEqual(rules.verdict("filter", "FORWARD", port=8443), "RETURN")

    def test_port_miss_falls_through_to_next_acl(self):
        rules, _ = generated(default_mode="0", acl=[("192.168.1.8", "0", "80"), ("192.168.1.8", "2", "443")])
        self.assertEqual(rules.verdict("filter", "FORWARD", port=80), "RETURN")
        self.assertEqual(rules.verdict("filter", "FORWARD"), "REJECT")

    def test_direct_gfw_home_and_proxy_destinations(self):
        for mode, proxy_sets, direct_sets in [("0", set(), set()), ("1", {"gfwlist"}, set()), ("6", {"chnroute"}, set())]:
            rules, _ = generated(acl=[("192.168.1.8", mode, "all")])
            self.assertEqual(rules.verdict("filter", "FORWARD", sets=direct_sets), "RETURN")
            self.assertEqual(rules.verdict("filter", "FORWARD", sets=proxy_sets), "RETURN" if mode == "0" else "REJECT")

    def test_mode_destinations_match_tcp_proxy_decisions(self):
        for mode in ("0", "1", "2", "3", "5", "6"):
            rules, _ = generated(acl=[("192.168.1.8", mode, "all")])
            for sets in (set(), {"gfwlist"}, {"chnroute"}, {"black_list"},
                         {"black_list", "chnroute"}, {"white_list", "black_list"}):
                tcp = rules.verdict("nat", "PREROUTING", proto="tcp", sets=sets)
                expected = "REJECT" if tcp == "REDIRECT" else "RETURN"
                for proto in ("tcp", "udp"):
                    self.assertEqual(rules.verdict("filter", "FORWARD", proto=proto, sets=sets), expected,
                                     (mode, sets, proto))

    def test_port_miss_uses_default_but_mode_return_does_not(self):
        rules, _ = generated(default_mode="5", acl=[("192.168.1.8", "1", "443")])
        # A GFW ACL match can direct a non-GFW destination; it must not then use GLO.
        self.assertEqual(rules.verdict("filter", "FORWARD"), "RETURN")
        # A port outside that ACL still follows the global default, just like TCP NAT.
        self.assertEqual(rules.verdict("filter", "FORWARD", proto="tcp", port=8443), "REJECT")
        self.assertEqual(rules.verdict("filter", "FORWARD", src="192.168.1.9"), "REJECT")

    def test_white_black_dns_and_ssh_priority(self):
        rules, _ = generated(default_port="all", values={"ss_basic_ssh_bypass": "1", "ss_basic_ssh_port": "2222"})
        self.assertEqual(rules.verdict("filter", "FORWARD", sets={"white_list", "black_list"}), "RETURN")
        self.assertEqual(rules.verdict("filter", "FORWARD", port=7777, sets={"chnroute", "black_list"}), "REJECT")
        self.assertEqual(rules.verdict("filter", "FORWARD", port=7777, sets=set()), "RETURN")
        self.assertEqual(rules.verdict("filter", "FORWARD", port=53, sets={"black_list"}), "RETURN")
        self.assertEqual(rules.verdict("filter", "FORWARD", proto="tcp", port=53, sets={"black_list"}), "RETURN")
        self.assertEqual(rules.verdict("filter", "FORWARD", proto="tcp", port=2222, sets={"black_list"}), "RETURN")

    def test_guard_is_only_enabled_in_main_china_mode(self):
        for mode in ("1", "3", "5", "6"):
            rules, log = generated(mode=mode)
            self.assertNotIn("-I FORWARD 1 -i br+ -j SHADOWSOCKS_FWD", log)
            self.assertEqual(rules.verdict("filter", "FORWARD"), "RETURN")

    def test_main_game_keeps_other_hosts_at_the_selected_tier(self):
        for tier, port, expected in [("0", 443, "RETURN"), ("2", 7777, "RETURN"), ("2", 443, "TPROXY"),
                                     ("3", 7777, "TPROXY"), ("3", 9999, "RETURN"), ("1", 9999, "TPROXY")]:
            rules, _ = generated(mode="3", sync=tier, default_mode="3", acl=[("192.168.1.8", "5", "all")])
            self.assertEqual(rules.verdict("mangle", "PREROUTING", port=port), expected, (tier, port))
            self.assertEqual(rules.verdict("mangle", "PREROUTING", src="192.168.1.9", port=9999), "TPROXY")

    def test_mixed_game_keeps_default_and_all_non_game_modes_at_their_tier(self):
        for mode, sets in (("1", {"gfwlist"}), ("2", set()), ("5", set()), ("6", {"chnroute"})):
            for tier, port, expected in (("0", 443, "RETURN"), ("2", 7777, "RETURN"),
                                         ("2", 443, "TPROXY"), ("3", 7778, "TPROXY"),
                                         ("3", 9999, "RETURN"), ("1", 9999, "TPROXY")):
                rules, _ = generated(mode="3", sync=tier, default_mode=mode,
                                     acl=[("192.168.1.9", "3", "all"), ("192.168.1.8", mode, "all")])
                for address in ("192.168.1.8", "192.168.1.10"):
                    self.assertEqual(rules.verdict("mangle", "PREROUTING", src=address, port=port, sets=sets),
                                     expected, (mode, tier, address, port))
                self.assertEqual(rules.verdict("mangle", "PREROUTING", src="192.168.1.9", port=9999), "TPROXY")

    def test_sync_off_limited_acl_still_falls_through_to_default_game(self):
        for mode in ("0", "2", "5"):
            rules, _ = generated(sync="0", default_mode="3", acl=[("192.168.1.8", mode, "80")],
                                 values={"game_on": "3"})
            self.assertEqual(rules.verdict("mangle", "PREROUTING", port=80), "RETURN", mode)
            self.assertEqual(rules.verdict("mangle", "PREROUTING", port=7777), "TPROXY", mode)

    def test_sync_off_limited_acl_still_falls_through_to_later_game_acl(self):
        rules, _ = generated(sync="0", default_mode="0", acl=[("192.168.1.8", "0", "80"),
                                                               ("192.168.1.8", "3", "7777")])
        self.assertEqual(rules.verdict("mangle", "PREROUTING", port=80), "RETURN")
        self.assertEqual(rules.verdict("mangle", "PREROUTING", port=7777), "TPROXY")
        self.assertEqual(rules.verdict("mangle", "PREROUTING", port=9999), "RETURN")


class GuardFailureTests(unittest.TestCase):
    def apply(self, failure):
        return run_shell('apply_forward_guard; printf "ACTIVE=%s\\n" "$FORWARD_GUARD_ACTIVE"',
                         values={"ss_basic_mode": "2", "SSH_BYPASS_PORT": "2222", "FAIL_RULE": failure},
                         db={"ss_acl_mode_1": "2", "ss_acl_ip_1": "192.168.1.8", "ss_acl_port_1": "443",
                             "ss_acl_default_mode": "0", "ss_acl_default_port": "all"})

    def test_critical_failures_never_attach_partial_guard(self):
        for failure in ("-N SHADOWSOCKS_FWD", "--dport 2222 -j RETURN", "-p udp --dport 53 -j RETURN",
                        "--match-set white_list dst", "--match-set chnroute dst", "-s 192.168.1.8",
                        "-A SHADOWSOCKS_FWD_CHN -p udp --dport 443"):
            out, log = self.apply(failure)
            self.assertIn("ACTIVE=0", out, failure)
            self.assertNotIn("-I FORWARD 1 -i br+ -j SHADOWSOCKS_FWD", log, failure)
            self.assertIn("-X SHADOWSOCKS_FWD_HOM", log)

    def test_unavailable_reject_falls_back_to_drop(self):
        out, log = self.apply("-j REJECT")
        self.assertIn("ACTIVE=1", out)
        # The mock logs attempts as well as successful calls; remove injected failures.
        rules = Rules("\n".join(line for line in log.splitlines() if "-j REJECT" not in line))
        self.assertEqual(rules.verdict("filter", "FORWARD"), "DROP")
        self.assertEqual(rules.verdict("filter", "FORWARD", src="192.168.1.9"), "RETURN")

    def test_hook_failure_rolls_back_all_owned_chains(self):
        out, log = self.apply("-I FORWARD 1")
        self.assertIn("ACTIVE=0", out)
        after_hook = log[log.index("iptables -t filter -I FORWARD 1"):]
        self.assertIn("-D FORWARD -i br+ -j SHADOWSOCKS_FWD", after_hook)
        for suffix in ("", "_GFW", "_CHN", "_GAM", "_GLO", "_HOM"):
            self.assertIn(f"-X SHADOWSOCKS_FWD{suffix}\n", after_hook)
        self.assertNotIn("-t nat", after_hook)
        self.assertNotIn("-t mangle", after_hook)

    def test_cleanup_detaches_parent_before_removing_children(self):
        _, log = run_shell("clear_forward_guard")
        detach = log.index("-D FORWARD")
        parent_flush = log.index("-F SHADOWSOCKS_FWD\n")
        child_delete = log.index("-X SHADOWSOCKS_FWD_CHN\n")
        self.assertLess(detach, parent_flush)
        self.assertLess(parent_flush, child_delete)
        self.assertNotIn("-F FORWARD", log)


if __name__ == "__main__":
    unittest.main(verbosity=2)
