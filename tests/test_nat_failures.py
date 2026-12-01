"""Exercise TCP/NAT failure propagation through the production startup/cleanup.

Router commands are mocked; apply_ss, load_nat, apply_nat_rules, ACL generation,
close_in_five, disable_ss and flush_nat remain production functions. No real
firewall, core, DBus, service, route or router is changed.
"""
import unittest

from test_retired_features import CLEANUP, STARTUP, function
from test_routing import SOURCE, run_shell


class NatFailureTests(unittest.TestCase):
    def start(self, failure="", *, action="restart", mode="2"):
        retained = {"flush_nat", "load_nat", "iptables", "ip6tables", "ipset", "ip"}
        names = set(CLEANUP + STARTUP) - retained
        body = "\n".join(f"{name}(){{ :; }}" for name in names)
        body += "\n" + function("close_in_five") + r'''
echo_date(){ printf '%s\n' "$*"; }
ps(){ :; }
nvram(){ :; }
ifconfig(){ echo 'br0 Link encap:Ethernet'; }
clean_legacy_dns_force(){ :; }
restore_conf(){ echo DNS_RESTORE >> "$LOG"; }
umount_dnsmasq_now(){ echo DNS_UNMOUNT >> "$LOG"; }
restart_dnsmasq(){ echo DNS_RESTART >> "$LOG"; }
kill_process(){ echo CORE_STOP >> "$LOG"; }
add_white_black_ip(){ :; }
chromecast(){ echo DNS_APPLY >> "$LOG"; return 0; }
auto_start(){ echo AUTO_START >> "$LOG"; }
set_lock(){ :; }
unset_lock(){ echo UNLOCK >> "$LOG"; }
set_ulimit(){ :; }
write_numbers(){ :; }
logger(){ :; }
LOG_FILE="$LOG"

# Supply a router NAT baseline and record exactly which injected operation failed.
# Existing test_rule_cleanup exercises mutable third-party rule preservation.
eval "$(declare -f iptables | sed '1s/iptables/router_iptables/')"
iptables(){
  if [[ -n "$FAIL_RULE" && "$*" == *"$FAIL_RULE"* ]]; then
    printf 'FAILED iptables %s\n' "$*" >> "$LOG"
    return 1
  fi
  case "$*" in
    '-t nat -L PREROUTING -v -n --line-numbers')
      echo '1 0 0 VSERVER tcp -- * * 0.0.0.0/0 0.0.0.0/0'
      return 0 ;;
  esac
  router_iptables "$@"
}
ip6tables(){
  printf 'ip6tables %s\n' "$*" >> "$LOG"
  [[ " $* " != *' -D '* ]]
}
'''
        body += "(\n"
        body += r'''
trap 'printf "FINAL_ENABLE=%s\nFINAL_UDP=%s\nFINAL_DNS=%s\n" "${DB[ss_basic_enable]}" "${DB[ss_runtime_udp_state]}" "${DB[ss_runtime_dns_state]}" >> "$LOG"' EXIT
'''
        body += SOURCE[SOURCE.index("case $ACTION in\n"):]
        body += '\n)\nprintf "CALLER_EXIT=%s\\n" "$?"\n'
        return run_shell(body, values={
            "ss_basic_type": "3", "ss_basic_server": "proxy.example.test", "ss_basic_port": "443",
            "ss_basic_v2ray_use_json": "0", "ss_basic_mode": mode, "mangle": "1",
            "ss_basic_udp_sync": "2", "SS_UDP_REQ": "2", "ss_acl_default_mode": mode,
            "ss_acl_default_port": "all", "ss_basic_ssh_bypass": "1", "ss_basic_ssh_port": "2222",
            "ip_prefix_hex": "0xc0a80100/0xffffff00", "ss_basic_enable": "1", "ACTION": action,
            "FAIL_RULE": failure,
        }, db={
            "ss_basic_enable": "1", "ss_acl_mode_1": "2", "ss_acl_ip_1": "192.168.1.8",
            "ss_acl_port_1": "80,443", "ss_acl_default_mode": mode, "ss_acl_default_port": "all",
        })

    def assert_closed_after_failure(self, output, log):
        self.assertIn("CALLER_EXIT=1", output)
        self.assertIn("FINAL_ENABLE=0", log)
        self.assertIn("FINAL_UDP=disabled", log)
        self.assertIn("FINAL_DNS=off", log)
        self.assertNotIn("启动完毕", output + log)
        self.assertNotIn("Across the Great Wall", output + log)
        self.assertNotIn("AUTO_START", log)
        self.assertNotIn("DNS_APPLY", log)
        after = log[log.index("FAILED iptables "):]
        self.assertIn("CORE_STOP", after)
        self.assertIn("DNS_RESTORE", after)
        self.assertIn("DNS_UNMOUNT", after)
        self.assertIn("DNS_RESTART", after)
        self.assertIn("iptables -t nat -F SHADOWSOCKS", after)
        self.assertIn("iptables -t nat -X SHADOWSOCKS_OUT", after)
        self.assertIn("iptables -t mangle -X SHADOWSOCKS_HOM", after)
        self.assertIn("iptables -t filter -X SHADOWSOCKS_FWD_HOM", after)
        self.assertNotIn("-t filter -I FORWARD", after)
        self.assertNotIn("iptables -t nat -F OUTPUT", log)
        self.assertNotIn("ip rule flush", log)
        self.assertNotIn("ip route flush", log)
        self.assertEqual(log.splitlines().count("UNLOCK"), 1)

    def test_each_critical_tcp_nat_write_aborts_and_cleans_before_success(self):
        # Get the actual writes for a valid node with SSH and a limited ACL, then
        # fail each operation independently through the full startup call graph.
        output, baseline = self.start()
        self.assertIn("CALLER_EXIT=0", output)
        writes = list(dict.fromkeys(
            line.removeprefix("iptables ") for line in baseline.splitlines()
            if line.startswith("iptables -t nat ") and
            line.split()[3] in ("-N", "-A", "-I")
        ))
        self.assertGreater(len(writes), 30)
        for operation in writes:
            with self.subTest(operation=operation):
                output, log = self.start(operation)
                self.assert_closed_after_failure(output, log)

    def test_hook_failure_propagates_through_every_start_action(self):
        for action in ("start", "restart", ""):
            with self.subTest(action=action):
                output, log = self.start("-t nat -I PREROUTING 1 -p tcp -j SHADOWSOCKS", action=action)
                self.assert_closed_after_failure(output, log)

    def test_udp_rule_failure_still_degrades_without_stopping_tcp(self):
        output, log = self.start("-t mangle -I PREROUTING 1 -i br+ -p udp --dport 443")
        self.assertIn("CALLER_EXIT=0", output)
        self.assertIn("启动完毕", output)
        self.assertIn("FINAL_ENABLE=1", log)
        self.assertIn("FINAL_UDP=degraded_kernel", log)
        self.assertIn("DNS_APPLY", log)
        after = log[log.index("FAILED iptables "):]
        self.assertNotIn("iptables -t nat -F SHADOWSOCKS", after)
        self.assertNotIn("CORE_STOP", after)
        self.assertIn("iptables -t mangle -F SHADOWSOCKS", after)

    def test_home_mode_skips_router_set_rule_without_failing(self):
        output, log = self.start(mode="6")
        self.assertIn("CALLER_EXIT=0", output)
        self.assertIn("启动完毕", output)
        self.assertNotIn("-A SHADOWSOCKS_OUT -p tcp -m set --match-set router", log)


if __name__ == "__main__":
    unittest.main(verbosity=2)
