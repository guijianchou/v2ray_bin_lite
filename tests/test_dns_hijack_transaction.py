"""Production DNS rule transactions with mutable firewall fixtures; no host writes."""
import unittest

from test_routing import run_shell


MOCK = r'''
declare -a DNS_ROWS=()
declare -A DNS_CHAINS=()
DNS_ROWS+=("-A PREROUTING -p tcp -j SHADOWSOCKS" "-A PREROUTING -i tun0 -p udp --dport 53 -j OTHER_DNS")
DNS_CHAINS[OTHER_DNS]=1
ifconfig(){
  if [[ $# == 0 ]]; then printf 'br0 Link\nbr1 Link\n';
  elif [[ "$1" == br0 ]]; then echo ' inet addr:192.168.1.1 Mask:255.255.255.0';
  else echo " inet addr:${BR1_ADDRESS:-192.168.2.1} Mask:255.255.255.0"; fi
}
clean_legacy_dns_force(){ :; }
iptables(){
  printf 'iptables %s\n' "$*" >> "$LOG"
  [[ -n "$FAIL_RULE" && "$*" == *"$FAIL_RULE"* ]] && return 1
  local op="$3" chain="$4" row index=0 seen=0
  local -a retained=()
  case "$op" in
    -N) [[ ${DNS_CHAINS[$chain]+x} ]] && return 1; DNS_CHAINS[$chain]=1 ;;
    -A) [[ "$SILENT_DROP" == "$chain" ]] || DNS_ROWS+=("${*:3}") ;;
    -I) DNS_ROWS=("-A $chain ${*:6}" "${DNS_ROWS[@]}") ;;
    -F) for row in "${DNS_ROWS[@]}"; do [[ "$row" == "-A $chain "* ]] || retained+=("$row"); done; DNS_ROWS=("${retained[@]}") ;;
    -X) unset 'DNS_CHAINS[$chain]' ;;
    -D)
      for row in "${DNS_ROWS[@]}"; do
        if [[ "$row" == "-A $chain "* ]]; then ((index++)); fi
        if [[ "$row" == "-A $chain "* && "$index" == "$5" ]]; then seen=1; else retained+=("$row"); fi
      done
      DNS_ROWS=("${retained[@]}"); [[ "$seen" == 1 ]] ;;
    -L)
      printf 'Chain PREROUTING\nnum pkts bytes target prot opt in out source destination\n'
      for row in "${DNS_ROWS[@]}"; do
        [[ "$row" == '-A PREROUTING '* ]] || continue
        ((index++)); printf '%s 0 0 %s udp -- * * 0.0.0.0/0 0.0.0.0/0\n' "$index" "${row##* -j }"
      done ;;
    -S)
      for chain in "${!DNS_CHAINS[@]}"; do printf '%s\n' "-N $chain"; done
      printf '%s\n' "${DNS_ROWS[@]}" ;;
  esac
  return 0
}
'''


def apply_dns(**values):
    settings = {"ss_basic_dns_hijack": "1", "INSET_NU": "1", **values}
    body = MOCK + '\nchromecast; result=$?\nprintf "RESULT=%s STATE=%s TEXT=%s\\n" "$result" "${DB[ss_runtime_dns_state]}" "${DB[ss_runtime_dns_text]}"\nprintf "ROW=%s\\n" "${DNS_ROWS[@]}"\n'
    return run_shell(body, values=settings)


class DnsHijackTransactionTests(unittest.TestCase):
    def test_success_only_after_all_bridges_are_prepared_and_verified(self):
        out, log = apply_dns()
        self.assertIn("RESULT=0 STATE=default", out)
        self.assertLess(log.index("-A SHADOWSOCKS_DNS_1"), log.index("-I PREROUTING"))
        self.assertIn("--to 192.168.1.1:53", out)
        self.assertIn("--to 192.168.2.1:53", out)
        self.assertIn("-t nat -S", log)

    def test_each_create_dnat_and_hook_failure_rolls_back_only_dns(self):
        for failure in ("-N SHADOWSOCKS_DNS_0", "-A SHADOWSOCKS_DNS_0", "-A SHADOWSOCKS_DNS_1",
                        "-I PREROUTING 2", "-I PREROUTING 3"):
            with self.subTest(failure=failure):
                out, log = apply_dns(FAIL_RULE=failure)
                self.assertIn("RESULT=1 STATE=fail", out)
                self.assertNotIn("ROW=-A SHADOWSOCKS_DNS_", out)
                self.assertNotIn("-j SHADOWSOCKS_DNS_", out)
                self.assertIn("ROW=-A PREROUTING -p tcp -j SHADOWSOCKS", out)
                self.assertIn("-j OTHER_DNS", out)
                self.assertNotIn("-F SHADOWSOCKS\n", log)

    def test_readback_catches_silent_missing_rule(self):
        out, _ = apply_dns(SILENT_DROP="SHADOWSOCKS_DNS_1")
        self.assertIn("RESULT=1 STATE=fail", out)
        self.assertNotIn("-j SHADOWSOCKS_DNS_", out)

    def test_invalid_bridge_address_never_attaches_partial_rules(self):
        out, log = apply_dns(BR1_ADDRESS="999.1.1.1")
        self.assertIn("RESULT=1 STATE=fail", out)
        self.assertNotIn("-I PREROUTING", log)

    def test_disabled_option_has_no_dns_hooks(self):
        out, _ = apply_dns(ss_basic_dns_hijack="0")
        self.assertIn("RESULT=0 STATE=off", out)
        self.assertNotIn("SHADOWSOCKS_DNS_", out)

    def test_load_nat_preserves_dns_failure_but_not_tcp_failure(self):
        body = '''
iptables(){ echo '1 0 0 VSERVER tcp -- * * 0.0.0.0/0 0.0.0.0/0'; }
add_white_black_ip(){ :; }
apply_nat_rules(){ return "$NAT_RESULT"; }
chromecast(){ dbus set ss_runtime_dns_state=fail; return 1; }
load_nat; printf 'RESULT=%s DNS=%s\n' "$?" "${DB[ss_runtime_dns_state]}"
'''
        self.assertIn("RESULT=0 DNS=fail", run_shell(body, values={"NAT_RESULT": "0"})[0])
        self.assertIn("RESULT=1 DNS=", run_shell(body, values={"NAT_RESULT": "1"})[0])

    def test_apply_cleanup_failure_does_not_flush_still_hooked_dns(self):
        body = MOCK + '''
DNS_CHAINS[SHADOWSOCKS_DNS_0]=1
DNS_ROWS+=("-A PREROUTING -i br0 -p udp --dport 53 -j SHADOWSOCKS_DNS_0")
DNS_ROWS+=("-A SHADOWSOCKS_DNS_0 -p udp -j DNAT --to 192.168.1.1:53")
chromecast; printf 'RESULT=%s STATE=%s\n' "$?" "${DB[ss_runtime_dns_state]}"
printf 'ROW=%s\n' "${DNS_ROWS[@]}"
'''
        out, log = run_shell(body, values={"ss_basic_dns_hijack": "1", "FAIL_RULE": "-D PREROUTING"})
        self.assertIn("RESULT=1 STATE=fail", out)
        self.assertIn("-j SHADOWSOCKS_DNS_0", out)
        self.assertIn("--to 192.168.1.1:53", out)
        self.assertNotIn("-F SHADOWSOCKS_DNS_0", log)


if __name__ == "__main__":
    unittest.main(verbosity=2)
