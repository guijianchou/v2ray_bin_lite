"""End-to-end regressions for lifecycle lock, ARM jq snapshot, Xray/SS chain, and HY2 isolation."""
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
import unittest

from test_retired_features import CLEANUP, STARTUP, function
from test_routing import FUNCTIONS, MOCKS, ROOT, SOURCE, run_shell


LIFECYCLE = ROOT / "shadowsocks/scripts/ss_lifecycle.sh"
SNAPSHOT = ROOT / "shadowsocks/scripts/ss_config_snapshot.sh"
XRAY_CFG = ROOT / "shadowsocks/scripts/ss_xray_config.sh"
DNS_HELPER = ROOT / "shadowsocks/scripts/ss_dns.sh"
HY2_HELPER = ROOT / "shadowsocks/scripts/ss_hy2.sh"
POSTCONF = ROOT / "shadowsocks/ss/rules/dnsmasq.postconf"
SS_CONFIG = ROOT / "shadowsocks/scripts/ss_config.sh"
ARM_JQ = ROOT / "shadowsocks/bin/jq"


class LifecycleLockTests(unittest.TestCase):
    def test_apply_log_preserves_exit_and_latest_owner_under_overlap(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            wrapper = SS_CONFIG.read_text().replace("/koolshare/scripts/ss_compat.sh",
                str(ROOT / "shadowsocks/scripts/ss_compat.sh")).replace(
                "/koolshare/ss/ssconfig.sh", str(root / "child")).replace(
                "/var/lock/koolss_log.lock", str(root / "lock")).replace(
                "/tmp/koolss_apply_log", str(root / "capture"))
            (root / "wrapper").write_text(wrapper)
            (root / "dbus").write_text('''#!/bin/sh
case "$1" in
  get) cat "$LOG_TEST_DIR/$2" 2>/dev/null ;;
  set) value=${2#*=}; printf '%s' "$value" | cut -b 1-3500 | tr -d '\\n' > "$LOG_TEST_DIR/${2%%=*}" ;;
esac
''')
            (root / "child").write_text('''#!/bin/sh
echo started "$SS_APPLY_ID"
umask > "$LOG_TEST_DIR/observed_umask"
if [ "$SS_APPLY_ID" = "123-1" ]; then
    touch "$LOG_TEST_DIR/ready"
    while [ ! -f "$LOG_TEST_DIR/release" ]; do sleep 0.02; done
else
    # A user's post-start hook can leave stdout open after returning.
    sleep 8 &
    echo "$!" > "$LOG_TEST_DIR/sleeper"
    awk 'BEGIN { for (i=0; i<600; i++) print "long Chinese log 模拟日志", i }'
    echo 'final diagnostic' >&2
fi
exit 7
''')
            for program, source in [('ps', 'echo 1234-httpd'), ('base64_encode', 'base64'), ('base64_decode', 'base64 -d')]:
                (root / program).write_text('#!/bin/sh\n' + source + '\n')
            for name in ['ps', 'base64_encode', 'base64_decode', 'dbus']:
                (root / name).chmod(0o755)
            env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", LOG_TEST_DIR=tmp)
            def start(token):
                record = json.dumps({'ss_basic_enable': '1', 'ss_runtime_apply_id': token})
                (root / "ss_config_apply").write_text(base64.b64encode(record.encode()).decode())
                return subprocess.Popen(["sh", str(root / "wrapper")], env=env, text=True, umask=0o027,
                                        stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            import time
            import signal
            older = start('123-1')
            try:
                deadline = time.monotonic() + 4
                while not (root / 'ready').exists() and time.monotonic() < deadline:
                    time.sleep(0.02)
                self.assertTrue((root / 'ready').exists())
                newer = start('123-2')
                out, err = newer.communicate(timeout=4)
                self.assertEqual(newer.returncode, 7, err)
                self.assertEqual(int((root / 'observed_umask').read_text(), 8), 0o027)
                self.assertIn('SS_APPLY_END 123-2 7', out)
                self.assertNotIn('SS_CAPTURE_DONE', out)
                saved = (root / 'koolss_log_data').read_text()
                header, encoded = saved.split(':')
                self.assertEqual(header.split(), ['123-2', '7', '1', str(len(encoded))])
                self.assertIn('final diagnostic', base64.b64decode(encoded).decode())
            finally:
                (root / 'release').touch()
                if (root / 'sleeper').exists():
                    try:
                        os.kill(int((root / 'sleeper').read_text()), signal.SIGTERM)
                    except ProcessLookupError:
                        pass
                out, err = older.communicate(timeout=4)
            self.assertIn('SS_APPLY_END 123-1 7', out)
            self.assertEqual((root / 'koolss_log_data').read_text(), saved)
            self.assertEqual(list(root.glob('capture.*')), [])

    def test_apply_wrapper_bootstraps_path_recovers_truncated_record_and_avoids_tail_c(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            kbin = root / "kbin"
            kscripts = root / "kscripts"
            kbin.mkdir()
            kscripts.mkdir()
            (kscripts / "base.sh").write_text(f'PATH="{kbin}:$PATH"\nexport PATH\n')
            # Place base64_encode, base64_decode, and jq ONLY in the bootstrapped kbin dir,
            # and shadow tail with a failing stub to prove BusyBox builds without tail -c still archive.
            real_jq = shutil.which("jq")
            self.assertTrue(real_jq, "jq must be installed in test environment")
            (kbin / "jq").write_text(f'#!/bin/sh\nexec {shlex.quote(real_jq)} "$@"\n')
            (kbin / "base64_encode").write_text('#!/bin/sh\nexec base64\n')
            (kbin / "base64_decode").write_text('#!/bin/sh\nexec base64 -d\n')
            (root / "tail").write_text('#!/bin/sh\necho "tail -c unavailable" >&2\nexit 1\n')
            (root / "ps").write_text('#!/bin/sh\necho 1234-httpd\n')
            (root / "dbus").write_text('''#!/bin/sh
case "$1" in
  get) cat "$LOG_TEST_DIR/$2" 2>/dev/null ;;
  set) value=${2#*=}; printf '%s' "$value" | cut -b 1-2400 | tr -d '\\n' > "$LOG_TEST_DIR/${2%%=*}" ;;
  remove) rm -f "$LOG_TEST_DIR/$2" ;;
esac
''')
            (root / "child").write_text('''#!/bin/sh
printf 'CHILD_REC=%s CHILD_TRUNC=%s CHILD_ID=%s\n' "${SS_CONFIG_APPLY_RECORD:-empty}" "${SS_APPLY_RECORD_TRUNCATED:-0}" "${SS_APPLY_ID:-none}"
awk 'BEGIN { for (i=0; i<300; i++) print "中文启动日志行", i }'
echo 'tail-free-diagnostic' >&2
exit 0
''')
            for p in [kbin / "jq", kbin / "base64_encode", kbin / "base64_decode", root / "tail", root / "ps", root / "dbus"]:
                p.chmod(0o755)
            wrapper = SS_CONFIG.read_text().replace(
                "/koolshare/scripts/base.sh", str(kscripts / "base.sh")).replace(
                "/koolshare/bin", str(kbin)).replace(
                "/koolshare/scripts/ss_compat.sh", str(ROOT / "shadowsocks/scripts/ss_compat.sh")).replace(
                "/koolshare/ss/ssconfig.sh", str(root / "child")).replace(
                "/var/lock/koolss_log.lock", str(root / "lock")).replace(
                "/tmp/koolss_apply_log", str(root / "capture"))
            (root / "wrapper").write_text(wrapper)
            # Minimal system PATH without kbin (and with broken tail shadowing system tail).
            sys_path = f"{root}:/usr/bin:/bin"
            env = dict(os.environ, PATH=sys_path, LOG_TEST_DIR=tmp)
            # Case 1: ss_config_apply truncated by DBus, ss_runtime_apply_id/len present.
            (root / "ss_config_apply").write_text("eyJzc19iYXNpY19lbmFibGUiOiIxIiwidHJ1bmNhdGVk")
            (root / "ss_runtime_apply_id").write_text("1700000001000-42")
            (root / "ss_runtime_apply_len").write_text("5000")
            res = subprocess.run(["sh", str(root / "wrapper")], env=env, capture_output=True, text=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            self.assertIn("SS_APPLY 1700000001000-42", res.stdout)
            self.assertIn("CHILD_REC=empty CHILD_TRUNC=1 CHILD_ID=1700000001000-42", res.stdout)
            self.assertIn("SS_APPLY_END 1700000001000-42 0", res.stdout)
            saved = (root / "koolss_log_data").read_text()
            header, encoded = saved.split(":", 1)
            self.assertEqual(header.split(), ["1700000001000-42", "0", "1", str(len(encoded))])
            self.assertIn("tail-free-diagnostic", base64.b64decode(encoded).decode())
            # Case 2: stale intact ss_config_apply left behind when newer apply record was rejected.
            old_rec = base64.b64encode(json.dumps({"ss_basic_enable": "1", "ss_runtime_apply_id": "1700000001000-42"}).encode()).decode()
            (root / "ss_config_apply").write_text(old_rec)
            (root / "ss_runtime_apply_id").write_text("1700000009000-99")
            (root / "ss_runtime_apply_len").write_text("6000")
            res2 = subprocess.run(["sh", str(root / "wrapper")], env=env, capture_output=True, text=True, timeout=10)
            self.assertEqual(res2.returncode, 0, res2.stderr + res2.stdout)
            self.assertIn("SS_APPLY 1700000009000-99", res2.stdout)
            self.assertIn("CHILD_REC=empty CHILD_TRUNC=1 CHILD_ID=1700000009000-99", res2.stdout)
            self.assertIn("SS_APPLY_END 1700000009000-99 0", res2.stdout)

    def test_persistent_lock_prevents_three_way_flock_overlap(self):
        with tempfile.TemporaryDirectory() as tmp:
            lock = Path(tmp) / "koolss.lock"
            events = Path(tmp) / "events"
            worker = f'''
. {shlex.quote(str(LIFECYCLE))}
LOCK_FILE={shlex.quote(str(lock))}
ss_lifecycle_lock || exit 1
printf 'ENTER %s\\n' "$1" >> {shlex.quote(str(events))}
sleep 0.25
printf 'LEAVE %s\\n' "$1" >> {shlex.quote(str(events))}
ss_lifecycle_unlock
'''
            procs = [subprocess.Popen(["sh", "-c", worker, "w", str(i)]) for i in range(3)]
            for proc in procs:
                self.assertEqual(proc.wait(timeout=10), 0)
            self.assertTrue(lock.exists())
            inode_before = lock.stat().st_ino
            # A fourth acquisition reuses the exact same inode.
            self.assertEqual(subprocess.run(["sh", "-c", worker, "w", "3"], timeout=10).returncode, 0)
            self.assertEqual(lock.stat().st_ino, inode_before)
            active = 0
            max_active = 0
            for line in events.read_text().splitlines():
                kind, _ = line.split()
                active += 1 if kind == "ENTER" else -1
                max_active = max(max_active, active)
            self.assertEqual(max_active, 1)
            self.assertEqual(active, 0)

    def test_child_shell_inherits_lock_without_releasing_parent(self):
        with tempfile.TemporaryDirectory() as tmp:
            lock = Path(tmp) / "koolss.lock"
            script = f'''
. {shlex.quote(str(LIFECYCLE))}
LOCK_FILE={shlex.quote(str(lock))}
ss_lifecycle_lock || exit 1
sh -c '. {shlex.quote(str(LIFECYCLE))}; LOCK_FILE={shlex.quote(str(lock))}; ss_lifecycle_lock || exit 2; ss_lifecycle_unlock' || exit 3
# Parent must STILL hold the exclusive lock against an unrelated contender.
if flock -n {shlex.quote(str(lock))} true; then exit 4; fi
ss_lifecycle_unlock
flock -n {shlex.quote(str(lock))} true || exit 5
'''
            res = subprocess.run(["sh", "-c", script], capture_output=True, text=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)

    def test_core_launchers_do_not_leak_lock_fd(self):
        with tempfile.TemporaryDirectory() as tmp:
            lock = Path(tmp) / "koolss.lock"
            fd_log = Path(tmp) / "fds"
            # Use real child executables so fork+exec fd inheritance is genuinely verified.
            for name, tag in (("ss-redir", "SS"), ("anytls", "ANYTLS")):
                exe = Path(tmp) / name
                exe.write_text(f'#!/bin/sh\n[ -e "/proc/$$/fd/8" ] && echo LEAK_{tag} >> {shlex.quote(str(fd_log))} || echo CLEAN_{tag} >> {shlex.quote(str(fd_log))}\n')
                exe.chmod(0o755)
            body = f'''
. {shlex.quote(str(LIFECYCLE))}
LOCK_FILE={shlex.quote(str(lock))}
PATH={shlex.quote(tmp)}:"$PATH"
ss_lifecycle_lock || exit 1
start_haveged(){{ :; }}
ss_arg(){{ :; }}
ss_wait_core_ready(){{ return 0; }}
close_in_five(){{ exit 9; }}
CONFIG_FILE={shlex.quote(tmp + "/ss.json")}
ss_basic_type=0; ss_basic_ss_v2ray_plugin=0; mangle=1
'''
            redir = function("start_ss_redir").replace("/var/run/shadowsocks.pid", shlex.quote(tmp + "/ss.pid"))
            anytls = function("start_anytls").replace("/koolshare/bin", shlex.quote(tmp)).replace("/tmp/anytls.log", shlex.quote(tmp + "/anytls.log"))
            script = FUNCTIONS + "\n" + MOCKS + "\n" + redir + "\n" + anytls + "\n" + body
            script += '\nstart_ss_redir\nss_basic_server=1.2.3.4; ss_basic_port=443; ss_basic_password=pw; ss_basic_trojan_sni=sni.example\nstart_anytls\nwait\nss_lifecycle_unlock\n'
            res = subprocess.run(["bash"], input=script, capture_output=True, text=True, timeout=10)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            lines = fd_log.read_text().splitlines()
            self.assertEqual(lines, ["CLEAN_SS", "CLEAN_ANYTLS"])


class ConfigSnapshotTests(unittest.TestCase):
    def jq_wrapper(self):
        if shutil.which("qemu-arm") and ARM_JQ.is_file():
            return f'jq(){{ command qemu-arm {shlex.quote(str(ARM_JQ))} "$@"; }}\n'
        return ""

    def test_firmware_arm_jq_snapshot_roundtrips_base64_padding_and_omits_empty_keys(self):
        payload = {
            "ss_basic_enable": "1",
            "ss_basic_server": "node.example.com",
            "ss_basic_password": base64.b64encode(b"abcde").decode(),  # ends with single '='
            "ss_wan_black_ip": base64.b64encode(b"abcd").decode(),     # ends with '=='
            "ss_basic_ss_v2ray_plugin_opts": "obfs=http;obfs-host=www.bing.com",
            "ss_acl_mode_2": "",  # deleted key must not appear in snapshot
            "ssconf_basic_node": "1",
            "ssconf_basic_server_1": "node.example.com",
        }
        self.assertTrue(payload["ss_basic_password"].endswith("=") and not payload["ss_basic_password"].endswith("=="))
        self.assertTrue(payload["ss_wan_black_ip"].endswith("=="))
        encoded = base64.b64encode(json.dumps(payload).encode()).decode()
        script = self.jq_wrapper() + f'. {shlex.quote(str(SNAPSHOT.with_name("ss_compat.sh")))}\n. {shlex.quote(str(SNAPSHOT))}\n' + r'''
base64_decode(){ base64 -d; }
ss_config_capture || exit 1
ss_config_import || exit 2
printf 'PW=%s\nBLK=%s\nOPTS=%s\nORIG=%s\nACL=%s\n' \
  "$ss_basic_password" "$ss_wan_black_ip" "$ss_basic_ss_v2ray_plugin_opts" \
  "$SS_CONFIG_SERVER_ORIGINAL" "$(ss_config_list ss_acl_mode_)"
'''
        res = subprocess.run(["sh"], input=f"SS_CONFIG_APPLY_RECORD={shlex.quote(encoded)}\n" + script,
                             capture_output=True, text=True, timeout=15)
        self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
        out = dict(line.split("=", 1) for line in res.stdout.splitlines())
        self.assertEqual(out["PW"], payload["ss_basic_password"])
        self.assertEqual(out["BLK"], payload["ss_wan_black_ip"])
        self.assertEqual(out["OPTS"], payload["ss_basic_ss_v2ray_plugin_opts"])
        self.assertEqual(out["ORIG"], "node.example.com")
        self.assertEqual(out["ACL"], "")

    def test_firmware_arm_jq_rejects_malformed_snapshot_records(self):
        bad_records = [
            {"ss_basic_server": "missing-enable"},
            {"ss_basic_enable": "2"},
            {"ss_basic_enable": "1", "bad-key": "1"},
            {"ss_basic_enable": "1", "other_key": "1"},
            {"ss_basic_enable": "1", "ss_a": "line1\nline2"},
            {"ss_basic_enable": "1", "ss_a": "line1\rline2"},
            {"ss_basic_enable": "1", "ss_a": "null\x00byte"},
            {"ss_basic_enable": "1", "ss_a": "\x00前置字符"},
            {"ss_basic_enable": "1", "ss_a": 0},
            ["not", "an", "object"],
        ]
        for bad in bad_records:
            with self.subTest(bad=bad):
                encoded = base64.b64encode(json.dumps(bad).encode()).decode()
                script = self.jq_wrapper() + f'. {shlex.quote(str(SNAPSHOT.with_name("ss_compat.sh")))}\n. {shlex.quote(str(SNAPSHOT))}\nbase64_decode(){{ base64 -d; }}\n'
                script += f'SS_CONFIG_APPLY_RECORD={shlex.quote(encoded)}\nss_config_capture\n'
                res = subprocess.run(["sh"], input=script, capture_output=True, text=True, timeout=15)
                self.assertNotEqual(res.returncode, 0, f"Unexpectedly accepted {bad}")

    def test_dbus_snapshot_ignores_foreign_ss_keys_and_rejects_unstable_dbus(self):
        script = f'. {shlex.quote(str(SNAPSHOT.with_name("ss_compat.sh")))}\n. {shlex.quote(str(SNAPSHOT))}\n' + r'''
sleep(){ :; }
dbus(){
  printf 'ss_basic_enable=1\nss_basic_server=a.example\nssh_port=22\nssr_legacy=1\nss_basic_state_china=ok\nss_basic_xray_version=26.6.1\n'
}
ss_config_capture || exit 1
ss_config_import || exit 2
printf 'SERVER=%s\n' "$ss_basic_server"
'''
        res = subprocess.run(["sh"], input=script, capture_output=True, text=True, timeout=10)
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(res.stdout.strip(), "SERVER=a.example")

        with tempfile.TemporaryDirectory() as tmp:
            counter = Path(tmp) / "count"
            counter.write_text("0\n")
            unstable = f'. {shlex.quote(str(SNAPSHOT.with_name("ss_compat.sh")))}\n. {shlex.quote(str(SNAPSHOT))}\nCOUNTER={shlex.quote(str(counter))}\n' + r'''
sleep(){ :; }
dbus(){
  n=$(cat "$COUNTER"); n=$((n+1)); printf '%s\n' "$n" > "$COUNTER"
  printf 'ss_basic_enable=1\nss_basic_server=s%s.example\n' "$n"
}
ss_config_capture
'''
            res2 = subprocess.run(["sh"], input=unstable, capture_output=True, text=True, timeout=10)
            self.assertNotEqual(res2.returncode, 0)

    def test_wan_start_ignores_stale_apply_record_and_only_matching_record_is_cleared(self):
        out, _ = run_shell(r'''
DB[ss_config_apply]=RECORD_1
SS_CONFIG_APPLY_CONSUMED=RECORD_1
ss_clear_consumed_apply_record
printf 'AFTER_MATCH=%s\n' "${DB[ss_config_apply]:-CLEARED}"
DB[ss_config_apply]=RECORD_2
SS_CONFIG_APPLY_CONSUMED=RECORD_1
ss_clear_consumed_apply_record
printf 'AFTER_NEWER=%s\n' "${DB[ss_config_apply]:-CLEARED}"
''')
        self.assertIn("AFTER_MATCH=CLEARED", out)
        self.assertIn("AFTER_NEWER=RECORD_2", out)

        # Verify ss_config.sh unsets SS_CONFIG_APPLY_RECORD under wan-start.
        with tempfile.TemporaryDirectory() as tmp:
            fake_ssconfig = Path(tmp) / "ssconfig.sh"
            fake_ssconfig.write_text('printf "REC=%s UI=%s\\n" "${SS_CONFIG_APPLY_RECORD:-empty}" "${SS_CONFIG_FROM_UI:-0}"\n')
            patched = SS_CONFIG.read_text().replace("/koolshare/ss/ssconfig.sh", str(fake_ssconfig))
            wan_script = 'ps(){ echo "123 root /bin/sh /jffs/scripts/wan-start"; }\ndbus(){ echo STALE; }\n' + patched
            ui_script = 'ps(){ echo "123 root httpd"; }\ndbus(){ echo FRESH; }\n' + patched
            r_wan = subprocess.run(["sh"], input=wan_script, capture_output=True, text=True, timeout=5)
            r_ui = subprocess.run(["sh"], input=ui_script, capture_output=True, text=True, timeout=5)
            self.assertEqual(r_wan.stdout.strip(), "REC=empty UI=0")
            self.assertEqual(r_ui.stdout.strip(), "REC=FRESH UI=1")

    def test_dnsmasq_postconf_consumes_frozen_plan_over_live_dbus(self):
        with tempfile.TemporaryDirectory() as tmp:
            plan = Path(tmp) / "ss_dnsmasq.plan"
            conf = Path(tmp) / "dnsmasq.conf"
            conf.write_text("cache-size=1500\nno-poll\n")
            plan.write_text("ss_basic_mode=1\nss_dns_china=13\nss_dns_china_user=\nss_direct_user=8.8.8.8#53\ngfw_on=\nchn_on=\nall_on=\n")
            post = POSTCONF.read_text()
            post = post.replace("source /usr/sbin/helper.sh", "")
            post = post.replace("/tmp/ss_dnsmasq.plan", str(plan))
            post = post.replace("/etc/dnsmasq.conf", str(conf))
            stubs = r'''
dbus(){
  case "$2" in
    ss_basic_mode) echo 5 ;;
    ss_dns_china) echo 4 ;;
  esac
}
nvram(){ :; }
logger(){ :; }
pc_replace(){ sed -i "s|$1|$2|g" "$3"; }
pc_insert(){ sed -i "/$1/a $2" "$3"; }
'''
            res = subprocess.run(["bash"], input=stubs + "\nset -- " + shlex.quote(str(conf)) + "\n" + post,
                                 capture_output=True, text=True, timeout=5)
            self.assertEqual(res.returncode, 0, res.stderr)
            text = conf.read_text()
            # Plan requested gfwlist (mode 1) + SmartDNS (13 -> 127.0.0.1#5335),
            # NOT live DBus mode 5 (foreign-first 7913).
            self.assertIn("server=127.0.0.1#5335", text)
            self.assertIn("local=/127.in-addr.arpa/", text)
            self.assertNotIn("server=127.0.0.1#7913", text)


class SSAndXrayChainTests(unittest.TestCase):
    def jq_wrapper(self):
        if shutil.which("qemu-arm") and ARM_JQ.is_file():
            return f'jq(){{ command qemu-arm {shlex.quote(str(ARM_JQ))} "$@"; }}\n'
        return ""

    def test_firmware_arm_jq_ss_and_ssr_json_encoding(self):
        with tempfile.TemporaryDirectory() as tmp:
            ss_out = Path(tmp) / "ss.json"
            ssr_out = Path(tmp) / "ssr.json"
            script = self.jq_wrapper() + f'. {shlex.quote(str(XRAY_CFG))}\n' + r'''
ss_basic_server="198.51.100.10"
ss_basic_port="8388"
ss_basic_password='p"w\\$1 `test`'
ss_basic_method="aes-256-gcm"
ss_basic_rss_protocol="auth_aes128_md5"
ss_basic_rss_protocol_param='id:"secret"'
ss_basic_rss_obfs="tls1.2_ticket_auth"
ss_basic_rss_obfs_param='host.example,"a"'
'''
            script += f'ss_libev_write_config {shlex.quote(str(ss_out))} 0 0.0.0.0 3333 || exit 1\n'
            script += f'ss_libev_write_config {shlex.quote(str(ssr_out))} 1 0.0.0.0 3333 || exit 2\n'
            script += f'ss_basic_port=99999; ss_libev_write_config {shlex.quote(str(ss_out))} 0 0.0.0.0 3333 && exit 3\n'
            script += 'exit 0\n'
            res = subprocess.run(["sh"], input=script, capture_output=True, text=True, timeout=15)
            self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
            ss_data = json.loads(ss_out.read_text())
            ssr_data = json.loads(ssr_out.read_text())
            self.assertEqual(ss_data["password"], 'p"w\\\\$1 `test`')
            self.assertEqual(ss_data["server_port"], 8388)
            self.assertEqual(ssr_data["protocol_param"], 'id:"secret"')
            self.assertEqual(ssr_data["obfs_param"], 'host.example,"a"')

    def test_start_ss_redir_rejects_v2ray_plugin_and_preserves_obfs_spaces(self):
        with tempfile.TemporaryDirectory() as tmp:
            cap = Path(tmp) / "argv"
            redir = function("start_ss_redir").replace("/var/run/shadowsocks.pid", shlex.quote(tmp + "/ss.pid"))
            base = FUNCTIONS + "\n" + MOCKS + "\n" + redir + r'''
start_haveged(){ :; }
ss_arg(){ :; }
ss_wait_core_ready(){ return 0; }
close_in_five(){ echo CLOSED; exit 90; }
ss-redir(){ printf '<%s>\n' "$@" > "$CAP"; }
'''
            # Retired v2ray-plugin (1) must abort before running ss-redir.
            res1 = subprocess.run(
                ["bash"],
                input=base + f'CAP={shlex.quote(str(cap))}\nCONFIG_FILE=/tmp/ss.json\nss_basic_type=0\nss_basic_ss_v2ray_plugin=1\nstart_ss_redir\n',
                capture_output=True, text=True, timeout=5,
            )
            self.assertEqual(res1.returncode, 90)
            self.assertIn("CLOSED", res1.stdout)
            self.assertFalse(cap.exists())

            # simple-obfs (2) with spaces in opts must remain a single quoted argument.
            res2 = subprocess.run(
                ["bash"],
                input=base + f'CAP={shlex.quote(str(cap))}\nCONFIG_FILE=/tmp/ss.json\nss_basic_type=0\nss_basic_ss_v2ray_plugin=2\nss_basic_ss_v2ray_plugin_opts="obfs=http;obfs-host=a b.example"\nmangle=""\nstart_ss_redir\n',
                capture_output=True, text=True, timeout=5,
            )
            self.assertEqual(res2.returncode, 0, res2.stderr)
            argv = cap.read_text().splitlines()
            self.assertIn("<--plugin-opts>", argv)
            self.assertIn("<obfs=http;obfs-host=a b.example>", argv)

    def test_bootstrap_ipv4_fallback_and_no_trailing_newline(self):
        script = f'. {shlex.quote(str(DNS_HELPER.with_name("ss_compat.sh")))}\n. {shlex.quote(str(DNS_HELPER))}\n' + r'''
nslookup(){ return 1; }
resolveip(){ printf '203.0.113.42'; }
ip=$(ss_dns_bootstrap_ipv4 proxy.example.com 114.114.114.114) || exit 1
printf 'IP=%s\n' "$ip"
resolveip(){ printf ''; return 0; }
if ss_dns_bootstrap_ipv4 proxy.example.com 114.114.114.114 >/dev/null; then exit 2; fi
'''
        res = subprocess.run(["sh"], input=script, capture_output=True, text=True, timeout=10)
        self.assertEqual(res.returncode, 0, res.stderr + res.stdout)
        self.assertEqual(res.stdout.strip(), "IP=203.0.113.42")

    def test_hy2_apply_updates_original_server_before_bootstrap_dns(self):
        with tempfile.TemporaryDirectory() as tmp:
            inert = set(CLEANUP + STARTUP) - {"hy2_prepare_current_profile", "resolv_server_ip"}
            helpers = "\n".join(f"{name}(){{ :; }}" for name in inert)
            resolved = Path(tmp) / "resolved"
            body = f'. {shlex.quote(str(HY2_HELPER))}\n' + helpers + r'''
ps(){ :; }; nvram(){ :; }
is_retired_haproxy_node(){ return 1; }
is_retired_xray_aggregate_node(){ return 1; }
close_in_five(){ echo CLOSED; exit 90; }
ss_dns_valid_ipv4(){ return 1; }
ss_dns_bootstrap_ipv4(){ printf '%s\n' "$1" > "$RESOLVED"; echo 198.51.100.77; }
get_server_resolver(){ echo 114.114.114.114; }
base64_decode(){ base64 -d; }
'''
            body = body.replace("/jffs/configs/dnsmasq.d/ss_server.conf", tmp + "/ss_server.conf")
            # Override resolv_server_ip paths to temp dir
            rfn = function("resolv_server_ip").replace("/jffs/configs/dnsmasq.d/ss_server.conf", tmp + "/ss_server.conf").replace("/tmp/ss_host.conf", tmp + "/ss_host.conf")
            enc_pw = base64.b64encode(b"secret").decode()
            enc_json = base64.b64encode(b'{"bandwidth":{"up":"100 mbps","down":"200 mbps"}}').decode()
            db = {
                "ssconf_basic_node": "2",
                "ssconf_basic_type_2": "4",
                "ssconf_basic_trojan_binary_2": "Hysteria2",
                "ssconf_basic_server_2": "real-hy2.example.com",
                "ssconf_basic_port_2": "443",
                "ssconf_basic_password_2": enc_pw,
                "ssconf_basic_trojan_sni_2": "real-hy2.example.com",
                "ssconf_basic_allowinsecure_2": "0",
                "ssconf_basic_hy2_json_2": enc_json,
                "ssconf_basic_hy2_cc_mode_2": "brutal",
                "ssconf_basic_hy2_fast_open_2": "1",
                "ssconf_basic_hy2_lazy_2": "1",
            }
            values = {
                "RESOLVED": str(resolved),
                "ss_basic_type": "4",
                "ss_basic_trojan_binary": "Hysteria2",
                "ssconf_basic_node": "2",
                "SS_CONFIG_SERVER_ORIGINAL": "stale-old-node.example.com",
                "ss_basic_server": "stale-old-node.example.com",
            }
            run_shell(rfn + "\n" + body + "\napply_ss\n", db=db, values=values)
            self.assertEqual(resolved.read_text().strip(), "real-hy2.example.com")

    def test_shadowsoks_out_exempts_white_list_before_router_redirect(self):
        _, log = run_shell("apply_nat_rules", values={
            "ss_basic_type": "3", "ss_basic_mode": "2", "ss_acl_default_mode": "2",
            "ss_acl_default_port": "all", "ss_basic_udp_sync": "0", "mangle": "",
            "ip_prefix_hex": "0xc0a80100/0xffffff00",
        })
        out_rules = [line for line in log.splitlines() if "-A SHADOWSOCKS_OUT " in line]
        white_idx = next(i for i, l in enumerate(out_rules) if "--match-set white_list dst -j RETURN" in l)
        router_idx = next(i for i, l in enumerate(out_rules) if "--match-set router dst -j REDIRECT" in l)
        self.assertLess(white_idx, router_idx)


class WebtestIsolationTests(unittest.TestCase):
    def test_overlapping_webtest_exits_cleanly_and_mid_test_edit_discards_stale_score(self):
        webtest_src = (ROOT / "shadowsocks/scripts/ss_webtest.sh").read_text()
        with tempfile.TemporaryDirectory() as tmp:
            lock = Path(tmp) / "webtest.lock"
            # A competing request may publish its own busy status, but cannot touch scores or cores.
            patched = webtest_src.replace("/tmp/ss-webtest.lock", str(lock))
            patched = patched.replace("/koolshare/scripts/ss_socket.sh", str(ROOT / "shadowsocks/scripts/ss_socket.sh"))
            patched = patched.replace("source /koolshare/scripts/base.sh", "")
            patched = patched.replace('"$(dirname "$0")/', '"' + str(ROOT / "shadowsocks/scripts") + "/")
            script_path = Path(tmp) / "ss_webtest.sh"
            script_path.write_text(patched)
            wrapper = f'''
exec 9>{shlex.quote(str(lock))}
flock -x 9 || exit 1
dbus(){{
    case "$1:$2" in
        get:ssconf_basic_test_request) echo 123-4 ;;
        set:ss_runtime_test_busy=123-4) echo BUSY ;;
        *) echo UNEXPECTED_DBUS >&2; return 99 ;;
    esac
}}
export -f dbus
bash {shlex.quote(str(script_path))}
'''
            res = subprocess.run(["bash", "-c", wrapper], capture_output=True, text=True, timeout=5)
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertEqual(res.stderr, "")
            self.assertEqual(res.stdout.strip(), "BUSY")

            # Mid-test node mutation must cause ss_webtest_publish to drop the stale score.
            pub_funcs = "\n".join(
                re.search(r"(?ms)^" + name + r"\(\)\s*\{.*?^\}", webtest_src)[0]
                for name in ("ss_webtest_node_record", "ss_webtest_publish")
            )
            pub_script = pub_funcs + r'''
echo_date(){ :; }
base64_encode(){ base64 | tr -d '\n'; }
dbus(){
  case "$1" in
    list) printf 'ssconf_basic_server_1=%s\nssconf_basic_port_1=443\n' "$LIVE_SERVER" ;;
    set) printf '%s\n' "$2" >> "$WRITES" ;;
  esac
}
nu=1
LIVE_SERVER=old.example.com
SS_WEBTEST_NODE_RECORD=$(dbus list ssconf_basic | ss_webtest_node_record)
LIVE_SERVER=edited.example.com
ss_webtest_publish "120 ms [S]"
'''
            writes = Path(tmp) / "writes"
            res2 = subprocess.run(["bash"], input=f"WRITES={shlex.quote(str(writes))}\n" + pub_script,
                                  capture_output=True, text=True, timeout=5)
            self.assertEqual(res2.returncode, 0, res2.stderr)
            self.assertFalse(writes.exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
