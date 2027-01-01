"""5.4.6 status publication regressions; isolated DBus, queries and process locks."""
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import tempfile
import time
import unittest

import test_exit_ip

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / "shadowsocks/scripts"
STATUS = (SCRIPTS / "ss_proc_status.sh").read_text()
UI = (ROOT / "shadowsocks/webs/Main_Ss_Content.asp").read_text()


class Status546Tests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name)
        self.seed()

    def seed(self):
        for key, value in {
            "ss_basic_enable": "1", "ss_runtime_config_revision": "rev1",
            "ss_runtime_exit_generation": "1-11", "ss_runtime_udp_token": "active-1",
            "ss_runtime_dns_query_state": "degraded", "ss_runtime_dns_query_source": "startup",
            "ss_runtime_dns_query_time": "01:00:00", "ss_runtime_dns_query_reason": "old",
        }.items():
            (self.folder / key).write_text(value)

    def common(self):
        return f'''
. {shlex.quote(str(SCRIPTS / "ss_compat.sh"))}
. {shlex.quote(str(SCRIPTS / "ss_dns.sh"))}
DBDIR={shlex.quote(str(self.folder))}
SS_LIFECYCLE_LOCK="$DBDIR/lock"
SS_DNS_RECHECK_STAMP="$DBDIR/stamp"
dbus(){{
  case "$1" in
    get) [ ! -f "$DBDIR/$2" ] || cat "$DBDIR/$2" ;;
    set) [ "${{2%%=*}}" != "${{FAIL_KEY:-}}" ] || return 1
      printf '%s' "${{2#*=}}" > "$DBDIR/${{2%%=*}}" ;;
    remove) rm -f "$DBDIR/$2" ;;
  esac
}}
echo_date(){{ :; }}
ss_dns_local_53_ready(){{ return 0; }}
ss_basic_enable=1
'''

    def run_shell(self, script, shell="sh", timeout=8):
        return subprocess.run([shell], input=self.common() + script, text=True,
                              capture_output=True, timeout=timeout)

    def test_cancelled_success_and_failure_never_claim_dns_normal(self):
        start = STATUS.index("\tlocal dns_recheck_status=")
        block = STATUS[start:STATUS.index('\techo "ss_runtime_config_revision', start)]
        for shell in ("bash", "dash"):
            if not shutil.which(shell):
                continue
            for rc in (0, 1):
                for change in ("ss_runtime_exit_generation=2-22", "ss_runtime_config_revision=rev2", "ss_basic_enable=0"):
                    with self.subTest(shell=shell, query_rc=rc, change=change):
                        self.seed()
                        script = f'''
sleep(){{ :; }}
nslookup(){{ :; }}
ss_dns_query_ipv4(){{ dbus set {change}; return {rc}; }}
show_dns(){{
{block}
}}
show_dns
'''
                        out = self.run_shell(script, shell)
                        self.assertEqual(out.returncode, 0, out.stderr)
                        self.assertIn("已取消（运行代次变化，未发布旧结果）", out.stdout)
                        self.assertNotIn("已执行（解析正常）", out.stdout)
                        self.assertIn("[degraded]", out.stdout)
                        self.assertIn("source=startup time=01:00:00", out.stdout)
                        self.assertEqual((self.folder / "ss_runtime_dns_query_reason").read_text(), "old")

    def test_dns_failure_reason_success_throttle_and_publish_failure_are_distinct(self):
        out = self.run_shell('''
sleep(){ :; }
ss_dns_query_ipv4(){ SS_DNS_QUERY_REASON=no_ipv4; return 1; }
ss_dns_recheck_runtime 0
printf 'FAILED=%s:%s\n' "$?" "$SS_DNS_VERIFY_REASON"
ss_dns_query_ipv4(){ return 0; }
ss_dns_recheck_runtime 0
printf 'SUCCESS=%s:%s\n' "$?" "$SS_DNS_VERIFY_REASON"
ss_dns_recheck_runtime 60
printf 'SKIPPED=%s:%s\n' "$?" "$SS_DNS_VERIFY_REASON"
FAIL_KEY=ss_runtime_dns_query_reason
ss_dns_recheck_runtime 0
printf 'PUBLISH=%s:%s\n' "$?" "$SS_DNS_VERIFY_REASON"
printf 'SNAP=%s\n' "$(cat "$DBDIR/ss_runtime_dns_snapshot")"
FAIL_KEY=ss_runtime_dns_snapshot
ss_dns_recheck_runtime 0
printf 'SNAPFAIL=%s:%s\n' "$?" "$SS_DNS_VERIFY_REASON"
flock(){ return 1; }
FAIL_KEY=
ss_dns_recheck_runtime 0
printf 'LOCK=%s:%s\n' "$?" "$SS_DNS_VERIFY_REASON"
''')
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertIn("FAILED=1:github.com:no_ipv4,www.wikipedia.org:no_ipv4", out.stdout)
        self.assertIn("SUCCESS=0:github.com:ipv4_ok", out.stdout)
        self.assertIn("SKIPPED=3:rate_limited", out.stdout)
        self.assertIn("PUBLISH=0:github.com:ipv4_ok", out.stdout)
        self.assertIn("SNAP=v=1 state=ready", out.stdout)
        self.assertIn("SNAPFAIL=4:publish_failed", out.stdout)
        self.assertIn("LOCK=4:publish_failed", out.stdout)

    def test_real_query_deadline_and_answer_outcomes_have_distinct_reasons(self):
        query = self.folder / "nslookup"
        query.write_text('''#!/bin/sh
case "$MODE" in
  timeout) exec sleep 10 ;;
  failed) exit 1 ;;
  empty) printf 'Name: example.org\nAddress 1: 2001:db8::1\n' ;;
  *) printf 'Name: example.org\nAddress 1: 203.0.113.7\n' ;;
esac
''')
        query.chmod(0o755)
        script = self.common() + '''
ss_dns_query_ipv4 example.org 127.0.0.1 1
printf 'RESULT=%s:%s\n' "$?" "$SS_DNS_QUERY_REASON"
'''
        for mode, expected in (("timeout", "1:timeout"), ("failed", "1:query_failed"),
                               ("empty", "1:no_ipv4"), ("ready", "0:ipv4_ok")):
            with self.subTest(mode=mode):
                out = subprocess.run(["sh"], input=script, text=True, capture_output=True, timeout=5,
                                     env={**os.environ, "MODE": mode, "PATH": str(self.folder) + ":" + os.environ["PATH"]})
                self.assertEqual(out.returncode, 0, out.stderr)
                self.assertIn("RESULT=" + expected, out.stdout)

    def test_stop_and_dns_publication_share_real_lock_in_both_orders(self):
        def wait_for(path):
            deadline = time.monotonic() + 4
            while not path.exists():
                self.assertLess(time.monotonic(), deadline, str(path))
                time.sleep(.01)

        for first in ("publish", "stop"):
            with self.subTest(first=first):
                self.seed()
                for name in ("entered", "waiting", "release"):
                    (self.folder / name).unlink(missing_ok=True)
                verifier = self.common() + '''
ss_dns_query_ipv4(){ : > "$DBDIR/waiting"; return 0; }
'''
                if first == "publish":
                    verifier += '''
date(){ : > "$DBDIR/entered"; while [ ! -f "$DBDIR/release" ]; do /bin/sleep .01; done; printf '12:00:00\n'; }
'''
                verifier += 'ss_dns_verify_runtime rev1 1-11 recheck\nprintf "RC=%s\\n" "$?"\n'
                stopper = self.common() + '''
exec 8>> "$SS_LIFECYCLE_LOCK"
flock -x 8
: > "$DBDIR/entered"
'''
                if first == "stop":
                    stopper += 'while [ ! -f "$DBDIR/release" ]; do /bin/sleep .01; done\n'
                stopper += '''
dbus set ss_basic_enable=0
dbus remove ss_runtime_exit_generation
dbus set ss_runtime_dns_query_state=off
'''
                a = subprocess.Popen(["sh"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
                a.stdin.write(verifier if first == "publish" else stopper)
                a.stdin.close()
                a.stdin = None
                wait_for(self.folder / "entered")
                b = subprocess.Popen(["sh"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
                b.stdin.write(stopper if first == "publish" else verifier)
                b.stdin.close()
                b.stdin = None
                if first == "stop":
                    wait_for(self.folder / "waiting")
                time.sleep(.1)
                self.assertIsNone(b.poll())
                (self.folder / "release").touch()
                outputs = [p.communicate(timeout=5) for p in (a, b)]
                self.assertEqual([a.returncode, b.returncode], [0, 0], outputs)
                self.assertEqual((self.folder / "ss_runtime_dns_query_state").read_text(), "off")
                self.assertFalse((self.folder / "ss_runtime_exit_generation").exists())
                self.assertIn("RC=0" if first == "publish" else "RC=2", outputs[0 if first == "publish" else 1][0])

    def exit_fixture(self):
        fixture = test_exit_ip.ExitIpTests()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        return fixture

    def render_exit(self, snapshot):
        def function(name):
            return re.search(r"(?ms)^function " + name + r"\([^\n]*\).*?^\}", UI)[0]
        program = '''
const nodes = {};
function E(id){ return nodes[id] || (nodes[id]={innerHTML:'',title:'',className:'',attrs:{},getAttribute(k){return this.attrs[k];},setAttribute(k,v){this.attrs[k]=v;},removeAttribute(k){delete this.attrs[k];}}); }
function tableText(v){return String(v);}
var observedExitGeneration='',previousExitGeneration='',exitWaitingSince=Date.now(),exitPending=false;
var p2aState={fgFailed:false,fgPending:false,fgReady:false};
function update_p2a_connectors(){}
function update_status_banner(){}
'''
        program += "\n".join(function(n) for n in ("parseRuntimeMeta", "isValidHy2IPv4", "exitReasonLabel", "showExitAddresses"))
        program += "\nshowExitAddresses(" + json.dumps(snapshot) + ");\nconsole.log(JSON.stringify(nodes.ss_exit_foreign));"
        node = os.environ.get("NODE_BIN") or shutil.which("node") or shutil.which("node.exe")
        self.assertIsNotNone(node, "Node is required for the production UI reader test; set NODE_BIN if needed")
        out = subprocess.run([node, "-e", program], text=True, capture_output=True, timeout=5)
        self.assertEqual(out.returncode, 0, out.stderr)
        return json.loads(out.stdout)

    def test_exit_readers_use_one_snapshot_during_legacy_publication_window(self):
        fixture = self.exit_fixture()
        fixture.finish(fixture.launch())
        old = (fixture.folder / "snapshot").read_text()
        dbus = fixture.folder / "dbus"
        dbus.write_text(dbus.read_text().replace('set:ss_runtime_exit_snapshot=*) printf', '''set:ss_runtime_exit_snapshot=*)
: > "$DATA/barrier"
while [ ! -f "$DATA/release" ]; do sleep .01; done
printf'''))
        process = fixture.launch("mismatch")
        deadline = time.monotonic() + 4
        while not (fixture.folder / "barrier").exists():
            self.assertLess(time.monotonic(), deadline)
            time.sleep(.01)
        try:
            self.assertIn("dual:ip_mismatch", fixture.meta()[-1])
            self.assertEqual((fixture.folder / "snapshot").read_text(), old)
            state = {"ss_runtime_exit_generation": "1-11", "ss_runtime_exit_snapshot": old,
                     "ss_runtime_exit_report": fixture.report()[-1], "ss_runtime_exit_meta": fixture.meta()[-1]}
            rendered = self.render_exit(state)
            self.assertEqual(rendered["attrs"]["data-state"], "ready")
            self.assertIn("1.2.3.4", rendered["innerHTML"])
            self.assertNotIn("不一致", rendered["title"])
        finally:
            (fixture.folder / "release").touch()
            fixture.finish(process)
        new = (fixture.folder / "snapshot").read_text()
        self.assertIn("fg_ip=-", new)
        self.assertIn("fg=dual:ip_mismatch", new)
        state["ss_runtime_exit_snapshot"] = new
        rendered = self.render_exit(state)  # Deliberately retain stale legacy fields.
        self.assertEqual(rendered["attrs"]["data-state"], "error")
        self.assertNotIn("1.2.3.4", rendered["innerHTML"])
        start = STATUS.index("\tlocal exit_gen exit_snapshot")
        block = STATUS[start:STATUS.index('\tif [ -r /tmp/ss_exit_socks.owner', start)]
        out = subprocess.run(["sh"], input='dbus(){ "' + str(dbus) + '" "$@"; }\nshow(){\n' + block + '\n}\nshow\n',
                             env=fixture.env, text=True, capture_output=True, timeout=5)
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertIn("ss_runtime_exit_report     = [1-11 8.8.8.8 -]", out.stdout)
        self.assertIn("fg=dual:ip_mismatch", out.stdout)

    def test_exit_snapshot_write_failure_invalidates_old_confirmed_address(self):
        fixture = self.exit_fixture()
        fixture.finish(fixture.launch())
        dbus = fixture.folder / "dbus"
        dbus.write_text(dbus.read_text().replace('set:ss_runtime_exit_snapshot=*) printf', 'set:ss_runtime_exit_snapshot=*) exit 1; printf'))
        process = fixture.launch("mismatch")
        process.communicate(timeout=8)
        self.assertEqual(process.returncode, 1)
        self.assertFalse((fixture.folder / "snapshot").exists())
        self.assertEqual(fixture.report()[-1], "1-11 8.8.8.8 -")

    def test_exit_legacy_mirrors_cannot_reset_authoritative_failure_streak(self):
        fixture = self.exit_fixture()
        fixture.finish(fixture.launch())
        for failure in (1, 2, 3):
            # An old reader/writer may leave mirrors behind; modern cache accounting uses snapshot only.
            (fixture.folder / "metas").write_text("gen=1-11 fg=dual:ok fg_fail=0\n")
            (fixture.folder / "reports").write_text("1-11 8.8.8.8 9.9.9.9\n")
            fixture.finish(fixture.launch("ca-error"))
            snapshot = (fixture.folder / "snapshot").read_text()
            self.assertIn(f"fg_fail={failure}", snapshot)
            self.assertIn("fg_ip=" + ("1.2.3.4" if failure < 3 else "-"), snapshot)

    def test_ui_legacy_fallback_never_attaches_separate_metadata(self):
        legacy = {"ss_runtime_exit_generation": "1-11", "ss_runtime_exit_report": "1-11 8.8.8.8 1.2.3.4",
                  "ss_runtime_exit_meta": "gen=1-11 time=99:99:99 fg=dual:ip_mismatch"}
        rendered = self.render_exit(legacy)
        self.assertEqual(rendered["attrs"]["data-state"], "ready")
        self.assertNotIn("99:99:99", rendered["title"])
        legacy["ss_runtime_exit_snapshot"] = "v=unsupported gen=1-11 cn_ip=8.8.8.8 fg_ip=1.2.3.4"
        rendered = self.render_exit(legacy)
        self.assertNotEqual(rendered["attrs"]["data-state"], "ready")
        self.assertNotIn("1.2.3.4", rendered["innerHTML"])


if __name__ == "__main__":
    unittest.main()
