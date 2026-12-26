"""Exercise real rule generation/repair against isolated stateful firewall data."""
import json
from pathlib import Path
import shlex
import subprocess
import tempfile
import unittest

from test_routing import ROOT, SOURCE, run_shell
from test_guard_packets import Rules


SNAP = """
printf 'SNAP='
cat "$FIREWALL_STATE"
printf '\\n'
"""

STOP_STUBS = """
ss_stage_begin(){ :; }
ss_stage_elapsed(){ :; }
kill_process(){ :; }
remove_ss_trigger_job(){ :; }
remove_ss_reboot_job(){ :; }
restore_conf(){ :; }
umount_dnsmasq_now(){ :; }
restart_dnsmasq(){ :; }
kill_cron_job(){ :; }
ss_udp_state_publish_stop(){ :; }
"""


def snapshot(out):
    return json.loads(next(line[5:] for line in out.splitlines() if line.startswith("SNAP=")))


def rules_from(state):
    lines = []
    for table, chains in state["tables"].items():
        for chain, rows in chains.items():
            lines.append(f"iptables -t {table} -N {chain}")
            lines.extend(f"iptables -t {table} -A {chain} {' '.join(row)}" for row in rows)
    return Rules("\n".join(lines))


class UdpGuard546Tests(unittest.TestCase):
    def run_case(self, body, *, mode="5", tier="2", auto="1", game="7777-7778", db=None, timeout=60, **extra):
        values = dict(ss_basic_type="3", ss_basic_mode=mode, ss_basic_udp_sync=tier,
                      ss_basic_quic_auto=auto, ss_basic_v2ray_use_json="0", ss_basic_v2ray_protocol="vless",
                      ss_basic_v2ray_network="tcp", ss_basic_v2ray_headtype_tcp="none",
                      ss_basic_v2ray_network_security="reality", ss_basic_v2ray_network_flow="xtls-rprx-vision",
                      ss_acl_default_port="all", ss_acl_default_mode=mode,
                      ss_basic_udp_sync_game_port=game, ss_basic_dns_hijack="0")
        values.update(extra)
        saved = dict(ss_acl_default_mode=mode, ss_acl_default_port="all")
        saved.update(db or {})
        out, log = run_shell("""base64_decode(){ base64 -d; }
nvram(){ case "$2" in lan_ipaddr) echo 192.168.1.1;; ipv6_service) echo disabled;; esac; }
ifconfig(){ :; }
initialize_runtime
""" + body + SNAP, values=values, db=saved, timeout=timeout)
        return out, rules_from(snapshot(out)), log

    def test_guard_failure_preserves_udp443_game_blacklist_tproxy(self):
        for auto, tier in [("1", "2"), ("1", "3"), ("0", "2"), ("0", "3")]:
            with self.subTest(auto=auto, tier=tier):
                out, rules, _ = self.run_case("""
FAIL_RULE='-I FORWARD 1 -i br+ -p udp --dport 443 -j SHADOWSOCKS_QUIC_GUARD'
apply_nat_rules || exit 1
printf 'RESULT=%s:%s:%s\\n' "$SS_QUIC_AUTO_ACTIVE" "$mangle" "$SS_QUIC_AUTO_REASON"
""", auto=auto, tier=tier)
                self.assertIn("RESULT=0:1:guard_failed", out)
                if auto == "1":
                    self.assertEqual(rules.verdict("mangle", "PREROUTING"), "TPROXY")
                else:
                    # Static plain Vision keeps the UDP/443 skip and FORWARD reject.
                    self.assertEqual(rules.verdict("mangle", "PREROUTING"), "RETURN")
                self.assertEqual(rules.verdict("mangle", "PREROUTING", port=27015, sets={"black_list"}), "TPROXY")
                self.assertEqual(rules.verdict("mangle", "PREROUTING", sets={"white_list"}), "RETURN")
                if tier == "3":
                    self.assertEqual(rules.verdict("mangle", "PREROUTING", port=7777), "TPROXY")

    def test_static_vision_preserves_blacklist_without_valid_game(self):
        for tier, game in [("2", ""), ("3", "bad"), ("3", "7777")]:
            with self.subTest(tier=tier, game=game):
                _, rules, _ = self.run_case("apply_nat_rules || exit 1\n", auto="0", tier=tier, game=game)
                self.assertEqual(rules.verdict("mangle", "PREROUTING"), "RETURN")
                self.assertEqual(rules.verdict("filter", "FORWARD", state="ESTABLISHED"), "REJECT")
                self.assertEqual(rules.verdict("mangle", "PREROUTING", port=27015, sets={"black_list"}), "TPROXY")

    def test_guard_repair_validates_order_and_all_children(self):
        out, _, _ = self.run_case("""
apply_nat_rules || exit 1
ss_quic_guard_check || exit 2
iptables -t filter -I FORWARD 1 -m conntrack --ctstate ESTABLISHED -j ACCEPT
ss_quic_guard_check && exit 3
ss_quic_guard_ensure || exit 4
ss_quic_guard_check || exit 5
iptables -t filter -F SHADOWSOCKS_QGUARD_GLO
ss_quic_guard_check && exit 6
ss_quic_guard_ensure || exit 7
ss_quic_guard_check || exit 8
printf 'REPAIRED\\n'
""")
        self.assertIn("REPAIRED", out)

    def test_query_error_and_missing_baseline_are_failures(self):
        out, _, _ = self.run_case("""
apply_nat_rules || exit 1
FAIL_RULE='-t filter -S FORWARD'
ss_quic_guard_check && exit 2
ss_quic_guard_ensure && exit 3
FAIL_RULE=''
rm -f "$SS_QUIC_GUARD_FILE"
ss_quic_guard_ensure && exit 4
printf 'REJECTED_UNKNOWN\\n'
""")
        self.assertIn("REJECTED_UNKNOWN", out)

    def test_hold_keeps_frozen_acl_and_sets_during_flush(self):
        out, rules, _ = self.run_case("""
apply_nat_rules || exit 1
ss_firewall_hold_begin || exit 2
flush_nat keep_chnroute
# Live sets change under the old policy: the hold must still use copied sets.
ipset flush white_list
ipset add white_list 8.8.8.8
ss_firewall_hold_begin || exit 3
""", db={"ss_acl_mode_1": "0", "ss_acl_ip_1": "192.168.1.10", "ss_acl_port_1": "all"})
        state = snapshot(out)
        self.assertEqual(state["sets"]["ss_hold_white_list"], ["1.0.0.0/8"])
        self.assertEqual(state["sets"]["white_list"], ["8.8.8.8"])
        self.assertEqual(rules.verdict("filter", "FORWARD"), "REJECT")
        self.assertEqual(rules.verdict("filter", "FORWARD", proto="tcp"), "REJECT")
        self.assertEqual(rules.verdict("filter", "FORWARD", src="192.168.1.10"), "RETURN")
        self.assertEqual(rules.verdict("filter", "FORWARD", sets={"ss_hold_white_list"}), "RETURN")

    def test_hold_retry_promotes_hook_and_stop_releases_it(self):
        out, rules, _ = self.run_case("""
apply_nat_rules || exit 1
ss_firewall_hold_begin || exit 2
iptables -t filter -I FORWARD 1 -p udp -j ACCEPT
ss_firewall_hold_begin || exit 3
ss_guard_hook_first SS_HOLD all || exit 4
ss_firewall_hold_end || exit 5
[ ! -e "$SS_FIREWALL_HOLD_FILE" ] || exit 6
printf 'RELEASED\\n'
""")
        self.assertIn("RELEASED", out)
        self.assertNotIn("SS_HOLD", rules.tables["filter"])

    def test_partial_repair_stays_attached_and_hold_freezes_it(self):
        out, rules, _ = self.run_case("""
apply_nat_rules || exit 1
iptables -t filter -F SHADOWSOCKS_QGUARD_GLO
# Stage installation succeeds but rebuilding canonical chains fails.
FAIL_RULE='-N SHADOWSOCKS_QUIC_GUARD'
for retry in 1 2 3; do ss_quic_guard_ensure && exit 2; done
FAIL_RULE=''
iptables -t filter -S FORWARD | head -n 2 | tail -n 1 | grep -q -- '-j SS_QR_' || exit 3
[ "$(iptables -t filter -S | awk '$1=="-N" && $2 ~ /^SS_QR_/ {n++} END {print n}')" = 6 ] || exit 10
[ "$(iptables -t filter -S FORWARD | grep -c -- '-j SS_QR_')" = 1 ] || exit 11
# A partial old lifecycle can have lost NAT but still own this valid guard.
iptables -t nat -D PREROUTING -p tcp -j SHADOWSOCKS || exit 4
ss_firewall_hold_begin || exit 4
flush_nat keep_chnroute || exit 5
""")
        self.assertTrue(any(name.startswith("SS_HOLD_R_") for name in rules.tables["filter"]))
        self.assertFalse(any(name.startswith("SS_QR_") for name in rules.tables["filter"]))
        self.assertEqual(rules.verdict("filter", "FORWARD"), "REJECT")
        self.assertEqual(rules.verdict("filter", "FORWARD", sets={"ss_hold_white_list"}), "RETURN")

    def test_failed_apply_stop_preserves_hold_then_explicit_stop_releases(self):
        # Rebuild still keeps HOLD while apply is in progress. Disable after a
        # failed apply must clear SS_APPLY_IN_PROGRESS so hold_end runs.
        out, rules, _ = self.run_case(STOP_STUBS + """
apply_nat_rules || exit 1
ss_firewall_hold_begin || exit 2
SS_APPLY_IN_PROGRESS=1
disable_ss || exit 3
ss_guard_hook_first SS_HOLD all || exit 4
[ -s "$SS_FIREWALL_HOLD_FILE" ] || exit 5
SS_APPLY_IN_PROGRESS=0
disable_ss || exit 6
[ ! -e "$SS_FIREWALL_HOLD_FILE" ] || exit 7
printf 'STOP_RELEASED\\n'
""")
        self.assertIn("STOP_RELEASED", out)
        self.assertFalse(any(name.startswith("SS_HOLD") or name.startswith("SS_QR") for name in rules.tables["filter"]))
        self.assertFalse(any(name.startswith("ss_hold_") for name in snapshot(out)["sets"]))

    def test_close_in_five_releases_hold_after_failed_apply(self):
        self.assertIn("SS_APPLY_IN_PROGRESS=0", SOURCE[SOURCE.index("close_in_five(){"):SOURCE.index("close_in_five(){") + 900])
        out, rules, _ = self.run_case(STOP_STUBS + """
apply_nat_rules || exit 1
ss_firewall_hold_begin || exit 2
SS_APPLY_IN_PROGRESS=0
dbus set ss_basic_enable=0
disable_ss || exit 3
[ ! -e "$SS_FIREWALL_HOLD_FILE" ] || exit 4
iptables -t filter -S FORWARD | grep -q -- '-j SS_HOLD' && exit 5
printf 'CLOSE_RELEASED\\n'
""")
        self.assertIn("CLOSE_RELEASED", out)
        self.assertFalse(any(name.startswith("SS_HOLD") for name in rules.tables["filter"]))
        self.assertFalse(any(name.startswith("ss_hold_") for name in snapshot(out)["sets"]))

    def test_retired_abort_releases_hold_without_leaving_reject(self):
        out, rules, _ = self.run_case(STOP_STUBS + """
apply_nat_rules || exit 1
is_retired_node_selected(){ return 0; }
ss_precheck_candidate_config(){ :; }
ss_pre_stop(){ :; }
ss_udp_state_mark_rebuilding(){ :; }
pidof(){ echo 42; }
ss_basic_type=2
ss_basic_enable=1
dbus set ss_basic_enable=1
SS_DNS_CONFIG_REMOVED=0
( apply_ss ); echo APPLY_RC=$?
[ "$(dbus get ss_basic_enable)" = 1 ] || exit 3
[ ! -e "$SS_FIREWALL_HOLD_FILE" ] || exit 4
iptables -t filter -S FORWARD | grep -q -- '-j SS_HOLD' && exit 5
printf 'RETIRED_RELEASED\\n'
""")
        self.assertIn("RETIRED_RELEASED", out)
        self.assertFalse(any(name.startswith("SS_HOLD") for name in rules.tables["filter"]))

    def test_hold_begin_failure_discards_partial_ipsets(self):
        out, _, _ = self.run_case("""
apply_nat_rules || exit 1
FAIL_RULE='-t filter -N SS_HOLD'
ss_firewall_hold_begin && exit 2
FAIL_RULE=''
for set_name in white_list black_list gfwlist chnroute; do
  ipset list "ss_hold_$set_name" >/dev/null 2>&1 && exit 3
done
iptables -t filter -S | grep -q SS_HOLD && exit 4
ipset(){
  case " $* " in *" list gfwlist "*|*" list gfwlist") return 1 ;; esac
  python3 "$FIREWALL_MODEL" ipset "$@"
}
ss_firewall_hold_begin && exit 5
for set_name in white_list black_list gfwlist chnroute; do
  ipset list "ss_hold_$set_name" >/dev/null 2>&1 && exit 6
done
printf 'HOLD_DISCARDED\\n'
""")
        self.assertIn("HOLD_DISCARDED", out)

    def test_hold_stays_first_after_forward_guard_rebuild(self):
        out, _, _ = self.run_case("""
apply_nat_rules || exit 1
ss_firewall_hold_begin || exit 2
flush_nat keep_chnroute || exit 6
apply_nat_rules || exit 3
ss_guard_hook_first SS_HOLD all || exit 4
ss_firewall_hold_end || exit 5
printf 'HOLD_FIRST\\n'
""")
        self.assertIn("HOLD_FIRST", out)

    def test_guard_check_accepts_normalized_chain_order(self):
        out, _, _ = self.run_case("""
apply_nat_rules || exit 1
ss_quic_guard_capture || exit 2
awk '
  $1=="-N" {names[++n]=$2; decl[n]=$0; next}
  $1=="-A" {rules[$2]=rules[$2] $0 "\\n"; next}
  END { for(i=n;i>=1;i--){ print decl[i]; printf "%s", rules[names[i]] } }
' "$SS_QUIC_GUARD_FILE" > "$SS_QUIC_GUARD_FILE.rev"
mv "$SS_QUIC_GUARD_FILE.rev" "$SS_QUIC_GUARD_FILE"
ss_quic_guard_check || exit 3
ss_quic_guard_ensure || exit 4
[ "$(iptables -t filter -S FORWARD | grep -c -- '-j SS_QR_')" = 0 ] || exit 5
printf 'ORDER_OK\\n'
""")
        self.assertIn("ORDER_OK", out)

    def test_udp_degraded_guard_failure_does_not_abort_tcp(self):
        out, rules, _ = self.run_case("""
load_tproxy(){ return 1; }
FAIL_RULE='-I FORWARD 1 -i br+ -p udp --dport 443 -j SHADOWSOCKS_QUIC_GUARD'
apply_nat_rules || exit 1
[ "$mangle" != 1 ] || exit 2
[ "${SS_PRESERVE_FIREWALL_ON_ERROR:-0}" = 0 ] || exit 3
iptables -t nat -S PREROUTING | grep -q -- '-j SHADOWSOCKS' || exit 4
printf 'TCP_KEPT\\n'
""")
        self.assertIn("TCP_KEPT", out)
        self.assertEqual(rules.verdict("nat", "PREROUTING", proto="tcp"), "REDIRECT")

    def test_repair_cleanup_failure_cannot_accumulate_new_chains(self):
        out, _, _ = self.run_case("""
apply_nat_rules || exit 1
iptables -t filter -F SHADOWSOCKS_QGUARD_GLO
iptables -t filter -N SS_QR_999
FAIL_RULE='-t filter -F SS_QR_999'
for retry in 1 2 3; do ss_quic_guard_ensure && exit 2; done
[ "$(iptables -t filter -S | awk '$1=="-N" && $2 ~ /^SS_QR_/ {n++} END {print n}')" = 1 ] || exit 3
FAIL_RULE=''
ss_quic_guard_ensure || exit 4
ss_quic_guard_check || exit 5
printf 'BOUNDED_RETRY\\n'
""")
        self.assertIn("BOUNDED_RETRY", out)

    def test_hold_rebuild_then_release_keeps_new_policy(self):
        out, rules, _ = self.run_case(STOP_STUBS + """
apply_nat_rules || exit 1
is_retired_node_selected(){ return 1; }
ss_precheck_candidate_config(){ :; }
ss_pre_stop(){ :; }
ss_udp_state_mark_rebuilding(){ :; }
pidof(){ echo 42; }
detect(){ :; }
resolv_server_ip(){ :; }
load_module(){ :; }
create_dnsmasq_conf(){ :; }
create_v2ray_json(){ :; }
start_xray_core(){ :; }
start_dns(){ :; }
mount_dnsmasq_now(){ :; }
auto_start(){ :; }
write_cron_job(){ :; }
set_ss_reboot_job(){ :; }
set_ss_trigger_job(){ :; }
ss_post_start(){ :; }
ss_publish_exit_owner(){ :; }
ss_publish_quic_owner(){ :; }
ss_dns_verify_runtime(){ :; }
sh(){ :; }
kill_process(){
  ss_guard_hook_first SS_HOLD all || exit 2
  printf 'KILL_UNDER_HOLD\\n'
}
create_ipset(){
  [ -s "$SS_FIREWALL_HOLD_FILE" ] || exit 3
  for name in white_list black_list gfwlist router; do ipset create "$name" nethash || exit 4; done
}
load_nat(){
  ss_guard_hook_first SS_HOLD all || exit 5
  apply_nat_rules || exit 6
  ss_quic_guard_check || exit 7
}
SS_DNS_CONFIG_REMOVED=0
apply_ss || exit 8
[ ! -e "$SS_FIREWALL_HOLD_FILE" ] || exit 9
[ "$SS_APPLY_IN_PROGRESS" = 0 ] || exit 10
""", db={"ss_acl_mode_1": "0", "ss_acl_ip_1": "192.168.1.10", "ss_acl_port_1": "all"})
        self.assertIn("KILL_UNDER_HOLD", out)
        self.assertEqual(rules.verdict("filter", "FORWARD"), "REJECT")
        self.assertEqual(rules.verdict("filter", "FORWARD", src="192.168.1.10"), "RETURN")
        self.assertEqual(rules.verdict("filter", "FORWARD", sets={"white_list"}), "RETURN")
        self.assertFalse(any(name.startswith("SS_HOLD") for name in rules.tables["filter"]))

    def test_stop_and_disabled_restart_propagate_cleanup_failure(self):
        dispatch = SOURCE[SOURCE.index("trap 'unset_lock' EXIT\ncase $ACTION in"):]
        for action, failure in [("stop", "-t filter -F SS_HOLD"), ("restart", "-t filter -S")]:
            with self.subTest(action=action, failure=failure):
                out, _, _ = self.run_case(STOP_STUBS + """
apply_nat_rules || exit 1
ss_firewall_hold_begin || exit 2
set_lock(){ :; }
unset_lock(){ :; }
ss_pre_stop(){ :; }
ss_clear_consumed_apply_record(){ :; }
echo_date(){ printf '%s\\n' "$*"; }
ss_basic_enable=0
ACTION=""" + shlex.quote(action) + "\nFAIL_RULE=" + shlex.quote(failure) + "\n(\n" + dispatch + """
)
[ "$?" = 1 ] || exit 3
[ -s "$SS_FIREWALL_HOLD_FILE" ] || exit 4
printf 'STOP_FAILED_HONESTLY\\n'
""")
                self.assertIn("STOP_FAILED_HONESTLY", out)
                self.assertNotIn("成功关闭", out)
                self.assertNotIn("Across the Great Wall", out)

    def test_install_and_uninstall_stop_failure_preserve_files(self):
        install = (ROOT / "shadowsocks/install.sh").read_text()
        install = install[install.index("LEGACY_DNS_FORCE_OWNED=0\n"):install.index("# 仅停止本插件目录")]
        uninstall = (ROOT / "shadowsocks/uninstall.sh").read_text()
        uninstall = uninstall[uninstall.index("if ! sh /koolshare/ss/ssconfig.sh stop;"):uninstall.index("ss_remove_retired_subscription_jobs")]
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            (folder / "ssconfig.sh").write_text("old version\n")
            for enabled, hold, code, called in [("0", False, 0, False), ("0", True, 1, True), ("1", False, 1, True)]:
                marker = folder / "hold"
                if hold:
                    marker.write_text("frozen rules\n")
                elif marker.exists():
                    marker.unlink()
                body = install.replace("/koolshare/ss/ssconfig.sh", str(folder / "ssconfig.sh")).replace("/tmp/ss_firewall_hold.active", str(marker)).replace("/tmp/shadowsocks/ss", tmp)
                script = """echo_date(){ :; }
legacy_dns_force_marker_present(){ return 1; }
clean_owned_legacy_dns_force_dnat(){ :; }
sh(){ echo STOP; return 1; }
ss_basic_enable=""" + enabled + "\n" + body + "\necho FILE_UPDATE_REACHED\n"
                result = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=5)
                self.assertEqual(result.returncode, code, result.stderr)
                self.assertEqual("STOP" in result.stdout, called)
                self.assertEqual("FILE_UPDATE_REACHED" in result.stdout, code == 0)
                self.assertEqual((folder / "ssconfig.sh").read_text(), "old version\n")
            result = subprocess.run(["bash"], input="echo_date(){ :; }\nsh(){ return 1; }\n" + uninstall + "\necho DELETE_REACHED\n", text=True, capture_output=True, timeout=5)
            self.assertEqual(result.returncode, 1, result.stderr)
            self.assertNotIn("DELETE_REACHED", result.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
