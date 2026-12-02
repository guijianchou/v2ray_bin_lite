"""Execute production IPv4 DNS helpers with isolated resolver/process fixtures."""
import base64
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / "shadowsocks/scripts/ss_dns.sh"
MAIN = (ROOT / "shadowsocks/ss/ssconfig.sh").read_text()
REBOOT = (ROOT / "shadowsocks/scripts/ss_reboot_job.sh").read_text()


def function(source, name):
    return re.search(r"(?ms)^" + name + r"\(\)\s*\{.*?^\}", source)[0]


def encoded(text):
    return base64.b64encode(text.encode()).decode()


class DnsWarmupTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.folder = Path(self.temp.name)
        tools = self.folder / "bin"
        tools.mkdir()
        self.log = self.folder / "queries.jsonl"
        resolver = tools / "nslookup"
        resolver.write_text('''#!/usr/bin/env python3
import json,os,sys,time
from pathlib import Path
domain,server=sys.argv[1:3]
with open(os.environ['DNS_QUERY_LOG'],'a') as f:
 f.write(json.dumps({'domain':domain,'server':server,'pid':os.getpid(),'at':time.monotonic()})+'\\n')
time.sleep(float(os.environ.get('DNS_QUERY_DELAY','0')))
if domain.startswith('fail'): raise SystemExit(1)
print('Server: resolver\\nAddress: 127.0.0.1#53\\n\\nNon-authoritative answer:')
print('Name: '+domain)
print('Address 1: 203.0.113.9')
print('Address 2: 203.0.113.10')
print('Address 3: 2001:db8::1')
''')
        resolver.chmod(0o755)
        self.env = {**os.environ, "PATH": str(tools) + ":" + os.environ["PATH"], "DNS_QUERY_LOG": str(self.log)}

    def tearDown(self):
        self.temp.cleanup()

    def run_shell(self, body, extra=None, timeout=15):
        script = f'. {shlex.quote(str(HELPER.with_name("ss_compat.sh")))}\n. {shlex.quote(str(HELPER))}\nbase64_decode(){{ base64 -d; }}\necho_date(){{ echo "$*"; }}\n'
        script += f'ipset(){{ cat >> {shlex.quote(str(self.folder / "ipset"))}; }}\n' + body
        return subprocess.run(["bash"], input=script, text=True, capture_output=True,
                              env={**self.env, **(extra or {})}, timeout=timeout)

    def queries(self):
        return [json.loads(line) for line in self.log.read_text().splitlines()] if self.log.exists() else []

    def reboot_body(self, record, **settings):
        state = self.folder / "dbus"
        state.mkdir(exist_ok=True)
        defaults = {"ss_basic_enable": "1", "ssconf_basic_node": "1", "ss_basic_type": "3",
                    "ss_basic_server": record.read_text().split("/")[1], "ss_basic_port": "443",
                    "ss_basic_v2ray_use_json": "0", "ss_basic_v2ray_json": "",
                    "ss_basic_tri_reboot_policy": "1", "ss_basic_tri_reboot_time": "5"}
        defaults.update(settings)
        for key, value in defaults.items():
            (state / key).write_text(value)
        body = function(REBOOT, "check_ip_identity") + "\n" + function(REBOOT, "check_ip")
        body = body.replace("/tmp/ss_host.conf", str(record)).replace("/var/lock/koolss.lock", str(self.folder / "apply.lock"))
        body += '\ndbus(){ cat ' + shlex.quote(str(state)) + '/"$2" 2>/dev/null; }\n'
        body += '\nget_server_resolver(){ echo 223.5.5.5; }\nlogger(){ :; }\nsh(){ echo "RESTART $*"; }\n'
        body += 'service(){ echo DNS_RESTART > ' + shlex.quote(str(self.folder / "dns_restart")) + '; }\ncheck_ip'
        return body

    def test_normalization_strips_comments_deduplicates_and_keeps_www(self):
        values = "Example.COM. # comment\nexample.com\nwww.example.com\n# ignore.example\nhttp://bad.example\n-bad.example\nbad-.example\nx..example\n1.2.3.4\na.example b.example\n"
        result = self.run_shell(f"printf '%s' {shlex.quote(values)} | ss_dns_normalize_domains")
        self.assertEqual(result.stdout.splitlines(), ["example.com", "www.example.com"])

    def test_answer_parser_rejects_resolver_ipv6_cname_and_invalid_addresses(self):
        answer = "Server: dns\nAddress: 223.5.5.5\nName: example.com\nAddress: 203.0.113.9\nAddress 2: 203.0.113.9\nAddress: 999.1.1.1\nAddress: 0.0.0.0\nAddress: 224.0.0.1\nAddress: 2001:db8::7\nAliases: 198.51.100.9\n"
        result = self.run_shell(f"printf '%s' {shlex.quote(answer)} | ss_dns_answer_ipv4")
        self.assertEqual(result.stdout.strip(), "203.0.113.9")

    def test_both_lists_use_dnsmasq_once_per_domain_and_batch_ipv4_results(self):
        result = self.run_shell(f"ss_wan_white_domain={encoded('common.example\nwww.example\ncommon.example')}\nss_wan_black_domain={encoded('common.example\nblack.example')}\nss_dns_warm_lists")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(self.queries()), 3)
        self.assertEqual({q['server'] for q in self.queries()}, {"127.0.0.1"})
        commands = (self.folder / "ipset").read_text()
        self.assertIn("add white_list 203.0.113.9", commands)
        self.assertIn("add black_list 203.0.113.10", commands)
        self.assertNotIn("2001:", commands)
        self.assertEqual(commands.count("COMMIT"), 1)
        self.assertIn("成功3", result.stdout)

    def test_parallel_queries_reduce_serial_wait(self):
        body = f"ss_wan_white_domain={encoded('a.example\nb.example\nc.example')}\nss_dns_warm_lists"
        started = time.monotonic()
        result = self.run_shell(body, {"DNS_QUERY_DELAY": "0.3"})
        elapsed = time.monotonic() - started
        self.assertEqual(result.returncode, 0, result.stderr)
        started_at = [q['at'] for q in self.queries()]
        self.assertLess(max(started_at) - min(started_at), 0.25)
        self.assertLess(elapsed, 1.5)

    def test_total_budget_kills_slow_queries_without_late_writers(self):
        domains = "\n".join(f"slow{i}.example" for i in range(20))
        started = time.monotonic()
        result = self.run_shell(f"ss_wan_white_domain={encoded(domains)}\nSS_DNS_WARM_BUDGET=2\nss_dns_warm_lists", {"DNS_QUERY_DELAY": "20"})
        elapsed = time.monotonic() - started
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertLess(elapsed, 4)
        self.assertEqual(len(self.queries()), 3)
        self.assertIn("未查询17", result.stdout)
        self.assertFalse((self.folder / "ipset").exists())
        for q in self.queries():
            with self.assertRaises(ProcessLookupError):
                os.kill(q['pid'], 0)

    def test_query_failure_and_timeout_never_produce_fallback_addresses(self):
        for domain, delay in (("fail.example", "0"), ("slow.example", "20")):
            with self.subTest(domain=domain):
                result = self.run_shell(f"ss_dns_query_ipv4 {domain} 223.5.5.5 1", {"DNS_QUERY_DELAY": delay})
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(result.stdout, "")

    def test_killed_apply_cannot_write_late_results_into_new_sets(self):
        script = f'. {shlex.quote(str(HELPER.with_name("ss_compat.sh")))}\n. {shlex.quote(str(HELPER))}\nbase64_decode(){{ base64 -d; }}\necho_date(){{ :; }}\n'
        script += f'ipset(){{ cat >> {shlex.quote(str(self.folder / "ipset"))}; }}\n'
        script += f'ss_wan_white_domain={encoded("slow.example")}\nss_dns_warm_lists\n'
        process = subprocess.Popen(["bash"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                   text=True, env={**self.env, "DNS_QUERY_DELAY": "0.7"})
        process.stdin.write(script)
        process.stdin.close()
        process.stdin = None
        try:
            deadline = time.monotonic() + 3
            while not self.log.exists() and time.monotonic() < deadline:
                time.sleep(0.01)
            self.assertTrue(self.log.exists())
            process.kill()
            process.communicate(timeout=4)
            self.assertFalse((self.folder / "ipset").exists())
        finally:
            if process.poll() is None:
                process.kill()
                process.communicate(timeout=4)

    def test_smartdns_and_home_white_rules_use_selected_ports(self):
        for mode, dns, direct, expected in (("1", "13", "", "127.0.0.1#5335"), ("6", "2", "", "8.8.8.8#53"), ("6", "2", "9.9.9.9#5353", "9.9.9.9#5353")):
            with self.subTest(mode=mode, dns=dns, direct=direct):
                config = function(MAIN, "detect_domain") + "\n" + function(MAIN, "create_dnsmasq_conf")
                for prefix in ("/tmp/", "/jffs/", "/koolshare/"):
                    config = config.replace(prefix, str(self.folder / prefix.strip("/")) + "/")
                for path in ("tmp", "jffs/configs/dnsmasq.d", "jffs/scripts", "koolshare/ss/rules"):
                    (self.folder / path).mkdir(parents=True, exist_ok=True)
                (self.folder / "koolshare/ss/rules/gfwlist.conf").write_text("")
                body = config + f"\nss_basic_mode={mode}\nss_dns_china={dns}\nss_direct_user={shlex.quote(direct)}\nss_foreign_dns=9\nDNSF_PORT=7913\nDNSC_PORT=53\nss_wan_white_domain={encoded('www.example.com\nWWW.EXAMPLE.COM # repeat')}\ncreate_dnsmasq_conf"
                result = self.run_shell(body)
                self.assertEqual(result.returncode, 0, result.stderr)
                conf = (self.folder / "tmp/wblist.conf").read_text()
                self.assertEqual(conf.count("server=/.www.example.com/" + expected), 1)

    def test_reboot_query_failure_preserves_record_and_never_restarts(self):
        record = self.folder / "ss_host.conf"
        record.write_text("address=/fail.example/203.0.113.7\n")
        body = self.reboot_body(record)
        result = self.run_shell(body)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(record.read_text(), "address=/fail.example/203.0.113.7\n")
        self.assertEqual(result.stdout, "")

    def test_reboot_ignores_reordered_answers_but_updates_real_changes(self):
        for old, restart in (("203.0.113.10", False), ("198.51.100.2", True)):
            with self.subTest(old=old):
                record = self.folder / "ss_host.conf"
                record.write_text(f"address=/node.example/{old}\n")
                body = self.reboot_body(record)
                result = self.run_shell(body)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual("RESTART" in result.stdout, restart)
                expected = "203.0.113.9" if restart else old
                self.assertEqual(record.read_text(), f"address=/node.example/{expected}\n")
                if restart:
                    self.assertIn("ssconfig.sh start", result.stdout)

    def test_reboot_discards_changed_node_disabled_or_replaced_record(self):
        for change in ("node", "disabled", "record", "removed", "trigger_off"):
            with self.subTest(change=change):
                self.log.unlink(missing_ok=True)
                record = self.folder / "ss_host.conf"
                initial = "address=/old.example/198.51.100.2\n"
                record.write_text(initial)
                script = f'. {shlex.quote(str(HELPER.with_name("ss_compat.sh")))}\n. {shlex.quote(str(HELPER))}\n' + self.reboot_body(record)
                process = subprocess.Popen(["bash"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                           text=True, env={**self.env, "DNS_QUERY_DELAY": "0.5"})
                process.stdin.write(script)
                process.stdin.close()
                process.stdin = None
                try:
                    deadline = time.monotonic() + 3
                    while not self.log.exists() and time.monotonic() < deadline:
                        time.sleep(0.01)
                    self.assertTrue(self.log.exists())
                    expected = initial
                    if change == "node":
                        (self.folder / "dbus/ssconf_basic_node").write_text("2")
                    elif change == "disabled":
                        (self.folder / "dbus/ss_basic_enable").write_text("0")
                    elif change == "trigger_off":
                        (self.folder / "dbus/ss_basic_tri_reboot_time").write_text("0")
                    elif change == "record":
                        expected = "address=/new.example/192.0.2.5\n"
                        record.write_text(expected)
                    else:
                        record.unlink()
                    out, err = process.communicate(timeout=4)
                    self.assertEqual(process.returncode, 0, err)
                    self.assertEqual(out, "")
                    self.assertFalse((self.folder / "dns_restart").exists())
                    if change == "removed":
                        self.assertFalse(record.exists())
                    else:
                        self.assertEqual(record.read_text(), expected)
                finally:
                    if process.poll() is None:
                        process.kill()
                        process.communicate(timeout=4)

    def test_reboot_active_apply_lock_wins_without_waiting_or_mutation(self):
        import fcntl
        record = self.folder / "ss_host.conf"
        initial = "address=/node.example/198.51.100.2\n"
        record.write_text(initial)
        with (self.folder / "apply.lock").open("w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            result = self.run_shell(self.reboot_body(record))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, "")
        self.assertEqual(record.read_text(), initial)

    def test_reboot_preexisting_stale_record_and_disabled_state_do_not_query(self):
        record = self.folder / "ss_host.conf"
        initial = "address=/old.example/198.51.100.2\n"
        for settings in ({"ss_basic_server": "new.example"}, {"ss_basic_enable": "0"},
                         {"ss_basic_tri_reboot_time": "0"}):
            with self.subTest(settings=settings):
                record.write_text(initial)
                result = self.run_shell(self.reboot_body(record, **settings))
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout, "")
                self.assertEqual(record.read_text(), initial)
        self.assertEqual(self.queries(), [])

    def test_reboot_dnsmasq_policy_updates_under_lock(self):
        record = self.folder / "ss_host.conf"
        record.write_text("address=/node.example/198.51.100.2\n")
        result = self.run_shell(self.reboot_body(record, ss_basic_tri_reboot_policy="0"))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, "")
        self.assertEqual(record.read_text(), "address=/node.example/203.0.113.9\n")
        self.assertTrue((self.folder / "dns_restart").exists())

    def test_reboot_custom_xray_json_validates_current_outbound_host(self):
        record = self.folder / "ss_host.conf"
        for kind, host, should_restart in (("vnext", "node.example", True),
                                           ("servers", "node.example", True),
                                           ("servers", "changed.example", False)):
            with self.subTest(kind=kind, host=host):
                record.write_text("address=/node.example/198.51.100.2\n")
                custom = encoded(json.dumps({"outbounds": [{"settings": {kind: [{"address": host}]}}]}))
                result = self.run_shell(self.reboot_body(record, ss_basic_server="",
                                        ss_basic_v2ray_use_json="1", ss_basic_v2ray_json=custom))
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual("ssconfig.sh start" in result.stdout, should_restart)
                expected = "203.0.113.9" if should_restart else "198.51.100.2"
                self.assertEqual(record.read_text(), f"address=/node.example/{expected}\n")

    def test_reboot_canonicalizes_record_host_without_losing_original_snapshot(self):
        record = self.folder / "ss_host.conf"
        for old_ip, should_restart in (("198.51.100.2", True), ("203.0.113.10", False)):
            with self.subTest(old_ip=old_ip):
                original = f"address=/NODE.Example./{old_ip}\n"
                record.write_text(original)
                result = self.run_shell(self.reboot_body(record, ss_basic_server="Node.Example."))
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual("ssconfig.sh start" in result.stdout, should_restart)
                expected = "address=/node.example/203.0.113.9\n" if should_restart else original
                self.assertEqual(record.read_text(), expected)
        self.assertTrue(all(query["domain"] == "node.example" for query in self.queries()))

    def test_reboot_legacy_single_outbound_json(self):
        record = self.folder / "ss_host.conf"
        record.write_text("address=/node.example/198.51.100.2\n")
        custom = encoded(json.dumps({"outbound": {"settings": {"vnext": [{"address": "NODE.EXAMPLE."}]}}}))
        result = self.run_shell(self.reboot_body(record, ss_basic_server="",
                                ss_basic_v2ray_use_json="1", ss_basic_v2ray_json=custom))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("ssconfig.sh start", result.stdout)
        self.assertEqual(record.read_text(), "address=/node.example/203.0.113.9\n")

    def test_dns_verify_runtime_retries_once_and_guards_stale_revision_or_generation(self):
        # 1) Transient first failure retries once and publishes ready.
        body_retry = r'''
declare -A DB=([ss_basic_enable]=1 [ss_runtime_config_revision]=rev1 [ss_runtime_exit_generation]=gen1)
dbus(){
  case "$1" in
    get) printf '%s' "${DB[$2]}" ;;
    set) DB[${2%%=*}]=${2#*=} ;;
  esac
}
sleep(){ :; }
tries=0
ss_dns_query_ipv4(){
  tries=$((tries + 1))
  [ "$3" = 5 ] || return 9
  [ "$tries" -ge 2 ] && { echo 142.250.1.1; return 0; }
  return 1
}
ss_dns_verify_runtime rev1 gen1
printf 'RC=%s TRIES=%s STATE=%s\n' "$?" "$tries" "${DB[ss_runtime_dns_query_state]}"
'''
        res_retry = self.run_shell(body_retry)
        self.assertEqual(res_retry.returncode, 0, res_retry.stderr)
        self.assertIn("RC=0 TRIES=2 STATE=ready", res_retry.stdout)

        # 2) Persistent failure publishes degraded.
        body_fail = r'''
declare -A DB=([ss_basic_enable]=1 [ss_runtime_config_revision]=rev1 [ss_runtime_exit_generation]=gen1)
dbus(){
  case "$1" in
    get) printf '%s' "${DB[$2]}" ;;
    set) DB[${2%%=*}]=${2#*=} ;;
  esac
}
sleep(){ :; }
ss_dns_query_ipv4(){ return 1; }
ss_dns_verify_runtime rev1 gen1
printf 'RC=%s STATE=%s\n' "$?" "${DB[ss_runtime_dns_query_state]}"
'''
        res_fail = self.run_shell(body_fail)
        self.assertIn("RC=1 STATE=degraded", res_fail.stdout)

        # 3) Stale generation, stale revision, or disabled plugin never overwrites state.
        for label, mutate in (
            ("gen_changed", "DB[ss_runtime_exit_generation]=gen2"),
            ("rev_changed", "DB[ss_runtime_config_revision]=rev2"),
            ("disabled", "DB[ss_basic_enable]=0"),
        ):
            with self.subTest(case=label):
                body_stale = f'''
declare -A DB=([ss_basic_enable]=1 [ss_runtime_config_revision]=rev1 [ss_runtime_exit_generation]=gen1 [ss_runtime_dns_query_state]=untouched)
dbus(){{
  case "$1" in
    get) printf '%s' "${{DB[$2]}}" ;;
    set) DB[${{2%%=*}}]=${{2#*=}} ;;
  esac
}}
sleep(){{ :; }}
ss_dns_query_ipv4(){{ {mutate}; return 1; }}
ss_dns_verify_runtime rev1 gen1
printf 'RC=%s STATE=%s\\n' "$?" "${{DB[ss_runtime_dns_query_state]}}"
'''
                res_stale = self.run_shell(body_stale)
                self.assertEqual(res_stale.returncode, 0, res_stale.stderr)
                self.assertIn("RC=0 STATE=untouched", res_stale.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
