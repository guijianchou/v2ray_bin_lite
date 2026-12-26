"""Run on Linux/WSL: retired nodes must stop before generating or loading rules.

Production predicates, startup and the shared HOLD helper are executed. Router
commands expose an empty cold-start ruleset; mutations and new core startup are
forbidden. Cleanup helpers are mocked; no router or host firewall is used.
"""
import base64
import json
from pathlib import Path
import re
import shlex
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "shadowsocks/ss/ssconfig.sh").read_text(encoding="utf-8")


def function(name):
    match = re.search(r"(?ms)^" + re.escape(name) + r"\(\)\s*\{.*?^\}", SOURCE)
    if not match:
        raise AssertionError(f"Missing production function: {name}")
    return match[0]


PREDICATE = "\n".join(function(n) for n in ("is_retired_haproxy_node", "is_retired_xray_aggregate_node", "is_retired_node_selected"))
APPLY = "\n".join(function(n) for n in (
    "ss_stage_begin", "ss_stage_elapsed",
    "ss_udp_state_lock_file", "ss_udp_next_token",
    "ss_udp_state_mark_rebuilding", "ss_udp_state_publish_stop",
    "ss_firewall_hold_is_active",
    "apply_ss",
))
CLEANUP = (
    "ss_pre_stop", "kill_process", "remove_ss_trigger_job",
    "remove_ss_reboot_job", "restore_conf", "flush_nat",
    "umount_dnsmasq_now", "restart_dnsmasq", "kill_cron_job",
)
STARTUP = (
    "ss_precheck_candidate_config", "detect", "resolv_server_ip", "load_module", "create_ipset",
    "create_dnsmasq_conf", "create_ss_json", "create_v2ray_json",
    "create_ss2022_json", "create_trojan_json", "create_trojango_json",
    "create_naive_json", "create_hy2_json", "hy2_prepare_current_profile", "start_ss_redir",
    "start_xray_core", "start_trojango", "start_naiveproxy", "start_hy2",
    "start_anytls", "start_dns", "mount_dnsmasq_now", "load_nat",
    "ss_dns_verify_runtime", "auto_start", "write_cron_job", "set_ss_reboot_job",
    "set_ss_trigger_job", "ss_post_start", "ip6tables", "ipset", "ip",
)
MOCKS = r'''
declare -A DB
echo_date(){ :; }
base64_decode(){ base64 -d; }
ps(){ :; }
nvram(){ :; }
iptables(){
  # The real HOLD helper may inspect an explicitly empty router at cold start.
  # No firewall mutation is allowed in this retired-node fixture.
  case "$*" in
    '-t nat -S'|'-t mangle -S')
      printf 'FW_READ=%s\n' "$*" >> "$FW_LOG"
      printf '%s\n' '-P PREROUTING ACCEPT' ;;
    '-t filter -S')
      printf 'FW_READ=%s\n' "$*" >> "$FW_LOG"
      printf '%s\n' '-P FORWARD ACCEPT' ;;
    *) printf 'FORBIDDEN=iptables %s\n' "$*"; exit 96 ;;
  esac
}
dbus(){
  case "$1" in
    get) printf '%s' "${DB[$2]}" ;;
    set) DB[${2%%=*}]=${2#*=} ;;
    remove) unset 'DB[$2]' ;;
    *) echo "Unexpected dbus action: $*" >&2; exit 94 ;;
  esac
  return 0
}
ss_config_get(){ dbus get "$1"; }
ss_config_list(){ dbus list "$1"; }
command_not_found_handle(){ echo "Unexpected command: $*" >&2; exit 95; }
'''


def run_shell(body, *, node_type="0", server="127.0.0.1", port="1090", lb_port="1090", ss2022="", use_json="0", custom_json=None, wan_action=False):
    encoded = base64.b64encode(json.dumps(custom_json).encode()).decode() if custom_json is not None else ""
    values = {
        "ss_basic_type": node_type, "ss_basic_server": server,
        "ss_basic_port": port, "SS2022": ss2022,
        "ss_basic_v2ray_use_json": use_json, "ss_basic_v2ray_json": encoded,
    }
    assignments = "\n".join(f"{key}={shlex.quote(value)}" for key, value in values.items())
    assignments += f"\nDB[ss_lb_port]={shlex.quote(lb_port)}\n"
    helpers = "\n".join(f'{name}(){{ printf "CALL={name}\\n"; }}' for name in CLEANUP)
    helpers += "\n" + "\n".join(
        f'{name}(){{ printf "FORBIDDEN={name}\\n"; exit 96; }}' for name in STARTUP
    )
    if wan_action:
        helpers += "\nps(){ echo '/bin/sh /jffs/scripts/wan-start'; }\n"
    shared = (ROOT / "shadowsocks/scripts/ss_xray_config.sh").read_text(encoding="utf-8")
    shared += "\n. " + shlex.quote(str(ROOT / "shadowsocks/scripts/ss_quic_guard.sh")) + "\n"
    with tempfile.TemporaryDirectory() as temporary:
        assignments += f"\nSS_FIREWALL_HOLD_FILE={shlex.quote(str(Path(temporary) / 'hold.expected'))}\n"
        assignments += f"FW_LOG={shlex.quote(str(Path(temporary) / 'reads'))}\n"
        script = "\n".join((shared, PREDICATE, APPLY, MOCKS, helpers, assignments, body))
        script += '\n[ ! -f "$FW_LOG" ] || cat "$FW_LOG"\n'
        result = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=10)
    if result.returncode:
        raise AssertionError(f"shell exit {result.returncode}: {result.stderr}\n{result.stdout}")
    if result.stderr:
        raise AssertionError(result.stderr)
    return result.stdout.splitlines()


class RetiredNodeTests(unittest.TestCase):
    def test_old_ss_ssr_and_legacy_empty_type_are_recognized(self):
        for node_type in ("0", "1", ""):
            with self.subTest(node_type=node_type):
                self.assertEqual(run_shell("if is_retired_haproxy_node; then echo yes; else echo no; fi", node_type=node_type), ["yes"])

    def test_ss2022_remapped_to_xray_is_recognized(self):
        self.assertEqual(run_shell("if is_retired_haproxy_node; then echo yes; else echo no; fi", node_type="3", ss2022="Y"), ["yes"])

    def test_unrelated_nodes_are_not_retired(self):
        cases = (
            {"server": "proxy.example.com"}, {"server": "192.0.2.1"},
            {"server": "127.0.0.10"}, {"server": "localhost"},
            {"port": "1091"}, {"lb_port": ""}, {"lb_port": "", "port": ""},
            {"node_type": "3"}, {"node_type": "3", "ss2022": "N"},
            {"node_type": "4"}, {"node_type": "5"},
        )
        for values in cases:
            with self.subTest(**values):
                self.assertEqual(run_shell("if is_retired_haproxy_node; then echo yes; else echo no; fi", **values), ["no"])

    def assert_safe_abort(self, *, reason, **values):
        lines = run_shell(r'''
apply_ss
printf 'ABORTED=%s\n' "$SS_START_ABORTED"
printf 'UDP=%s\nPROBE=%s\nDNS=%s\n' "${DB[ss_runtime_udp_state]}" "${DB[ss_runtime_udp_probe]}" "${DB[ss_runtime_dns_state]}"
printf 'REASON=%s\n' "${DB[ss_runtime_udp_text]}"
''', **values)
        self.assertEqual([line[5:] for line in lines if line.startswith("CALL=")], list(CLEANUP))
        self.assertIn("ABORTED=1", lines)
        self.assertIn("UDP=disabled", lines)
        self.assertIn("PROBE=fail", lines)
        self.assertIn("DNS=off", lines)
        self.assertIn("REASON=插件未启动：" + reason, lines)
        self.assertEqual([line for line in lines if line.startswith("FW_READ=")], [
            "FW_READ=-t nat -S", "FW_READ=-t mangle -S", "FW_READ=-t filter -S",
        ])
        self.assertFalse(any(line.startswith("FORBIDDEN=") for line in lines))

    def test_retired_haproxy_stops_before_generating_or_loading_rules(self):
        for node_type, ss2022 in (("0", ""), ("1", ""), ("", ""), ("3", "Y")):
            with self.subTest(node_type=node_type, ss2022=ss2022):
                self.assert_safe_abort(reason="HAProxy负载均衡节点已不再支持", node_type=node_type, ss2022=ss2022)

    def test_retired_koolgame_stops_before_generating_or_loading_rules(self):
        self.assert_safe_abort(reason="koolgame节点已不再支持", node_type="2", server="game.example.com", lb_port="")

    def test_old_xray_aggregate_stops_before_configuration_on_restart_and_wan(self):
        variants = (
            {"outbounds": [{"tag": "xagg_meta", "protocol": "blackhole", "settings": {"strategy": "leastPing"}},
                           {"tag": "xagg_1", "protocol": "freedom"}, {"tag": "xagg_2", "protocol": "freedom"}]},
            {"outbounds": [{"tag": "xagg_1", "protocol": "freedom"}, {"tag": "xagg_2", "protocol": "freedom"}]},
            {"outbound": {"tag": "xagg_meta", "protocol": "blackhole"}},
        )
        for custom in variants:
            for wan in (False, True):
                with self.subTest(custom=custom, wan_action=wan):
                    self.assert_safe_abort(reason="Xray本地聚合节点已不再支持", node_type="3", use_json="1", custom_json=custom, wan_action=wan)

    def test_ordinary_json_and_inactive_custom_fields_are_not_retired(self):
        old = {"outbounds": [{"tag": "xagg_meta", "protocol": "blackhole"}]}
        ordinary = {"outbounds": [{"tag": "proxy", "protocol": "freedom"}, {"tag": "blocked", "protocol": "blackhole"}]}
        variants = (
            {"custom_json": ordinary},
            {"custom_json": {"outbounds": [{"tag": "xagg_custom", "protocol": "freedom"}]}},
            {"custom_json": old, "use_json": "0"},
            {"custom_json": old, "ss2022": "Y"},
            {"custom_json": old, "node_type": "4"},
        )
        for options in variants:
            values = {"node_type": "3", "use_json": "1", **options}
            with self.subTest(**options):
                self.assertEqual(run_shell("if is_retired_xray_aggregate_node; then echo yes; else echo no; fi", **values), ["no"])

    def test_cleanup_only_signals_plugin_processes_through_symlink(self):
        with tempfile.TemporaryDirectory() as temporary:
            physical = Path(temporary) / "physical-bin"
            physical.mkdir()
            linked = Path(temporary) / "linked-bin"
            linked.symlink_to(physical, target_is_directory=True)
            for name in ("install.sh", "uninstall.sh"):
                with self.subTest(script=name):
                    source = (ROOT / "shadowsocks" / name).read_text(encoding="utf-8")
                    block = re.search(r"(?ms)^LEGACY_BIN_DIR=.*?^done$", source)[0]
                    block = block.replace("/koolshare/bin", shlex.quote(str(linked)))
                    mocks = r'''
LEGACY_BIN=haproxy
pidof(){ printf '101 102 103\n'; }
readlink(){
  case "$1" in
    /proc/101/exe) printf '%s/haproxy\n' "$PHYSICAL" ;;
    /proc/102/exe) printf '%s/haproxy (deleted)\n' "$PHYSICAL" ;;
    /proc/103/exe) printf '/opt/bin/haproxy\n' ;;
    *) exit 91 ;;
  esac
}
# This shell function always shadows the builtin: no real signal is sent.
kill(){ printf 'MOCK_KILL=%s\n' "$*"; }
'''
                    result = subprocess.run(
                        ["bash"], input=f"PHYSICAL={shlex.quote(str(physical))}\n" + mocks + block,
                        capture_output=True, text=True, timeout=10,
                    )
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual(result.stderr, "")
                    self.assertEqual(result.stdout.splitlines(), ["MOCK_KILL=101", "MOCK_KILL=102"])


if __name__ == "__main__":
    unittest.main()
