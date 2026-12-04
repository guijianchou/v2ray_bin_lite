"""Run the router-side worker with file-backed DBus and mocked HTTPS endpoints."""
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import time
import unittest


SCRIPTS = Path(__file__).resolve().parents[1] / "shadowsocks/scripts"


class ExitIpTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name)
        self.worker = self.folder / "ss_exit_ip.sh"
        src = (SCRIPTS / self.worker.name).read_text()
        self.worker.write_text(src.replace("/var/lock/", tmp.name + "/").replace("/tmp/ss-exit-ip", tmp.name + "/scratch"))
        for name in ("ss_compat.sh", "ss_dns.sh"):
            shutil.copyfile(SCRIPTS / name, self.folder / name)
        (self.folder / "ss_egress_socks.sh").write_text("""
ss_egress_open_socks(){ SS_EGRESS_SOCKS_PORT=23456; [ "$MODE" != no-socks ]; }
ss_egress_socks_alive(){ [ "$MODE" != wrong-owner ]; }
ss_egress_close_socks(){ :; }
""")
        self.generation = self.folder / "generation"
        self.generation.write_text("1-11")
        self.env = {**os.environ, "PATH": tmp.name + ":" + os.environ["PATH"], "DATA": tmp.name,
                    "NO_PROXY": "*", "HTTPS_PROXY": "http://unused.invalid:1",
                    "SS_EXIT_RETRY_DELAY": "0"}
        for name, body in {
            "dbus": """#!/bin/sh
case "$1:$2" in
get:ss_runtime_exit_generation) cat "$DATA/generation";;
get:ss_runtime_exit_report) tail -n 1 "$DATA/reports" 2>/dev/null || :;;
get:ss_runtime_exit_meta) tail -n 1 "$DATA/metas" 2>/dev/null || :;;
get:ss_runtime_exit_snapshot) cat "$DATA/snapshot" 2>/dev/null || :;;
set:ss_runtime_exit_report=*) echo "${2#*=}" >> "$DATA/reports";;
set:ss_runtime_exit_meta=*) echo "${2#*=}" >> "$DATA/metas";;
set:ss_runtime_exit_snapshot=*) printf '%s' "${2#*=}" > "$DATA/snapshot";;
remove:ss_runtime_exit_snapshot) rm -f "$DATA/snapshot";;
*) exit 1;;
esac
""",
            "curl": """#!/usr/bin/env python3
import json, pathlib, os, sys, time
p=pathlib.Path(os.environ['DATA'])
args=sys.argv[1:]
with (p/'calls').open('a') as stream: stream.write(json.dumps(args)+'\\n')
url=args[-1]
mode=os.environ.get('MODE','')
if 'bilibili' in url: body='{"data":{"addr":"8.8.8.8"}}' if not mode.startswith('fallback') else '{}'
elif 'pconline' in url: body='{"ip":"114.114.114.114"}'
else:
    if mode=='unreachable': sys.exit(7)
    if mode=='ca-error' and '1.1.1.1' in url: sys.exit(60)
    if mode=='local-dns-fail' and 'www.' in url and '--socks5' in args: sys.exit(6)
    ip='1.2.3.4'
    if 'www.' in url and mode=='mismatch': ip='2.3.4.5'
    if mode=='v6': ip='2001:db8::1'
    loc='US' if 'www.' not in url or mode!='loc' else 'CA'
    body='ip='+ip+'\\r\\nloc='+loc+'\\r\\n'
if mode=='delay':
    (p/'started').touch()
    time.sleep(.20)
pathlib.Path(args[args.index('-o')+1]).write_text(body)
print('200' if mode!='http-error' else '503',end='')
""",
        }.items():
            script = self.folder / name
            script.write_text(body)
            script.chmod(0o755)

    def launch(self, mode="", args=()):
        return subprocess.Popen(["sh", str(self.worker), *args], env={**self.env, "MODE": mode},
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)

    def finish(self, process):
        _, error = process.communicate(timeout=8)
        self.assertEqual(process.returncode, 0, error)

    def report(self):
        return (self.folder / "reports").read_text().splitlines()

    def test_routes_tls_deadlines_and_chinese_fallback(self):
        self.finish(self.launch("fallback"))
        self.assertEqual(self.report(), ["1-11 114.114.114.114 1.2.3.4"])
        calls = [json.loads(line) for line in (self.folder / "calls").read_text().splitlines()]
        self.assertEqual(len(calls), 4)
        for args in calls:
            self.assertEqual(args[0], "-q")
            self.assertIn("-4", args)
            self.assertIn("--max-time", args)
            self.assertIn("--connect-timeout", args)
            self.assertNotIn("-k", args)
            self.assertNotIn("--insecure", args)
            self.assertEqual(args[args.index("--proto")+1], "=https")
            if "/cdn-cgi/trace" in args[-1]:
                self.assertEqual(args[args.index("--noproxy")+1], "")
                self.assertEqual(args[args.index("--socks5")+1], "127.0.0.1:23456")
            else:
                self.assertEqual(args[args.index("--noproxy")+1], "*")
                self.assertNotIn("--socks5", args)

    def test_proxy_failures_and_mismatches_are_unavailable(self):
        for mode in ("unreachable", "mismatch", "loc", "v6", "http-error", "no-socks", "wrong-owner"):
            with self.subTest(mode=mode):
                self.finish(self.launch(mode))
                domestic = "-" if mode == "http-error" else "8.8.8.8"
                self.assertEqual(self.report()[-1], f"1-11 {domestic} -")

    def test_same_exit_addresses_do_not_rewrite_persistent_state(self):
        self.finish(self.launch())
        self.finish(self.launch())
        self.assertEqual(self.report(), ["1-11 8.8.8.8 1.2.3.4"])

    def test_old_worker_follows_new_generation_without_publishing_stale_rows(self):
        worker = self.launch("delay")
        for _ in range(100):
            if (self.folder / "started").exists(): break
            time.sleep(.02)
        self.assertTrue((self.folder / "started").exists())
        self.finish(self.launch("delay", ["1-11"]))
        self.generation.write_text("2-22")
        self.finish(self.launch("", ["2-22"]))
        self.finish(worker)
        self.assertEqual(self.report(), ["2-22 8.8.8.8 1.2.3.4"])
        self.assertEqual(len((self.folder / "calls").read_text().splitlines()), 6)
        self.finish(self.launch("", ["1-11"]))
        self.assertEqual(len(self.report()), 1)
        self.assertFalse(list(self.folder.glob("scratch.*")))

    def test_stopped_or_invalid_generation_makes_no_requests(self):
        for generation in ("", "1", "1-2-3", "../tmp", "1-"):
            self.generation.write_text(generation)
            self.finish(self.launch())
        self.assertFalse((self.folder / "calls").exists())

    def test_shared_listener_owner_checked_on_real_procfs(self):
        for name in ("ss_egress_socks.sh", "ss_socket.sh"):
            shutil.copyfile(SCRIPTS / name, self.folder / name)
        pid = os.getpid()
        start = Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[19]
        owner = self.folder / "owner"
        self.env["SS_EXIT_OWNER_FILE"] = str(owner)
        with socket.socket() as listener:
            listener.bind(("127.0.0.1", 0))
            listener.listen()
            port = listener.getsockname()[1]
            for identity, expected in ((start, "1.2.3.4"), ("old", "-")):
                owner.write_text(f"1-11 {pid} {start} shared {pid} {identity} {port}\n0\n\n")
                self.finish(self.launch())
                self.assertEqual(self.report()[-1], f"1-11 8.8.8.8 {expected}")

    def meta(self):
        return (self.folder / "metas").read_text().splitlines()

    def test_prefers_ss_curl_and_uses_fallback_ca_bundle_without_insecure(self):
        ca = self.folder / "ca-bundle.crt"
        ca.write_text("dummy-ca\n")
        self.env["SS_CA_BUNDLE"] = str(ca)
        self.finish(self.launch())
        calls = [json.loads(line) for line in (self.folder / "calls").read_text().splitlines()]
        self.assertTrue(all("--cacert" in c and str(ca) in c and "-k" not in c for c in calls))
        # When ss-curl is present and working on PATH, prefer it over legacy curl.
        ss_curl = self.folder / "ss-curl"
        ss_curl.write_text(f"""#!/bin/sh
if [ "$1" = "--version" ]; then echo "curl 8.10.1"; exit 0; fi
exec {self.folder / "curl"} "$@"
""")
        ss_curl.chmod(0o755)
        self.env.pop("SS_CA_BUNDLE")
        self.finish(self.launch())
        self.assertIn("tool=ss-curl", self.meta()[-1])

    def test_socks5_hostname_fallback_on_local_dns_failure(self):
        self.finish(self.launch("local-dns-fail"))
        self.assertEqual(self.report()[-1], "1-11 8.8.8.8 1.2.3.4")
        calls = [json.loads(line) for line in (self.folder / "calls").read_text().splitlines()]
        cf_calls = [c for c in calls if "www.cloudflare.com" in c[-1]]
        self.assertEqual(len(cf_calls), 2)
        self.assertIn("--socks5", cf_calls[0])
        self.assertIn("--socks5-hostname", cf_calls[1])

    def test_same_generation_failure_streak_buffers_twice_and_never_crosses_generation(self):
        self.finish(self.launch())
        self.assertEqual(self.report()[-1], "1-11 8.8.8.8 1.2.3.4")
        # 1st and 2nd transient failures keep confirmed IPv4 on same generation.
        self.finish(self.launch("ca-error"))
        self.assertEqual(self.report()[-1], "1-11 8.8.8.8 1.2.3.4")
        self.assertIn("fg=cached(1.1.1.1:curl_60_ca)", self.meta()[-1])
        self.assertIn("fg_fail=1", self.meta()[-1])
        self.finish(self.launch("ca-error"))
        self.assertEqual(self.report()[-1], "1-11 8.8.8.8 1.2.3.4")
        self.assertIn("fg_fail=2", self.meta()[-1])
        # 3rd consecutive failure clears to unavailable '-'.
        self.finish(self.launch("ca-error"))
        self.assertEqual(self.report()[-1], "1-11 8.8.8.8 -")
        self.assertIn("fg=1.1.1.1:curl_60_ca", self.meta()[-1])
        self.assertIn("fg_fail=3", self.meta()[-1])
        # Re-confirm, then verify mismatch clears immediately (hard verdict).
        self.finish(self.launch())
        self.assertEqual(self.report()[-1], "1-11 8.8.8.8 1.2.3.4")
        self.finish(self.launch("mismatch"))
        self.assertEqual(self.report()[-1], "1-11 8.8.8.8 -")
        # Re-confirm on 1-11, then bump to new generation 2-22: failure must NOT inherit 1.2.3.4.
        self.finish(self.launch())
        self.generation.write_text("2-22")
        self.finish(self.launch("unreachable"))
        self.assertEqual(self.report()[-1], "2-22 8.8.8.8 -")

    def test_r5_meta_write_failure_fails_closed_instead_of_infinite_cache(self):
        self.finish(self.launch())
        self.assertEqual(self.report()[-1], "1-11 8.8.8.8 1.2.3.4")
        # Make only ss_runtime_exit_meta dbus set fail: worker must fail closed (clear IP to '-') and return non-zero.
        (self.folder / "dbus").write_text("""#!/bin/sh
case "$1:$2" in
get:ss_runtime_exit_generation) cat "$DATA/generation";;
get:ss_runtime_exit_report) tail -n 1 "$DATA/reports" 2>/dev/null || :;;
get:ss_runtime_exit_meta) tail -n 1 "$DATA/metas" 2>/dev/null || :;;
get:ss_runtime_exit_snapshot) cat "$DATA/snapshot" 2>/dev/null || :;;
set:ss_runtime_exit_report=*) echo "${2#*=}" >> "$DATA/reports";;
set:ss_runtime_exit_meta=*) exit 1;;
set:ss_runtime_exit_snapshot=*) printf '%s' "${2#*=}" > "$DATA/snapshot";;
remove:ss_runtime_exit_snapshot) rm -f "$DATA/snapshot";;
*) exit 1;;
esac
""")
        (self.folder / "dbus").chmod(0o755)
        proc = self.launch("ca-error")
        _, _ = proc.communicate(timeout=8)
        self.assertNotEqual(proc.returncode, 0)
        self.assertEqual(self.report()[-1], "1-11 8.8.8.8 -")


if __name__ == "__main__":
    unittest.main()
