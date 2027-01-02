"""Regressions for all 9 confirmed findings in docs/review-5.4.6.md (F546-R01 .. F546-R09).

Runs production shell functions, AWK validators, real flock locks, stateful firewall model,
and production UI JavaScript (via Node.js) in isolated temporary directories.
"""
import base64
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

from test_routing import ROOT, SOURCE, run_shell
import test_546_quic_commit as quic_commit
import test_546_udp_guard as udp_guard


SCRIPTS = ROOT / "shadowsocks/scripts"
UDP_CRU = ROOT / "shadowsocks/ss/cru/udp.sh"
STATUS_SH = (SCRIPTS / "ss_proc_status.sh").read_text(encoding="utf-8")
REBOOT_SH = (SCRIPTS / "ss_reboot_job.sh").read_text(encoding="utf-8")
UI_ASP = (ROOT / "shadowsocks/webs/Main_Ss_Content.asp").read_text(encoding="utf-8")


def find_node():
    return os.environ.get("NODE_BIN") or shutil.which("node") or shutil.which("node.exe")


def extract_js_fn(name):
    match = re.search(r"(?ms)^function " + re.escape(name) + r"\([^\n]*\).*?^\}", UI_ASP)
    if not match:
        raise AssertionError(f"Missing JS function {name}")
    return match[0]


def extract_sh_fn(source, name):
    match = re.search(r"(?ms)^" + re.escape(name) + r"\(\)\s*\{.*?^\}", source)
    if not match:
        raise AssertionError(f"Missing shell function {name}")
    return match[0]


class AuditFixes546Tests(unittest.TestCase):
    def test_r06_no_deadlock_between_udp_dns_recheck_and_reapply(self):
        """F546-R06 (P1): udp.sh must release fd9 before acquiring fd8 during DNS recheck."""
        for shell in ("bash", "dash"):
            if not shutil.which(shell):
                continue
            with self.subTest(shell=shell), tempfile.TemporaryDirectory() as tmp:
                base = Path(tmp)
                db_dir = base / "db"
                db_dir.mkdir()
                bin_dir = base / "bin"
                bin_dir.mkdir()
                for tool in ("awk", "cat", "cut", "date", "dirname", "flock", "grep",
                             "mkdir", "mv", "rm", "sed", "sleep", "tr", "wc"):
                    found = shutil.which(tool)
                    if found:
                        (bin_dir / tool).symlink_to(found)

                def seed_db(items):
                    for k, v in items.items():
                        (db_dir / k).write_text(v)

                seed_db({
                    "ss_basic_enable": "1",
                    "ss_runtime_udp_state": "off",
                    "ss_runtime_udp_text": "off",
                    "ss_runtime_udp_token": "active-1",
                    "ss_runtime_config_revision": "rev1",
                    "ss_runtime_exit_generation": "1-10",
                    "ss_runtime_dns_snapshot": "v=1 state=degraded source=startup time=01:00:00 reason=github.com:timeout rev=rev1 gen=1-10",
                    "ss_runtime_dns_query_state": "degraded",
                })

                # Fake dbus backed by db_dir
                dbus_bin = bin_dir / "dbus"
                dbus_bin.write_text(f"""#!/bin/sh
DBDIR={shlex.quote(str(db_dir))}
case "$1" in
  get) [ -f "$DBDIR/$2" ] && cat "$DBDIR/$2" ;;
  set) printf '%s' "${{2#*=}}" > "$DBDIR/${{2%%=*}}" ;;
  remove) rm -f "$DBDIR/$2" ;;
esac
exit 0
""")
                dbus_bin.chmod(0o755)

                # Fake nslookup that signals DNS_ENTERED, waits for RELEASE_DNS barrier, then succeeds.
                nslookup_bin = bin_dir / "nslookup"
                nslookup_bin.write_text(f"""#!/bin/sh
: > {shlex.quote(str(base / "dns_entered"))}
while [ ! -f {shlex.quote(str(base / "release_dns"))} ]; do sleep 0.02; done
printf 'Server: 127.0.0.1\\nAddress 1: 127.0.0.1\\n\\nName: %s\\nAddress 1: 140.82.121.4\\n' "$1"
exit 0
""")
                nslookup_bin.chmod(0o755)

                # Patched production udp.sh pointing to isolated helpers/paths
                udp_copy = base / "udp.sh"
                udp_src = UDP_CRU.read_text(encoding="utf-8")
                udp_src = udp_src.replace("source /koolshare/scripts/base.sh", "")
                udp_src = udp_src.replace("/koolshare/scripts/ss_socket.sh", str(SCRIPTS / "ss_socket.sh"))
                udp_copy.write_text(udp_src)
                udp_copy.chmod(0o755)

                env = {
                    **os.environ,
                    "PATH": str(bin_dir) + ":" + os.environ["PATH"],
                    "SS_UDP_PROBE_LOCK": str(base / "udp_probe.lock"),
                    "SS_UDP_STATE_LOCK": str(base / "udp_state.lock"),
                    "SS_UDP_PROBE_STAMP": str(base / "udp_probe.last"),
                    "SS_LIFECYCLE_LOCK": str(base / "koolss.lock"),
                    "SS_DNS_RECHECK_STAMP": str(base / "dns_recheck.last"),
                    "SS_DNS_SCRIPT": str(SCRIPTS / "ss_dns.sh"),
                    "SS_COMPAT_SCRIPT": str(SCRIPTS / "ss_compat.sh"),
                }

                # Launch old cron udp.sh; it writes UDP state, releases fd9, then enters DNS query barrier.
                old_worker = subprocess.Popen([shell, str(udp_copy)], env=env,
                                              stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
                deadline = time.monotonic() + 5
                while not (base / "dns_entered").exists():
                    self.assertLess(time.monotonic(), deadline, f"old worker did not enter DNS query ({shell})")
                    self.assertIsNone(old_worker.poll(), old_worker.communicate())
                    time.sleep(0.02)

                # Simulate reapply holding koolss.lock (fd8), releasing old worker into fd8 wait,
                # and synchronously running new udp.sh (acquiring fd9) BEFORE releasing fd8.
                reapply_script = f"""
exec 8>> {shlex.quote(str(base / "koolss.lock"))}
flock -x 8 || exit 11
dbus set ss_runtime_udp_token=rebuilding-2
: > {shlex.quote(str(base / "release_dns"))}
sleep 0.1
dbus set ss_runtime_udp_token=active-2
SS_UDP_SKIP_DNS_RECHECK=1 {shlex.quote(shell)} {shlex.quote(str(udp_copy))} 8>&- || exit 12
dbus set ss_runtime_config_revision=rev2
dbus set ss_runtime_exit_generation=2-20
dbus remove ss_runtime_dns_snapshot
dbus remove ss_runtime_dns_query_state
flock -u 8
exec 8>&-
echo REAPPLY_DONE
"""
                reapply = subprocess.run([shell], input=reapply_script, env=env, text=True,
                                         capture_output=True, timeout=6)
                self.assertEqual(reapply.returncode, 0, reapply.stdout + reapply.stderr)
                self.assertIn("REAPPLY_DONE", reapply.stdout)

                out_old, err_old = old_worker.communicate(timeout=6)
                self.assertEqual(old_worker.returncode, 0, out_old + err_old)
                # Old worker must not have overwritten rev2/gen2 with stale gen1 DNS ready.
                self.assertFalse((db_dir / "ss_runtime_dns_snapshot").exists())
                self.assertFalse((db_dir / "ss_runtime_dns_query_state").exists())

    def test_r01_hold_partial_release_recovers_on_retry_and_rejects_tamper(self):
        """F546-R01 (P2): Partial HOLD release syncs identity, recovers on retry, still rejects tampering."""
        stub_apply = udp_guard.STOP_STUBS + """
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
create_ipset(){
  for name in white_list black_list gfwlist router; do ipset -! create "$name" nethash || exit 4; done
}
load_nat(){
  apply_nat_rules || exit 6
}
""" + extract_sh_fn(SOURCE, "close_in_five") + "\nunset_lock(){ :; }\n"

        out, rules, _ = udp_guard.UdpGuard546Tests().run_case(stub_apply + """
apply_nat_rules || exit 1
SS_DNS_CONFIG_REMOVED=0
SS_CONFIG_REVISION=rev2
ssconf_basic_node=2
# Inject failure mid-HOLD-release (after hooks detached, during SS_HOLD_Q flush).
FAIL_RULE='-t filter -F SS_HOLD_Q'
(
  apply_ss
  rc_inner=$?
  exit "$rc_inner"
)
rc1=$?
printf 'FIRST_RC=%s PHASE=%s\\n' "$rc1" "$(cat "${SS_FIREWALL_HOLD_FILE}.phase" 2>/dev/null)"
[ "$rc1" = 1 ] || exit 11
[ -s "$SS_FIREWALL_HOLD_FILE" ] || exit 12
# Clear fault: normal apply_ss retry (without explicit stop) MUST recover cleanly.
FAIL_RULE=''
SS_CONFIG_REVISION=rev3
ssconf_basic_node=3
apply_ss
rc2=$?
printf 'RETRY_RC=%s REV2=%s NODE2=%s\\n' "$rc2" "${DB[ss_runtime_config_revision]}" "${DB[ss_runtime_active_node]}"
[ "$rc2" = 0 ] || exit 13
[ ! -e "$SS_FIREWALL_HOLD_FILE" ] || exit 14
[ ! -e "${SS_FIREWALL_HOLD_FILE}.phase" ] || exit 15
""", timeout=180)
        self.assertIn("FIRST_RC=1", out)
        self.assertIn("PHASE=releasing", out)
        self.assertIn("RETRY_RC=0 REV2=rev3 NODE2=3", out)
        self.assertFalse(any(name.startswith("SS_HOLD") for name in rules.tables["filter"]))

        # Verify identity sync occurred on partial HOLD release failure before close_in_five exits.
        out_id, _, _ = udp_guard.UdpGuard546Tests().run_case(stub_apply + """
apply_nat_rules || exit 1
SS_DNS_CONFIG_REMOVED=0
SS_CONFIG_REVISION=rev2
ssconf_basic_node=2
close_in_five(){ printf 'IDENTITY=%s:%s\\n' "${DB[ss_runtime_config_revision]}" "${DB[ss_runtime_active_node]}"; return 1; }
FAIL_RULE='-t filter -F SS_HOLD_Q'
apply_ss
""", timeout=120)
        self.assertIn("IDENTITY=rev2:2", out_id)

        # Tampering inside SS_HOLD during releasing phase must STILL be rejected!
        out_tamper, _, _ = udp_guard.UdpGuard546Tests().run_case("""
apply_nat_rules || exit 1
ss_firewall_hold_begin || exit 2
FAIL_RULE='-t filter -F SS_HOLD_Q'
ss_firewall_hold_end && exit 3
FAIL_RULE=''
iptables -t filter -A SS_HOLD_Q -p icmp -j ACCEPT || exit 4
if ss_firewall_hold_begin; then echo TAMPER_ACCEPTED; else echo TAMPER_REJECTED; fi
""", timeout=120)
        self.assertIn("TAMPER_REJECTED", out_tamper)
        self.assertNotIn("TAMPER_ACCEPTED", out_tamper)

    def test_r02_flush_nat_and_stop_propagate_nat_mangle_cleanup_failures(self):
        """F546-R02 (P2): Existing NAT/mangle hook deletion failures propagate to stop & recover once cleared."""
        dispatch = SOURCE[SOURCE.index("trap 'unset_lock' EXIT\ncase $ACTION in"):]
        for fail_rule in ("-t nat -D PREROUTING 1", "-t mangle -D PREROUTING 1", "-t nat -S"):
            with self.subTest(fail_rule=fail_rule):
                out, rules, _ = udp_guard.UdpGuard546Tests().run_case(udp_guard.STOP_STUBS + f"""
apply_nat_rules || exit 1
set_lock(){{ :; }}
unset_lock(){{ :; }}
ss_pre_stop(){{ :; }}
echo_date(){{ printf '%s\\n' "$*"; }}
ACTION=stop
FAIL_RULE={shlex.quote(fail_rule)}
(
{dispatch}
)
rc_fail=$?
printf 'FAIL_STOP_RC=%s\\n' "$rc_fail"
[ "$rc_fail" = 1 ] || exit 20
# Clear fault and stop again -> must succeed and leave zero plugin chains/hooks.
FAIL_RULE=''
(
{dispatch}
)
rc_ok=$?
printf 'OK_STOP_RC=%s\\n' "$rc_ok"
[ "$rc_ok" = 0 ] || exit 21
""")
                self.assertIn("FAIL_STOP_RC=1", out)
                self.assertIn("停止未完成", out)
                self.assertIn("OK_STOP_RC=0", out)
                self.assertIn("成功关闭", out)
                for table in ("nat", "mangle", "filter"):
                    self.assertFalse(any(c.startswith(("SHADOWSOCKS", "SS_QR", "SS_HOLD"))
                                         for c in rules.tables[table]), (table, rules.tables[table]))

    def test_r03_dns_single_key_snapshot_prevents_partial_publish_splice(self):
        """F546-R03 (P2): Single-key DNS snapshot prevents UI/status/udp.sh from splicing old ready + new time."""
        node = find_node()
        self.assertIsNotNone(node, "Node.js required for production update_dns_indicator check")

        def render_dns_ui(db_map):
            prog = f"""
const db_ss = {json.dumps(db_map)};
const udp_runtime = db_ss;
const p2aState = {{ coreTone: 'ok' }};
function udp_rt(k) {{ return udp_runtime[k] || ""; }}
function tableText(v) {{ return String(v); }}
const nodes = {{}};
function E(id) {{ return nodes[id] || (nodes[id]={{innerHTML:'',textContent:'',title:'',className:'',attrs:{{}},setAttribute(k,v){{this.attrs[k]=v;}}}}); }}
{extract_js_fn("parseRuntimeMeta")}
{extract_js_fn("resolveActiveNodeName")}
{extract_js_fn("resolveDnsModeName")}
{extract_js_fn("dotPillHtml")}
{extract_js_fn("runtimeIndicator")}
{extract_js_fn("update_dns_indicator")}
update_dns_indicator();
console.log(JSON.stringify({{ state5: nodes.ss_state5, status: nodes.ss_dns_status }}));
"""
            res = subprocess.run([node, "-e", prog], text=True, capture_output=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr)
            return json.loads(res.stdout)

        dns_status_start = STATUS_SH.index("\tlocal dns_recheck_status=")
        dns_status_block = STATUS_SH[dns_status_start:STATUS_SH.index('\techo "ss_runtime_config_revision', dns_status_start)]

        for fail_key in ("ss_runtime_dns_query_state", "ss_runtime_dns_query_reason", "ss_runtime_dns_snapshot"):
            with self.subTest(fail_key=fail_key), tempfile.TemporaryDirectory() as tmp:
                base = Path(tmp)
                db = {
                    "ss_basic_enable": "1",
                    "ss_runtime_config_revision": "rev1",
                    "ss_runtime_exit_generation": "1-11",
                    "ss_runtime_udp_token": "active-1",
                    "ss_runtime_dns_state": "default",
                    "ss_runtime_dns_text": "默认",
                    "ss_runtime_dns_snapshot": "v=1 state=ready source=startup time=01:00:00 reason=github.com:ipv4_ok rev=rev1 gen=1-11",
                    "ss_runtime_dns_query_state": "ready",
                    "ss_runtime_dns_query_source": "startup",
                    "ss_runtime_dns_query_time": "01:00:00",
                    "ss_runtime_dns_query_reason": "github.com:ipv4_ok",
                }
                for k, v in db.items():
                    (base / k).write_text(v)

                script = f"""
. {shlex.quote(str(SCRIPTS / "ss_compat.sh"))}
. {shlex.quote(str(SCRIPTS / "ss_dns.sh"))}
DBDIR={shlex.quote(str(base))}
SS_LIFECYCLE_LOCK="$DBDIR/lock"
SS_DNS_RECHECK_STAMP="$DBDIR/stamp"
ss_basic_enable=1
ss_basic_dns_hijack=1
sleep(){{ :; }}
date(){{ [ "$1" = +%s ] && echo 2000 || echo 12:34:56; }}
nslookup(){{ :; }}
dbus(){{
  case "$1" in
    get) [ ! -f "$DBDIR/$2" ] || cat "$DBDIR/$2" ;;
    set) [ "${{2%%=*}}" != {shlex.quote(fail_key)} ] || return 1
      printf '%s' "${{2#*=}}" > "$DBDIR/${{2%%=*}}" ;;
    remove) rm -f "$DBDIR/$2" ;;
  esac
}}
ss_dns_query_ipv4(){{ SS_DNS_QUERY_REASON=no_ipv4; return 1; }}
show_dns(){{
{dns_status_block}
}}
show_dns
"""
                res = subprocess.run(["sh"], input=script, text=True, capture_output=True, timeout=10)
                self.assertEqual(res.returncode, 0, res.stderr)
                if fail_key == "ss_runtime_dns_snapshot":
                    self.assertIn("未确认（检测或状态发布失败）", res.stdout)
                else:
                    self.assertNotIn("未确认（检测或状态发布失败）", res.stdout)

                final_db = {p.name: p.read_text() for p in base.iterdir()
                            if p.is_file() and p.name.startswith("ss_")}
                rendered = render_dns_ui(final_db)
                self.assertNotIn("实际 DNS 解析正常", rendered["state5"]["title"])
                if fail_key == "ss_runtime_dns_snapshot":
                    self.assertIn("待确认", rendered["status"]["innerHTML"])
                    self.assertIn("快照无效", rendered["state5"]["title"])
                    self.assertIn("ss_runtime_dns_query_state = [unknown]", res.stdout)
                else:
                    self.assertIn("解析超时", rendered["status"]["innerHTML"])
                    self.assertIn("github.com:no_ipv4", rendered["state5"]["title"])
                    self.assertIn("ss_runtime_dns_query_state = [degraded]", res.stdout)
                    self.assertIn("state=degraded", final_db.get("ss_runtime_dns_snapshot", ""))

                # Verify udp.sh periodic recovery sees degraded/unknown and WILL trigger recheck.
                udp_check = f"""
DBDIR={shlex.quote(str(base))}
dbus(){{ [ "$1" = get ] && [ -f "$DBDIR/$2" ] && cat "$DBDIR/$2"; }}
dns_snap=$(dbus get ss_runtime_dns_snapshot 2>/dev/null)
if [ -n "$dns_snap" ]; then
  dns_state=$(printf '%s\\n' "$dns_snap" | awk '{{v="";s="";for(i=1;i<=NF;i++){{split($i,a,"=");if(a[1]=="v")v=a[2];if(a[1]=="state")s=a[2]}}if(v=="1" && (s=="ready"||s=="degraded"||s=="off"||s=="unknown"))print s; else print "unknown"}}')
else
  dns_state=$(dbus get ss_runtime_dns_query_state 2>/dev/null)
fi
printf 'UDP_SEES=%s\\n' "$dns_state"
"""
                u_res = subprocess.run(["sh"], input=udp_check, text=True, capture_output=True, timeout=5)
                self.assertIn(u_res.stdout.strip(), ("UDP_SEES=degraded", "UDP_SEES=unknown"))

        # Malformed or stale snapshot must never fall back to legacy ready.
        for bad_snap in (
            "v=99 state=ready source=startup time=01:00:00 reason=ok rev=rev1 gen=1-11",
            "v=1 state=ready source=startup time=01:00:00 reason=ok rev=rev1 gen=OLD-GEN",
        ):
            rendered = render_dns_ui({
                "ss_runtime_dns_state": "default",
                "ss_runtime_config_revision": "rev1",
                "ss_runtime_exit_generation": "1-11",
                "ss_runtime_dns_snapshot": bad_snap,
                "ss_runtime_dns_query_state": "ready",
                "ss_runtime_dns_query_time": "01:00:00",
            })
            self.assertIn("待确认", rendered["status"]["innerHTML"])
            self.assertNotIn("实际 DNS 解析正常", rendered["state5"]["title"])

    def test_r04_quic_reverse_gate_double_failure_recovers_only_with_valid_txn(self):
        """F546-R04 (P2): Reverse baseline-save + rollback double failure recovers via owner txn, rejecting external gates."""
        t = quic_commit.QuicCommitTransaction()
        t.setUp()
        self.addCleanup(t.doCleanups)
        # Teach boundary.py to support delete-only toggle failure so -I succeeds while rollback -D fails.
        boundary_path = t.base / "boundary.py"
        boundary_src = boundary_path.read_text()
        boundary_src = boundary_src.replace(
            'if control.get("toggle_fail"):\n        sys.exit(1)',
            'if control.get("toggle_fail") or (op == "-D" and control.get("del_fail")):\n        sys.exit(1)',
        )
        boundary_path.write_text(boundary_src)

        # 1) Start at quic_allowed (no gate), attempt prefer_tcp, fail both mv and rollback -D.
        t.reset_rules(gate=False)
        t.commit("prefer_tcp", "path_failed", mv_fail=True, del_fail=True)
        t.assert_published(gate=True, policy="prefer_tcp", state="probe_error", reason="baseline_save_fail")
        txn_file = t.base / "baseline.txn"
        self.assertTrue(txn_file.is_file())
        self.assertIn("gen=gen1 rev=rev1", txn_file.read_text())

        # 2) Faults clear -> healthy H3 probe commits quic_allowed -> reconciles and removes gate cleanly!
        t.commit("quic_allowed", "passed", mv_fail=False, del_fail=False)
        t.assert_published(gate=False, policy="quic_allowed", state="passed")
        self.assertNotIn("rule_drift_abort", t.db["ss_runtime_quic_meta"])
        self.assertFalse(txn_file.exists())

        # 3) Unauthorized external gate insertion WITHOUT matching txn must STILL abort!
        t.reset_rules(gate=False)
        rules = json.loads((t.base / "rules.json").read_text())
        rules.insert(4, quic_commit.GATE)
        (t.base / "rules.json").write_text(json.dumps(rules))
        t.commit("quic_allowed", "passed", mv_fail=False, del_fail=False)
        t.assert_published(gate=True, policy="prefer_tcp", state="probe_error", reason="rule_drift_abort")

        # 4) Stale/wrong-gen txn must also abort!
        txn_file.write_text("gen=oldgen rev=rev1 core_pid=0 core_time=0 want=1\n")
        t.commit("quic_allowed", "passed", mv_fail=False, del_fail=False)
        t.assert_published(gate=True, policy="prefer_tcp", state="probe_error", reason="rule_drift_abort")

    def test_r05_quic_owner_publish_failure_reports_probe_error(self):
        """F546-R05 (P2): Failed ss_publish_quic_owner publishes probe_error/owner_publish_failed, not stuck pending."""
        pub_start = SOURCE.index('\tlocal exit_generation="$(date +%s)-$$"')
        pub_block = SOURCE[pub_start:SOURCE.index('\tss_stage_elapsed "启动项与后置脚本"', pub_start)]

        # Case 1: missing core identity makes ss_publish_quic_owner fail cleanly.
        out_missing, _ = run_shell("""
SS_QUIC_OWNER_FILE="$LOG.owner"
SS_QUIC_AUTO_ACTIVE=1
mangle=1
SS_EXIT_CORE_PID=""
SS_EXIT_CORE_TIME=""
ss_publish_quic_owner gen1 rev1
printf 'MISSING_RC=%s\\n' "$?"
""")
        self.assertIn("MISSING_RC=1", out_missing)

        # Case 2: mv failure in apply_ss publishes probe_error + owner_publish_failed and skips launching worker.
        out_fail, _ = run_shell(f"""
SS_QUIC_OWNER_FILE="$LOG.owner"
SS_QUIC_AUTO_ACTIVE=1
mangle=1
SS_CONFIG_REVISION=rev9
SS_EXIT_CORE_PID=999
SS_EXIT_CORE_TIME=12345
SS_QUIC_PROBE_PORT1=23461
SS_QUIC_PROBE_PORT2=23462
ss_publish_exit_owner(){{ :; }}
ss_dns_verify_runtime(){{ :; }}
sh(){{ printf 'LAUNCHED=%s\\n' "$*" >> "$LOG.launch"; }}
mv(){{ return 1; }}
run_pub(){{
{pub_block}
}}
run_pub
sleep 0.05
printf 'POLICY=%s STATE=%s META=%s\\n' "${{DB[ss_runtime_quic_policy]}}" "${{DB[ss_runtime_quic_state]}}" "${{DB[ss_runtime_quic_meta]}}"
[ ! -e "$SS_QUIC_OWNER_FILE" ] || exit 21
[ -f "$LOG.launch" ] && cat "$LOG.launch" || echo NO_LAUNCH
""")
        self.assertIn("POLICY=prefer_tcp STATE=probe_error", out_fail)
        self.assertIn("reason=owner_publish_failed", out_fail)
        self.assertNotIn("ss_quic_probe.sh", out_fail)

    def test_r07_setup_udp_route_rejects_read_errors_and_final_readback_failure(self):
        """F546-R07 (P2): Single ip rule/route read error must never be treated as conflict-free."""
        # Single transient failure on first `ip rule show` while a conflicting rule exists.
        out, log = run_shell("""
ss_basic_type=3
ss_basic_mode=2
ss_basic_udp_sync=3
ss_basic_udp_sync_game_port=7777-7778
ss_basic_quic_auto=0
ss_basic_v2ray_use_json=0
ss_basic_v2ray_protocol=vless
ss_basic_v2ray_network=tcp
ss_basic_v2ray_headtype_tcp=none
ss_basic_v2ray_network_security=reality
ss_basic_v2ray_network_flow=xtls-rprx-vision
ss_acl_default_mode=2
ss_acl_default_port=all
ip_prefix_hex=0xc0a80100/0xffffff00
RULES='50: from 192.168.1.0/24 lookup 100'
eval "$(declare -f ip | sed '1s/ip/real_ip/')"
ip(){
  if [ "$*" = "rule show" ] && [ ! -f "$LOG.seen_rule_show" ]; then
    : > "$LOG.seen_rule_show"
    return 1
  fi
  real_ip "$@"
}
initialize_runtime
apply_nat_rules || exit 1
printf 'STATE=%s MANGLE=%s DEGRADE=%s\\n' "${DB[ss_runtime_udp_state]}" "${mangle:-0}" "$SS_UDP_DEGRADE"
""")
        self.assertIn("STATE=degraded_kernel MANGLE=0 DEGRADE=route", out)
        self.assertNotIn("ip rule add priority 100", log)
        self.assertNotIn("TPROXY", log)

        # `ip route show table 310` read failure must also degrade without adding routes/rules.
        out_rt, log_rt = run_shell("""
eval "$(declare -f ip | sed '1s/ip/real_ip/')"
ip(){
  if [ "$*" = "route show table 310" ]; then return 1; fi
  real_ip "$@"
}
if setup_udp_route; then echo BAD_OK; else printf 'DEGRADE=%s\\n' "$SS_UDP_DEGRADE"; fi
""")
        self.assertIn("DEGRADE=route", out_rt)
        self.assertNotIn("ip route add", log_rt)
        self.assertNotIn("ip rule add", log_rt)

        # Final readback `ip rule show` failure after adding route/rule must roll back both.
        out_rb, log_rb = run_shell("""
eval "$(declare -f ip | sed '1s/ip/real_ip/')"
ip(){
  if [ "$*" = "rule show" ]; then
    cnt=$(cat "$LOG.rcnt" 2>/dev/null || echo 0)
    cnt=$((cnt + 1))
    printf '%s' "$cnt" > "$LOG.rcnt"
    if [ "$cnt" -ge 3 ]; then return 1; fi
  fi
  real_ip "$@"
}
if setup_udp_route; then echo BAD_OK; else printf 'RB_DEGRADE=%s\\n' "$SS_UDP_DEGRADE"; fi
""")
        self.assertIn("RB_DEGRADE=route", out_rb)
        self.assertIn("ip rule del priority 100 fwmark 0x07 table 310", log_rb)
        self.assertIn("ip route del local 0.0.0.0/0 dev lo table 310", log_rb)

    def test_r08_simplified_json_rejected_prestop_and_fragment_tag_unified(self):
        """F546-R08 / 27.1.2: Valid flat VLESS resolves end-to-end; malformed flat VLESS & simplified Trojan rejected pre-stop & in UI; vless tag=fragment resolves."""
        valid_flat_vless = {
            "outbounds": [{
                "tag": "proxy", "protocol": "vless",
                "settings": {
                    "address": "198.51.100.10", "port": 443,
                    "id": "11111111-1111-4111-8111-111111111111",
                    "encryption": "none", "flow": "xtls-rprx-vision",
                },
            }]
        }
        malformed_flat_vless = {
            "outbounds": [{
                "tag": "proxy", "protocol": "vless",
                "settings": {
                    "address": "198.51.100.10",
                },
            }]
        }
        simplified_trojan = {
            "outbounds": [{
                "tag": "proxy", "protocol": "trojan",
                "settings": {"address": "198.51.100.20", "port": 443, "password": "pw"},
            }]
        }
        vless_tagged_fragment = {
            "outbounds": [{
                "tag": "fragment", "protocol": "vless",
                "settings": {"vnext": [{
                    "address": "198.51.100.30", "port": 443,
                    "users": [{"id": "11111111-1111-4111-8111-111111111111", "encryption": "none"}],
                }]},
            }]
        }
        helper_fragment_first = {
            "outbounds": [
                {"tag": "fragment", "protocol": "freedom"},
                {"tag": "proxy", "protocol": "vless",
                 "settings": {"vnext": [{
                     "address": "198.51.100.40", "port": 443,
                     "users": [{"id": "11111111-1111-4111-8111-111111111111", "encryption": "none"}],
                 }]}},
            ]
        }

        # 1) Pre-stop apply_ss rejects malformed flat VLESS & simplified Trojan BEFORE hold or kill_process!
        for label, cfg in (("malformed_flat_vless", malformed_flat_vless), ("trojan", simplified_trojan)):
            with self.subTest(precheck=label):
                encoded = base64.b64encode(json.dumps(cfg).encode()).decode()
                out, _ = run_shell(f"""
base64_decode(){{ base64 -d; }}
ss_basic_type=3
ss_basic_v2ray_use_json=1
ss_basic_v2ray_json={shlex.quote(encoded)}
ss_foreign_dns=3
mangle=1
ss_xray_test_config(){{ echo CORE_TEST_CALLED; return 0; }}
ss_firewall_hold_begin(){{ echo HOLD_CALLED; return 0; }}
kill_process(){{ echo KILL_CALLED; return 0; }}
apply_ss
printf 'APPLY_RC=%s\\n' "$?"
""")
                self.assertIn("APPLY_RC=1", out)
                self.assertNotIn("HOLD_CALLED", out)
                self.assertNotIn("KILL_CALLED", out)
                self.assertNotIn("CORE_TEST_CALLED", out)

        # 2) Unified fragment selector + valid flat VLESS resolve consistently in bootstrap & reboot helper.
        for label, cfg, expect_ip in (
            ("valid_flat_vless", valid_flat_vless, "198.51.100.10"),
            ("vless_tag_fragment", vless_tagged_fragment, "198.51.100.30"),
            ("freedom_fragment_first", helper_fragment_first, "198.51.100.40"),
        ):
            with self.subTest(resolve=label), tempfile.TemporaryDirectory() as tmp:
                raw = Path(tmp) / "raw.json"
                gen = Path(tmp) / "v2ray.json"
                raw.write_text(json.dumps(cfg))
                encoded = base64.b64encode(json.dumps(cfg).encode()).decode()
                reboot_jq = re.search(r"jq -r '([^']+)'", REBOOT_SH)[1]
                out, _ = run_shell(f"""
. {shlex.quote(str(SCRIPTS / "ss_dns.sh"))}
base64_decode(){{ base64 -d; }}
V2RAY_CONFIG_FILE={shlex.quote(str(gen))}
ss_xray_write_custom {shlex.quote(str(raw))} {shlex.quote(str(gen))} 23456 1 1 '' 0 || exit 11
resolve_node_ip4json || exit 12
printf 'BOOT_IP=%s\\n' "$ss_basic_server_ip"
reb_ip=$(printf '%s' {shlex.quote(encoded)} | base64_decode | jq -r {shlex.quote(reboot_jq)})
printf 'REBOOT_IP=%s\\n' "$reb_ip"
""")
                self.assertIn(f"BOOT_IP={expect_ip}", out)
                self.assertIn(f"REBOOT_IP={expect_ip}", out)

        # 3) Production UI readXrayForm accepts valid flat VLESS & vless tag="fragment", rejects malformed flat VLESS & simplified Trojan.
        node = find_node()
        self.assertIsNotNone(node, "Node.js required for production readXrayForm check")
        prog = f"""
const alerts = [];
function alert(m) {{ alerts.push(m); }}
const $ = {{ trim: (s) => String(s || "").trim() }};
const Base64 = {{ encode: (s) => Buffer.from(s, "utf8").toString("base64"), decode: (s) => Buffer.from(s, "base64").toString("utf8") }};
const els = {{
  ss_basic_v2ray_use_json: {{ checked: true }},
  ss_basic_v2ray_json: {{ value: "", focus() {{}} }},
}};
function E(id) {{ return els[id]; }}
{extract_js_fn("readXrayForm")}
const cases = {json.dumps({
    "valid_flat_vless": json.dumps(valid_flat_vless),
    "malformed_flat_vless": json.dumps(malformed_flat_vless),
    "simplified_trojan": json.dumps(simplified_trojan),
    "vless_tag_fragment": json.dumps(vless_tagged_fragment),
    "freedom_fragment_first": json.dumps(helper_fragment_first),
})};
const results = {{}};
for (const [k, v] of Object.entries(cases)) {{
  alerts.length = 0;
  els.ss_basic_v2ray_json.value = v;
  const r = readXrayForm("ss_basic_");
  results[k] = {{ ok: r !== null, alert: alerts[0] || "" }};
}}
console.log(JSON.stringify(results));
"""
        ui_res = subprocess.run([node, "-e", prog], text=True, capture_output=True, timeout=10)
        self.assertEqual(ui_res.returncode, 0, ui_res.stderr)
        ui_out = json.loads(ui_res.stdout)
        self.assertTrue(ui_out["valid_flat_vless"]["ok"])
        self.assertFalse(ui_out["malformed_flat_vless"]["ok"])
        self.assertIn("flat", ui_out["malformed_flat_vless"]["alert"])
        self.assertFalse(ui_out["simplified_trojan"]["ok"])
        self.assertIn("servers", ui_out["simplified_trojan"]["alert"])
        self.assertTrue(ui_out["vless_tag_fragment"]["ok"])
        self.assertTrue(ui_out["freedom_fragment_first"]["ok"])

        # 4) Verify packaged ARM jq agrees when qemu-arm is available.
        qemu = shutil.which("qemu-arm")
        arm_jq = ROOT / "shadowsocks/bin/jq"
        if qemu and arm_jq.is_file():
            with tempfile.TemporaryDirectory() as tmp:
                bad_p = Path(tmp) / "bad.json"
                flat_p = Path(tmp) / "flat.json"
                good_p = Path(tmp) / "good.json"
                bad_p.write_text(json.dumps(malformed_flat_vless))
                flat_p.write_text(json.dumps(valid_flat_vless))
                good_p.write_text(json.dumps(vless_tagged_fragment))
                arm_script = f"""
jq(){{ {shlex.quote(qemu)} {shlex.quote(str(arm_jq))} "$@"; }}
. {shlex.quote(str(SCRIPTS / "ss_xray_config.sh"))}
ss_xray_validate_custom_outbounds {shlex.quote(str(bad_p))}
printf 'ARM_BAD=%s\\n' "$?"
ss_xray_validate_custom_outbounds {shlex.quote(str(flat_p))}
printf 'ARM_FLAT=%s\\n' "$?"
ss_xray_validate_custom_outbounds {shlex.quote(str(good_p))}
printf 'ARM_GOOD=%s\\n' "$?"
"""
                arm_res = subprocess.run(["sh"], input=arm_script, text=True, capture_output=True, timeout=15)
                self.assertEqual(arm_res.returncode, 0, arm_res.stderr)
                self.assertIn("ARM_BAD=1", arm_res.stdout)
                self.assertIn("ARM_FLAT=0", arm_res.stdout)
                self.assertIn("ARM_GOOD=0", arm_res.stdout)

    def test_r09_curl_rc27_classified_as_resource_pressure_not_path_failed(self):
        """F546-R09 (P3): ss-curl exit 27 classifies as resource_pressure (curl_27_oom), never path_failed."""
        t = quic_commit.QuicCommitTransaction()
        t.setUp()
        self.addCleanup(t.doCleanups)
        t.reset_rules(gate=False)

        # Fresh ok_up (1390 vs now 1400, within TTL 600) -> keeps quic_allowed with state=resource_pressure,
        # without spawning TCP control or blaming remote UDP path_failed.
        body = """
QUIC_CURL=fake_curl
fake_curl(){
  if [ "$1" = "--version" ]; then echo "curl 8.10.1 Features: HTTP3"; return 0; fi
  return 27
}
tcp_control_ok(){ echo TCP_CONTROL_CALLED >&2; return 0; }
work="$BASE/work"; mkdir -p "$work"
PORT1=23461; PORT2=23462; SAMPLE_TTL=600
prev_policy=quic_allowed; prev_ok_up=1390; prev_fail=0; prev_degraded=0
now_up=$(monotonic_now)
run_h3_round
rc=$?
[ "$rc" = 1 ] || exit 31
is_non_path_class "$PROBE_CLASS" || exit 32
commit_non_path_error "$PROBE_CLASS" "$PROBE_REASON" "$now_up"
"""
        t.commit(body=body)
        t.assert_published(gate=False, policy="quic_allowed", state="resource_pressure",
                           reason="cloudflare:curl_27_oom+google:curl_27_oom")
        self.assertNotIn("path_failed", t.db["ss_runtime_quic_meta"])

        # Expired ok_up (100 vs now 1400, > TTL 600) -> conservatively falls back to prefer_tcp (stale).
        body_expired = body.replace("prev_ok_up=1390", "prev_ok_up=100")
        t.commit(body=body_expired)
        t.assert_published(gate=True, policy="prefer_tcp", state="stale",
                           reason="ttl_expired(cloudflare:curl_27_oom+google:curl_27_oom)")

        # UI renders explicit local-memory-pressure chip in both quic_allowed and prefer_tcp states.
        node = find_node()
        self.assertIsNotNone(node, "Node.js required for production update_udp_indicator check")
        prog = f"""
function tableText(v) {{ return String(v); }}
const p2aState = {{ coreTcpPkts: "—" }};
const nodes = {{}};
function E(id) {{ return nodes[id] || (nodes[id]={{innerHTML:'',title:'',attrs:{{}},setAttribute(k,v){{this.attrs[k]=v;}}}}); }}
let cur = {{}};
function udp_rt(k) {{ return cur[k] || ""; }}
{extract_js_fn("parseRuntimeMeta")}
{extract_js_fn("runtimePacketCount")}
{extract_js_fn("runtimeIndicator")}
{extract_js_fn("update_udp_indicator")}
const out = [];
for (const pol of ["quic_allowed", "prefer_tcp"]) {{
  cur = {{
    ss_runtime_udp_state: "quic", ss_runtime_udp_probe: "ok",
    ss_runtime_udp_token: "active-1", ss_runtime_udp_probe_token: "active-1",
    ss_runtime_exit_generation: "1-1",
    ss_runtime_quic_policy: pol, ss_runtime_quic_state: "resource_pressure",
    ss_runtime_quic_meta: "gen=1-1 state=resource_pressure policy=" + pol + " reason=cloudflare:curl_27_oom+google:curl_27_oom",
  }};
  update_udp_indicator();
  out.push({{ pol, html: nodes.ss_state4.innerHTML }});
}}
console.log(JSON.stringify(out));
"""
        ui_res = subprocess.run([node, "-e", prog], text=True, capture_output=True, timeout=10)
        self.assertEqual(ui_res.returncode, 0, ui_res.stderr)
        chips = json.loads(ui_res.stdout)
        self.assertIn("QUIC 已放行 · 本机内存不足", chips[0]["html"])
        self.assertIn("本机内存不足 · 暂优先 TCP", chips[1]["html"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
