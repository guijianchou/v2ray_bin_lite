"""Exercise TCP/NAT failure propagation through the production startup/cleanup.

Router commands are mocked; apply_ss, load_nat, apply_nat_rules, ACL generation,
close_in_five, disable_ss and flush_nat remain production functions. No real
firewall, core, DBus, service, route or router is changed.
"""
import json
import unittest

from test_retired_features import CLEANUP, STARTUP, function
from test_routing import SOURCE, run_shell


class NatFailureTests(unittest.TestCase):
    def start(self, failure="", *, action="restart", mode="2", old_dns="1", dns_up="1", fail_dns="0"):
        retained = {"flush_nat", "load_nat", "iptables", "ip6tables", "ipset", "ip"}
        names = set(CLEANUP + STARTUP) - retained
        body = "\n".join(f"{name}(){{ :; }}" for name in names)
        body += "\n" + function("close_in_five") + r'''
echo_date(){ printf '%s\n' "$*"; }
ps(){ :; }
nvram(){ :; }
ifconfig(){ echo 'br0 Link encap:Ethernet'; }
clean_legacy_dns_force(){ :; }
restore_conf(){ echo DNS_RESTORE >> "$LOG"; SS_DNS_CONFIG_REMOVED=$OLD_DNS; }
pidof(){ [ "$1:$DNS_UP" = "dnsmasq:1" ]; }
umount_dnsmasq_now(){ echo DNS_UNMOUNT >> "$LOG"; }
restart_dnsmasq(){ echo DNS_RESTART >> "$LOG"; [ "$FAIL_DNS" != 1 ]; }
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
        body += '\n)\nprintf "CALLER_EXIT=%s\\n" "$?"\nprintf "FIREWALL_SNAPSHOT="\ncat "$FIREWALL_STATE"\nprintf "\\n"\n'
        return run_shell(body, values={
            "ss_basic_type": "3", "ss_basic_server": "proxy.example.test", "ss_basic_port": "443",
            "ss_basic_v2ray_use_json": "0", "ss_basic_mode": mode, "mangle": "1",
            "ss_basic_udp_sync": "2", "SS_UDP_REQ": "2", "ss_acl_default_mode": mode,
            "ss_acl_default_port": "all", "ss_basic_ssh_bypass": "1", "ss_basic_ssh_port": "2222",
            "ip_prefix_hex": "0xc0a80100/0xffffff00", "ss_basic_enable": "1", "ACTION": action,
            "FAIL_RULE": failure,
            "OLD_DNS": old_dns, "DNS_UP": dns_up, "FAIL_DNS": fail_dns,
        }, db={
            "ss_basic_enable": "1", "ss_acl_mode_1": "2", "ss_acl_ip_1": "192.168.1.8",
            "ss_acl_port_1": "80,443", "ss_acl_default_mode": mode, "ss_acl_default_port": "all",
        })

    def test_clean_running_resolver_reloads_once(self):
        for old_dns, dns_up, reloads in (("0", "1", 1), ("1", "1", 2), ("0", "0", 2)):
            with self.subTest(old_dns=old_dns, dns_up=dns_up):
                out, log = self.start(old_dns=old_dns, dns_up=dns_up)
                self.assertIn("CALLER_EXIT=0", out)
                self.assertEqual(log.splitlines().count("DNS_RESTART"), reloads)

    def test_final_dns_reload_failure_rolls_back_before_nat(self):
        out, log = self.start(old_dns="0", fail_dns="1")
        self.assertIn("CALLER_EXIT=1", out)
        self.assertIn("FINAL_ENABLE=0", log)
        self.assertIn("CORE_STOP", log[log.index("DNS_RESTART"):])
        self.assertNotIn("DNS_APPLY", log)
        self.assertNotIn("启动完毕", log + out)

    def test_ipset_batch_retries_after_rejected_legacy_user_entries(self):
        body = r'''
base64_decode(){ base64 -d; }
ss_dns_warm_lists(){ :; }
get_wan0_cidr(){ echo 192.0.2.0/24; }
echo_date(){ echo "$*"; }
ipset(){
  echo "IPSET $*" >> "$LOG"
  if [ "$2" = -R ]; then
    while read -r op setname ip; do
      [ "$ip" != 999.1.2.3 ] || return 1
      echo "ROW $op $setname $ip" >> "$LOG"
    done
  else
    case "$4" in 999.1.2.3|0.0.0.0/0|192.0.2.3/90) return 1 ;; esac
  fi
  return 0
}
ss_basic_server_ip=203.0.113.9
add_white_black_ip
ss_wan_black_ip=$(printf '%s\n' 999.1.2.3 0.0.0.0/0 192.0.2.3/90 203.0.113.7 | base64)
ss_wan_white_ip=$(printf '%s' '198.51.100.8' | base64)
add_white_black_ip
'''
        out, log = run_shell(body)
        self.assertEqual(log.count("IPSET -! -R"), 2)
        self.assertIn("ROW add white_list 203.0.113.9", log)
        self.assertIn("IPSET -! add white_list 203.0.113.9", log)
        self.assertIn("IPSET -! add black_list 203.0.113.7", log)
        self.assertIn("IPSET -! add white_list 198.51.100.8", log)
        self.assertIn("3 项", out)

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
        # An early NAT failure has not created the mangle chains. A real -F
        # then returns failure and skips -X; verify the resulting state instead.
        state = json.loads(next(line.split("=", 1)[1] for line in output.splitlines()
                                if line.startswith("FIREWALL_SNAPSHOT=")))
        for table, chains in state["tables"].items():
            self.assertFalse(any(name.startswith(("SHADOWSOCKS", "SS_HOLD", "SS_QR"))
                                 for name in chains), (table, chains))
            self.assertFalse(any("SHADOWSOCKS" in " ".join(row)
                                 for rows in chains.values() for row in rows), (table, chains))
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
