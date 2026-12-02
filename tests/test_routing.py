"""Run with Python 3 on Linux/WSL. Executes production shell functions with mocked router commands.

No host firewall or router is modified. These tests verify rule generation, ordering,
failure rollback and runtime diagnostics; they cannot prove ARM/kernel/network behavior.
"""
from pathlib import Path
import re
import shlex
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "shadowsocks/ss/ssconfig.sh").read_text(encoding="utf-8")
FUNCTIONS = "\n".join(re.findall(r"(?ms)^[a-zA-Z_][\w]*\(\)\s*\{.*?^\}", SOURCE))
FUNCTIONS = FUNCTIONS.replace("/koolshare/scripts/ss_udp_", str(ROOT / "shadowsocks/scripts/ss_udp_"))
MOCKS = r'''
declare -A DB
declare -a MANGLE_RULES=()
echo_date(){ :; }
dbus(){
  case "$1" in
    get) printf '%s' "${DB[$2]}" ;;
    list) for key in "${!DB[@]}"; do [[ "$key" == "$2"* ]] && echo "$key=${DB[$key]}"; done ;;
    set) DB[${2%%=*}]=${2#*=} ;;
    remove) unset 'DB[$2]' ;;
  esac
  return 0
}
ss_config_get(){ dbus get "$1"; }
ss_config_list(){ dbus list "$1"; }
iptables(){
  printf 'iptables %s\n' "$*" >> "$LOG"
  [[ -n "$FAIL_RULE" && "$*" == *"$FAIL_RULE"* ]] && return 1
  if [[ "$1 $2" == '-t mangle' ]]; then
    case "$3" in
      -A) MANGLE_RULES+=("${*:3}") ;;
      -I) MANGLE_RULES=("-A $4 ${*:6}" "${MANGLE_RULES[@]}") ;;
      -F) local -a kept=(); local row; for row in "${MANGLE_RULES[@]}"; do [[ "$row" == "-A $4 "* ]] || kept+=("$row"); done; MANGLE_RULES=("${kept[@]}") ;;
    esac
  fi
  case " $* " in
    *' -D '*) return 1 ;;
    *' -S PREROUTING '*) if [[ ${HOOKS+x} ]]; then printf '%s\n' "$HOOKS"; else printf '%s\n' "${MANGLE_RULES[@]}" | sed -n '/^-A PREROUTING /p'; fi ;;
    *' -S '*) if [[ ${TP_RULES+x} ]]; then printf '%s\n' "$TP_RULES"; else printf '%s\n' "${MANGLE_RULES[@]}"; fi ;;
    *' -nvxL PREROUTING '*) echo "${GAME_COUNT:-0} 0 SHADOWSOCKS udp -- * * 0.0.0.0/0 0.0.0.0/0 multiport dports 7777" ;;
    *' -nvxL SHADOWSOCKS_FWD_CHN '*) printf '%s\n' "${FWD_COUNT:-0} 0 RETURN udp -- * * 0.0.0.0/0 0.0.0.0/0" "9000 0 RETURN all -- * * 0.0.0.0/0 0.0.0.0/0 match-set chnroute dst" "9000 0 RETURN udp -- * * 192.168.1.1 0.0.0.0/0" ;;
    *' -nvxL SHADOWSOCKS_FWD_HOM '*) echo "${FWD_HOME_COUNT:-0} 0 RETURN udp -- * * 0.0.0.0/0 0.0.0.0/0" ;;
    *' -nvxL SHADOWSOCKS_FWD_'*) echo "0 0 RETURN udp -- * * 0.0.0.0/0 0.0.0.0/0" ;;
    *' -nvxL SHADOWSOCKS_FWD '*) echo "9000 0 RETURN all -- * * 0.0.0.0/0 0.0.0.0/0" ;;
    *' -nvxL '*) echo "${TP_COUNT:-0} 0 TPROXY udp -- * * 0.0.0.0/0 0.0.0.0/0" ;;
  esac
  return 0
}
ip6tables(){ printf 'ip6tables %s\n' "$*" >> "$LOG"; return 0; }
ip(){
  printf 'ip %s\n' "$*" >> "$LOG"
  case "$*" in
    'rule show') printf '%s\n' "$RULES" ;;
    'route show table 310') printf '%s\n' "$ROUTES" ;;
    'rule add priority 100 fwmark 0x07 table 310') [[ "$FAIL_IP" == rule ]] && return 1; RULES="${RULES}${RULES:+$'\n'}100: from all fwmark 0x7 lookup 310" ;;
    'route add local 0.0.0.0/0 dev lo table 310') [[ "$FAIL_IP" == route ]] && return 1; ROUTES='local default dev lo scope host' ;;
    'rule del priority '*' fwmark 0x07 table 310') RULES=$(printf '%s\n' "$RULES" | awk -v p="$4" '!($1==p":" && $0 ~ /from all fwmark (0x0*7|7)(\/0xffffffff)? lookup 310$/)') ;;
    'route del local 0.0.0.0/0 dev lo table 310') ROUTES='' ;;
  esac
  return 0
}
ipset(){ echo '1.0.0.0/8'; }
nvram(){ [[ "$2" == ipv6_service ]] && echo "${IPV6:-disabled}"; }
load_tproxy(){ [[ "$FAIL_TPROXY" != 1 ]]; }
close_in_five(){ exit 90; }
sleep(){ :; }
date(){ [[ "$1" == +%s ]] && echo "${NOW:-1000}" || echo '12:00:00'; }
'''


def run_shell(body, *, db=None, values=None):
    with tempfile.TemporaryDirectory() as tmp:
        log = Path(tmp) / "commands"
        assignments = f"LOG={shlex.quote(str(log))}\n"
        assignments += f"SS_UDP_RULES_FILE={shlex.quote(str(Path(tmp) / 'udp.expected'))}\n"
        assignments += "\n".join(f"{k}={shlex.quote(str(v))}" for k, v in (values or {}).items())
        assignments += "\n" + "\n".join(f"DB[{shlex.quote(k)}]={shlex.quote(str(v))}" for k, v in (db or {}).items())
        body = body.replace("/koolshare/scripts/ss_udp_", str(ROOT / "shadowsocks/scripts/ss_udp_"))
        body = body.replace("/koolshare/scripts/ss_socket.sh", str(ROOT / "shadowsocks/scripts/ss_socket.sh"))
        script = FUNCTIONS + "\n" + MOCKS + "\n" + assignments + "\n" + body
        result = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=10)
        if result.returncode:
            raise AssertionError(f"shell exit {result.returncode}: {result.stderr}\n{result.stdout}")
        return result.stdout, log.read_text() if log.exists() else ""


class RoutingTests(unittest.TestCase):
    def apply(self, **overrides):
        defaults = dict(ss_basic_type="3", ss_basic_mode="2", ss_acl_default_port="all", ss_basic_udp_sync="2",
                        ss_basic_udp_sync_game_port="27015,7777-7778", mangle="1", SS_UDP_REQ="2", ip_prefix_hex="0xc0a80100/0xffffff00")
        db = overrides.pop("db", {})
        defaults.update(overrides)
        return run_shell('apply_nat_rules\nprintf "STATE=%s\\nTEXT=%s\\n" "${DB[ss_runtime_udp_state]}" "${DB[ss_runtime_udp_text]}"', db=db, values=defaults)

    def test_ssh_validation(self):
        for value in ["22", "2222", "65535"]:
            out, _ = run_shell(f"validate_ssh_port {shlex.quote(value)}")
            self.assertEqual(out, value)
        for value in ["0", "022", "65536", "1;bad", "-22", "22,2222", "999999999999999999"]:
            out, _ = run_shell(f"if validate_ssh_port {shlex.quote(value)}; then echo bad; else echo rejected; fi")
            self.assertEqual(out.strip(), "rejected")

    def test_ssh_bypass_precedes_proxy_and_guards(self):
        _, log = self.apply(ss_basic_ssh_bypass="1", ss_basic_ssh_port="2222", IPV6="native")
        for chain in ["SHADOWSOCKS", "SHADOWSOCKS_EXT", "SHADOWSOCKS_OUT"]:
            first = next(line for line in log.splitlines() if line.startswith(f"iptables -t nat -A {chain} "))
            self.assertIn("--dport 2222 -j RETURN", first)
        self.assertIn("iptables -t nat -A OUTPUT -p tcp -j SHADOWSOCKS_OUT", log)
        for tool, chain in [("iptables", "SHADOWSOCKS_FWD"), ("ip6tables", "SHADOWSOCKS_IPV6")]:
            bypass = log.index(f"{tool} -t filter -A {chain} -p tcp --dport 2222 -j RETURN")
            reject = log.index("-j REJECT", bypass)
            self.assertLess(bypass, reject)

    def test_disabled_ssh_does_not_bypass(self):
        _, log = self.apply(ss_basic_ssh_bypass="0")
        self.assertNotIn("--dport 22 ", log)

    def test_invalid_ssh_falls_back_to_22(self):
        _, log = self.apply(ss_basic_ssh_bypass="1", ss_basic_ssh_port="08")
        self.assertIn("--dport 22 -j RETURN", log)
        self.assertNotIn("--dport 08", log)

    def test_udp_default_ports_match_tcp(self):
        _, log = self.apply(ss_acl_default_port="443,8443", db={"ss_acl_default_port": "443,8443"})
        self.assertIn("-A SHADOWSOCKS -p udp -m multiport --dport 443,8443 -j SHADOWSOCKS_CHN", log)
        self.assertIn("-A SHADOWSOCKS_FWD -p udp -m multiport --dport 443,8443 -g SHADOWSOCKS_FWD_CHN", log)
        self.assertIn("-I FORWARD 1 -i br+ -j SHADOWSOCKS_FWD", log)

    def test_game_acl_does_not_expand_other_quic_hosts(self):
        _, log = self.apply(ss_basic_type="0", game_on="3", db={
            "ss_acl_mode_1": "3", "ss_acl_ip_1": "192.168.1.8", "ss_acl_port_1": "all",
            "ss_acl_mode_2": "5", "ss_acl_ip_2": "192.168.1.9", "ss_acl_port_2": "all",
            "ss_acl_default_mode": "2", "ss_acl_default_port": "all"})
        self.assertIn("-A SHADOWSOCKS_GLO -p udp ! --dport 443 -m set ! --match-set black_list dst -j RETURN", log)
        self.assertNotIn("-A SHADOWSOCKS_GAM -p udp ! --dport", log)
        self.assertIn("-A SHADOWSOCKS -s 192.168.1.8 -p udp -g SHADOWSOCKS_GAM", log)

    def test_limited_acl_guard_keeps_port_scope(self):
        _, log = self.apply(db={"ss_acl_mode_1": "2", "ss_acl_ip_1": "192.168.1.8", "ss_acl_port_1": "443",
                                "ss_acl_default_mode": "2", "ss_acl_default_port": "all"})
        self.assertIn("-A SHADOWSOCKS_FWD -s 192.168.1.8 -p udp -m multiport --dport 443 -g SHADOWSOCKS_FWD_CHN", log)
        self.assertNotIn("-A SHADOWSOCKS_FWD -s 192.168.1.8 -j RETURN", log)

    def test_remaining_hosts_game_mode_when_sync_off(self):
        _, log = self.apply(ss_basic_type="0", game_on="3", ss_basic_udp_sync="0", ss_acl_default_mode="3", db={
            "ss_acl_mode_1": "0", "ss_acl_ip_1": "192.168.1.8", "ss_acl_port_1": "all",
            "ss_acl_default_mode": "3", "ss_acl_default_port": "all"})
        self.assertIn("-A SHADOWSOCKS -s 192.168.1.8 -p udp -j RETURN", log)
        self.assertIn("-A SHADOWSOCKS -p udp -j SHADOWSOCKS_GAM", log)

    def test_quic_guard_fallback_when_tproxy_unavailable(self):
        out, log = self.apply(FAIL_TPROXY="1")
        self.assertIn("STATE=degraded_kernel", out)
        self.assertNotIn("-I PREROUTING 1 -i br+ -p udp", log)
        self.assertIn("-A SHADOWSOCKS_FWD_CHN -p udp --dport 443 -j REJECT --reject-with icmp-port-unreachable", log)

    def test_guard_white_black_region_precedence(self):
        _, log = self.apply()
        white = log.index("-A SHADOWSOCKS_FWD -m set --match-set white_list dst -j RETURN")
        black = log.index("-A SHADOWSOCKS_FWD_CHN -m set --match-set black_list dst -p udp -j REJECT")
        region = log.index("-A SHADOWSOCKS_FWD_CHN -m set --match-set chnroute dst -j RETURN")
        self.assertLess(white, black)
        self.assertLess(black, region)

    def test_policy_route_failures_never_attach_udp(self):
        for failure in ["route", "rule"]:
            out, log = self.apply(FAIL_IP=failure)
            self.assertIn("STATE=degraded_kernel", out)
            self.assertNotIn("-I PREROUTING 1 -i br+ -p udp", log)
            if failure == "rule":
                self.assertIn("route del local 0.0.0.0/0 dev lo table 310", log)

    def test_foreign_table_rule_detected(self):
        out, log = self.apply(RULES="1200: from 10.0.0.0/8 lookup 310")
        self.assertIn("STATE=degraded_kernel", out)
        self.assertNotIn("rule add fwmark", log)

    def test_overlapping_fwmark_mask_detected(self):
        out, log = self.apply(RULES="100: from all fwmark 0x1/0x1 lookup 100")
        self.assertIn("STATE=degraded_kernel", out)
        self.assertNotIn("rule add fwmark", log)

    def test_mixed_route_table_detected(self):
        out, log = self.apply(ROUTES="local default dev lo scope host\n10.8.0.0/16 dev tun0")
        self.assertIn("STATE=degraded_kernel", out)
        self.assertNotIn("rule add fwmark", log)

    def test_rule_failure_rolls_back_udp_only(self):
        for failure in ["-A SHADOWSOCKS_CHN -p udp -m set !", "-I PREROUTING 1 -i br+ -p udp --dport 443"]:
            out, log = self.apply(FAIL_RULE=failure)
            self.assertIn("STATE=degraded_kernel", out)
            self.assertIn("-t mangle -F SHADOWSOCKS_CHN", log)
            self.assertNotIn("-t nat -F SHADOWSOCKS", log)

    def test_cleanup_preserves_unrelated_table_rules(self):
        _, log = run_shell("clear_udp_route", values={"RULES": "1200: from 10.0.0.0/8 lookup 310\n32765: from all fwmark 0x7 lookup 310"})
        deletes = [x for x in log.splitlines() if x.startswith("ip rule del")]
        self.assertEqual(deletes, ["ip rule del priority 32765 fwmark 0x07 table 310"])
        self.assertNotIn("ip route del", log)

    def test_cleanup_preserves_foreign_table_local_route(self):
        _, log = run_shell("clear_udp_route", values={"RULES": "1200: from 10.0.0.0/8 lookup 310", "ROUTES": "local default dev lo scope host"})
        self.assertNotIn("ip rule del", log)
        self.assertNotIn("ip route del", log)

    def test_aggregate_generation_removed(self):
        self.assertNotRegex(SOURCE, r'["\']?observatory["\']?\s*:')
        self.assertNotRegex(SOURCE, r'["\']?balancers["\']?\s*:')
        self.assertIn("'. + {outbounds: $outbounds}'", SOURCE)

    def test_hysteria_preamble_forces_saved_udp_off(self):
        preamble = SOURCE[:SOURCE.index("# SSH 跳过匹配目的 TCP 端口")]
        preamble = re.sub(r'(?m)^(?:source|\.)\s+.*$', '', preamble)
        out, _ = run_shell(preamble + '\ninitialize_runtime\nprintf "SYNC=%s SAVED=%s MANGLE=%s\\n" "$ss_basic_udp_sync" "${DB[ss_basic_udp_sync]}" "$mangle"',
                           values={"ss_basic_type": "4", "ss_basic_trojan_binary": "Hysteria2", "ss_basic_udp_sync": "3", "ss_basic_mode": "2"})
        self.assertIn("SYNC=0 SAVED=0 MANGLE=", out)

    def test_direct_acl_and_modes_keep_udp_dispatch(self):
        for mode, chain in [("1", "GFW"), ("2", "CHN"), ("5", "GLO"), ("6", "HOM")]:
            _, log = self.apply(ss_basic_mode=mode, ss_acl_default_mode=mode, db={
                "ss_acl_mode_1": "0", "ss_acl_ip_1": "192.168.1.8", "ss_acl_port_1": "all",
                "ss_acl_default_mode": mode, "ss_acl_default_port": "all"})
            self.assertIn("-A SHADOWSOCKS -s 192.168.1.8 -p udp -j RETURN", log)
            self.assertIn(f"-A SHADOWSOCKS -p udp -j SHADOWSOCKS_{chain}", log)


class ProbeTests(unittest.TestCase):
    def probe(self, *, state="quic", rules=None, hooks=None, tp_rules=None, listener=True, db=None, extra=None,
              current_rules=None, expected_rules=None):
        source = (ROOT / "shadowsocks/ss/cru/udp.sh").read_text(encoding="utf-8")
        source = source.replace("source /koolshare/scripts/base.sh", "")
        source = re.sub(r"(?ms)^proc_udp_has_3333\(\)\{.*?^\}", f"proc_udp_has_3333(){{ return {0 if listener else 1}; }}", source)
        source = source.replace("\texit 0", '\tprintf "PROBE=%s\\nTEXT=%s\\n" "$PROBE" "$PTEXT"\n\texit 0')
        normal_hooks = "-A PREROUTING -i br+ -p udp --dport 443 -j SHADOWSOCKS"
        if state == "quic_game":
            normal_hooks += "\n-A PREROUTING -i br+ -p udp -m multiport --dports 7777 -j SHADOWSOCKS"
        dispatch = "-A SHADOWSOCKS -p udp --dport 53 -j RETURN\n-A SHADOWSOCKS -p udp -j SHADOWSOCKS_CHN"
        target = "-A SHADOWSOCKS_CHN -p udp -j TPROXY --on-port 3333 --tproxy-mark 0x7"
        actual_hooks = normal_hooks if hooks is None else hooks
        if current_rules is None:
            current_rules = actual_hooks + "\n" + dispatch + "\n" + (target if tp_rules is None else tp_rules)
        if expected_rules is None:
            expected_rules = normal_hooks + "\n" + dispatch + "\n" + target
        values = {"RULES": rules if rules is not None else "100: from all fwmark 0x7 lookup 310",
                  "ROUTES": "local default dev lo scope host",
                  "HOOKS": actual_hooks, "TP_RULES": current_rules}
        values.update(extra or {})
        settings = {"ss_basic_enable": "1", "ss_runtime_udp_state": state}
        settings.update(db or {})
        # The baseline is an independent successful application, not the damaged
        # rule set under test. Production normalizes both through the same reader.
        baseline = subprocess.run(["awk", "-f", str(ROOT / "shadowsocks/scripts/ss_udp_rules.awk")],
                                  input=expected_rules, text=True, capture_output=True, check=True).stdout
        setup = 'printf %s ' + shlex.quote(baseline) + ' > "$SS_UDP_RULES_FILE"\n'
        return run_shell(setup + source, db=settings, values=values)[0]

    def test_quic_checks_listener(self):
        self.assertIn("PROBE=fail", self.probe(listener=False))

    def test_quic_requires_correct_mark_not_just_table(self):
        self.assertIn("PROBE=fail", self.probe(rules="1200: from all fwmark 0x8 lookup 310"))

    def test_other_plugin_tproxy_does_not_mask_missing_rules(self):
        self.assertIn("PROBE=fail", self.probe(tp_rules="-A OTHER -p udp -j TPROXY --on-port 3333"))

    def test_quic_hook_is_required(self):
        self.assertIn("PROBE=fail", self.probe(hooks="-A PREROUTING -i br+ -p udp -j SHADOWSOCKS"))

    def test_valid_quic_ready_without_claiming_remote_success(self):
        out = self.probe()
        self.assertIn("PROBE=ok", out)
        self.assertIn("不验证远端UDP应答", out)

    def test_large_counters_flow_then_idle(self):
        extra = {"TP_COUNT": "1000000000", "NOW": "1000"}
        db = {"ss_runtime_udp_probe_tproxy_prev": "4999999900", "ss_runtime_udp_probe_tproxy_prev_t": "900"}
        self.assertIn("PROBE=flow", self.probe(db=db, extra=extra))
        db["ss_runtime_udp_probe_tproxy_prev"] = "5000000000"
        self.assertIn("PROBE=ok", self.probe(db=db, extra=extra))

    def test_game_unmatched_warning_is_qualified(self):
        hooks = "-A PREROUTING -i br+ -p udp --dport 443 -j SHADOWSOCKS\n-A PREROUTING -i br+ -p udp -m multiport --dports 7777 -j SHADOWSOCKS"
        out = self.probe(state="quic_game", hooks=hooks, extra={"FWD_COUNT": "150", "FWD_HOME_COUNT": "100"})
        self.assertIn("PROBE=warn", out)
        self.assertIn("也可能来自其它应用", out)
        self.assertIn("代理目标范围内未接管UDP累计250包", out)
        self.assertNotIn("境外UDP", out)

    def test_direct_and_parent_guard_returns_do_not_trigger_game_warning(self):
        hooks = "-A PREROUTING -i br+ -p udp --dport 443 -j SHADOWSOCKS\n-A PREROUTING -i br+ -p udp -m multiport --dports 7777 -j SHADOWSOCKS"
        out = self.probe(state="quic_game", hooks=hooks)
        self.assertIn("PROBE=ok", out)
        self.assertNotIn("请核对真实目的端口", out)


if __name__ == "__main__":
    unittest.main(verbosity=2)
