"""Linux/WSL readiness regressions using temporary processes and loopback sockets.

Exercise the production /proc checks and startup/action functions. Router actions
are stubbed; production PID/config/bin paths are remapped into a temporary folder.
No router, host firewall, system PID file or external network is touched.
"""
from contextlib import contextmanager
import json
import os
from pathlib import Path
import shlex
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
import unittest

from test_retired_features import CLEANUP, STARTUP, function
from test_routing import FUNCTIONS, MOCKS, ROOT, SOURCE


HELPER = ROOT / "shadowsocks/scripts/ss_socket.sh"
CHILD = r'''
import json, os, socket, sys, time
family = socket.AF_INET6 if sys.argv[1] == "6" else socket.AF_INET
host = "::1" if family == socket.AF_INET6 else "127.0.0.1"
sockets = []
ports = {}
for protocol, kind in (("tcp", socket.SOCK_STREAM), ("udp", socket.SOCK_DGRAM)):
    if protocol not in sys.argv[2]:
        continue
    sock = socket.socket(family, kind)
    sock.bind((host, 0))
    if protocol == "tcp":
        sock.listen()
    sockets.append(sock)
    ports[protocol] = sock.getsockname()[1]
print(json.dumps({"pid": os.getpid(), **ports}), flush=True)
time.sleep(float(sys.argv[3]))
'''


@contextmanager
def child(protocols="tcp,udp", lifetime=30, ipv6=False):
    process = subprocess.Popen(
        [sys.executable, "-c", CHILD, "6" if ipv6 else "4", protocols, str(lifetime)],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
    )
    try:
        line = process.stdout.readline()
        if not line:
            raise AssertionError(process.stderr.read())
        yield process, json.loads(line)
    finally:
        if process.poll() is None:
            process.terminate()
        process.communicate(timeout=5)


def check_ready(process, tcp="", udp="", setup="", shell="sh"):
    script = f'. {shlex.quote(str(HELPER))}\n' + setup + '\nss_wait_core_ready "$1" "$2" "$3"\n'
    result = subprocess.run([shell, "-c", script, "test", str(process), str(tcp), str(udp)],
                            capture_output=True, text=True, timeout=13)
    if result.stderr:
        raise AssertionError(result.stderr)
    return result.returncode


class ProcessReadinessTests(unittest.TestCase):
    def test_exit_probe_reuses_only_the_current_generations_socks_process(self):
        scripts = ROOT / "shadowsocks/scripts"
        with child() as (_, core), child() as (_, socks), tempfile.TemporaryDirectory() as tmp:
            owner = Path(tmp, "owner")
            setup = f'scripts={shlex.quote(str(scripts))}; . "$scripts/ss_egress_socks.sh"\n'
            setup += f'SS_EXIT_OWNER_FILE={shlex.quote(str(owner))}\ngeneration=1-2\n'
            setup += f'core=$(ss_process_start_time {core["pid"]}); helper=$(ss_process_start_time {socks["pid"]})\n'
            for candidate, port, gen, expected in [
                (socks, socks["tcp"], "1-2", 0), (core, socks["tcp"], "1-2", 1),
                (socks, socks["tcp"], "1-3", 1),
            ]:
                identity = "$helper" if candidate is socks else "$core"
                body = f'printf "%s\\n" "{gen} {core["pid"]} $core shared {candidate["pid"]} {identity} {port}" 0 "" > "$SS_EXIT_OWNER_FILE"\n'
                result = subprocess.run(["sh"], input=setup + body + 'ss_egress_open_socks .', text=True, timeout=4)
                self.assertEqual(result.returncode, expected)

    def test_optional_dns7_and_naive_socks_are_loopback_and_keep_original_config(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            cfg = root / 'base.json'
            capture = root / 'applied.json'
            for binary in ('xray', 'naive'):
                file = root / binary
                file.write_text('#!/bin/sh\nf=${2#-config=}\n[ -n "$f" ] || f=$1\ncp "$f" "$CAPTURE"\n')
                file.chmod(0o755)
            common = function('ss_start_optional_socks') + r'''
ss_tcp_listening(){ [ "$1" = 23456 ]; }
ss_private_dir(){ mktemp -d; }
ss_process_start_time(){ :; }
ss_wait_core_ready(){
    printf '%s|%s\n' "$2" "$3" > "$CAPTURE.ports"
    wait "$1"; return "$WAIT_RC"
}
echo_date(){ :; }
'''
            arm_jq = ROOT / 'shadowsocks/bin/jq'
            if shutil.which('qemu-arm'):
                common += f'jq(){{ qemu-arm {shlex.quote(str(arm_jq))} "$@"; }}\n'
            for binary, original in [('xray', {'inbounds':[{'tag':'in-dns','port':7913},{'tag':'in-redir','port':3333}], 'outbounds':[{'tag':'current'}]}),
                                     ('naive', {'listen':'redir://0.0.0.0:3333','proxy':'https://example.com'})]:
                cfg.write_text(json.dumps(original))
                for wait_rc in (0, 1):
                    result = subprocess.run(['sh', '-c', common + '\nss_start_optional_socks "$1" "$2"', 'test', binary, str(cfg)], text=True,
                        env={**os.environ,'PATH':tmp+':'+os.environ['PATH'],'CAPTURE':str(capture),'DNSF_PORT':'7913','mangle':'1','ss_foreign_dns':'7','WAIT_RC':str(wait_rc)},
                        capture_output=True, timeout=10)
                    self.assertEqual(result.returncode, wait_rc, result.stderr)
                    self.assertEqual(json.loads(cfg.read_text()), original)
                    applied = json.loads(capture.read_text())
                    tcp, udp = Path(str(capture)+'.ports').read_text().strip().split('|')
                    ports = list(map(int, tcp.split()))
                    self.assertEqual(ports[0], 3333)
                    self.assertNotEqual(ports[1], 23456)
                    if binary == 'xray':
                        self.assertEqual(applied['inbounds'][:-1], original['inbounds'])
                        self.assertEqual(applied['outbounds'], original['outbounds'])
                        self.assertEqual(applied['inbounds'][-1]['listen'], '127.0.0.1')
                        self.assertEqual(applied['inbounds'][-1]['port'], ports[1])
                        self.assertCountEqual(udp.split(), ['3333','7913'])
                    else:
                        self.assertEqual(applied['listen'], [original['listen'],f'socks://127.0.0.1:{ports[1]}'])
                        self.assertEqual(applied['proxy'], original['proxy'])

    def test_temporary_libev_socks_uses_active_config_loopback_and_reaps_its_child(self):
        scripts = ROOT / 'shadowsocks/scripts'
        with child() as (_, core), tempfile.TemporaryDirectory() as name:
            root = Path(name)
            active = root / 'active.json'
            active.write_text(json.dumps({'server':'198.51.100.55', 'local_address':'0.0.0.0','local_port':3333}))
            helper = (scripts / 'ss_egress_socks.sh').read_text().replace('/koolshare/ss/ss.json', str(active))
            fake = '''#!/usr/bin/env python3
import json, os, pathlib, socket, sys, time
p=pathlib.Path(os.environ["DATA"])
cfg=json.loads(pathlib.Path(sys.argv[2]).read_text())
(p/"argv").write_text(json.dumps(sys.argv[3:]))
s=socket.socket(); s.bind((cfg["local_address"],cfg["local_port"])); s.listen(); time.sleep(12)
'''
            for binary in ('ss-local','rss-local'):
                (root/binary).write_text(fake)
                (root/binary).chmod(0o755)
            for mode in ('ss', 'ssr'):
                command = f'scripts={shlex.quote(str(scripts))}\n'+helper+f'''
SS_EXIT_OWNER_FILE="$DATA/owner"
generation=1-1
core_time=$(ss_process_start_time {core["pid"]})
printf '%s\\n' "1-1 {core["pid"]} $core_time {mode} 0 0 0" 2 "obfs=http;obfs-host=example.com" > "$SS_EXIT_OWNER_FILE"
ss_egress_open_socks "$DATA" || exit 1
pid=$SS_EGRESS_CHILD
ss_egress_socks_alive || exit 2
ss_egress_close_socks
[ ! -d "/proc/$pid" ]
'''
                result = subprocess.run(['sh'], input=command, text=True, capture_output=True, timeout=10,
                    env={**os.environ, 'PATH':name+':'+os.environ['PATH'], 'DATA':name})
                self.assertEqual(result.returncode,0,result.stderr)
                args=json.loads((root/'argv').read_text())
                self.assertEqual(args, ['--plugin','obfs-local','--plugin-opts','obfs=http;obfs-host=example.com'] if mode=='ss' else [])
                config=json.loads((root/'socks.json').read_text())
                self.assertEqual(config['local_address'],'127.0.0.1')
                self.assertEqual(config['server'],'198.51.100.55')
                self.assertGreaterEqual(config['local_port'],40000)

    def test_own_tcp_and_udp_require_two_stable_samples(self):
        with child() as (_, info):
            started = time.monotonic()
            self.assertEqual(check_ready(info["pid"], info["tcp"], info["udp"]), 0)
            self.assertGreaterEqual(time.monotonic() - started, .9)

    def test_ipv6_owned_listeners(self):
        try:
            with socket.socket(socket.AF_INET6) as probe:
                probe.bind(("::1", 0))
        except OSError:
            self.skipTest("IPv6 unavailable")
        with child(ipv6=True) as (_, info):
            self.assertEqual(check_ready(info["pid"], info["tcp"], info["udp"]), 0)

    def test_process_with_sockets_that_exits_during_stability_window_fails(self):
        with child(lifetime=.2) as (_, info):
            self.assertEqual(check_ready(info["pid"], info["tcp"], info["udp"]), 1)

    def test_other_process_listener_and_missing_udp_are_rejected(self):
        fast = 'sleep(){ command sleep .03; }'
        with child() as (_, owner), child(protocols="tcp") as (_, candidate):
            self.assertEqual(check_ready(candidate["pid"], owner["tcp"], "", fast), 1)
            self.assertEqual(check_ready(candidate["pid"], candidate["tcp"], owner["udp"], fast), 1)

    def test_live_process_without_sockets_times_out_after_ten_samples(self):
        with child(protocols="") as (_, info), tempfile.TemporaryDirectory() as temporary:
            samples = Path(temporary) / "waits"
            setup = f'sleep(){{ echo wait >> {shlex.quote(str(samples))}; command sleep .01; }}'
            self.assertEqual(check_ready(info["pid"], 60001, "", setup), 1)
            self.assertEqual(len(samples.read_text().splitlines()), 9)

    def test_empty_stale_and_replaced_pidfiles_are_rejected(self):
        with child() as (_, first), child() as (_, second), tempfile.TemporaryDirectory() as temporary:
            pidfile = Path(temporary) / "core.pid"
            for content in ("", "999999999", "0", "invalid"):
                with self.subTest(content=content):
                    pidfile.write_text(content)
                    self.assertEqual(check_ready(pidfile, first["tcp"], first["udp"], 'sleep(){ :; }'), 1)
            pidfile.write_text(str(first["pid"]))
            setup = f'sleep(){{ printf "%s" {second["pid"]} > {shlex.quote(str(pidfile))}; }}'
            self.assertEqual(check_ready(pidfile, first["tcp"], first["udp"], setup), 1)

    def test_delayed_pidfile_creation_and_valid_daemon_succeed(self):
        with child() as (_, info), tempfile.TemporaryDirectory() as temporary:
            pidfile = Path(temporary) / "core.pid"
            setup = f'sleep(){{ printf "%s" {info["pid"]} > {shlex.quote(str(pidfile))}; }}'
            self.assertEqual(check_ready(pidfile, info["tcp"], info["udp"], setup), 0)

    def test_changed_process_identity_is_rejected_after_socket_read(self):
        with child() as (_, info), tempfile.TemporaryDirectory() as temporary:
            counter = Path(temporary) / "identity"
            # Deterministically simulate PID reuse during the /proc inspection.
            setup = f'''
ss_process_start_time(){{
  if [ -e {shlex.quote(str(counter))} ]; then echo 200; else touch {shlex.quote(str(counter))}; echo 100; fi
}}
'''
            self.assertEqual(check_ready(info["pid"], info["tcp"], info["udp"], setup), 1)


class ActualXrayReadinessTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which("qemu-arm"), "qemu-arm unavailable")
    def test_packaged_arm_xray_owns_real_tcp_and_udp_listeners(self):
        with tempfile.TemporaryDirectory() as temporary, socket.socket() as reserved:
            reserved.bind(("127.0.0.1", 0))
            port = reserved.getsockname()[1]
            config = {
                "log": {"loglevel": "warning"},
                "inbounds": [{"listen": "127.0.0.1", "port": port, "protocol": "dokodemo-door",
                              "settings": {"network": "tcp,udp", "address": "127.0.0.1", "port": 9}}],
                "outbounds": [{"protocol": "freedom"}],
            }
            path = Path(temporary) / "xray.json"
            path.write_text(json.dumps(config))
            reserved.close()
            process = subprocess.Popen(["qemu-arm", str(ROOT / "shadowsocks/bin/xray"), "run", "-config=" + str(path)],
                                       stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            try:
                self.assertEqual(check_ready(process.pid, port, port), 0)
            finally:
                if process.poll() is None:
                    process.terminate()
                stdout, stderr = process.communicate(timeout=5)
                self.assertNotIn("Failed to start", stdout + stderr)


CORE = r'''
import json, os, socket, subprocess, sys, time
mode = os.environ["CORE_MODE"]
config = json.loads(os.environ["CORE_PORTS"])
pidfile = None
if "-f" in sys.argv:
    pidfile = sys.argv[sys.argv.index("-f") + 1]
    # Match ss-redir's daemon startup returning before listener readiness.
    subprocess.Popen([sys.executable, __file__, "--daemon", pidfile],
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    sys.exit(0)
if "--daemon" in sys.argv:
    pidfile = sys.argv[-1]
if pidfile:
    with open(pidfile, "w") as stream:
        stream.write(str(os.getpid()))
with open(os.environ["CORE_PIDS"], "a") as stream:
    stream.write(str(os.getpid()) + "\n")
sockets = []
if mode != "no-listener":
    for protocol, ports in config.items():
        for port in ports:
            sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM if protocol == "tcp" else socket.SOCK_DGRAM)
            sock.bind(("127.0.0.1", port))
            if protocol == "tcp":
                sock.listen()
            sockets.append(sock)
time.sleep(.2 if mode == "short-lived" else 30)
sys.exit(1)
'''


class StartupFlowReadinessTests(unittest.TestCase):
    cases = (
        ("SS", "0", "", "", ""), ("SSR", "1", "", "", ""),
        ("Xray", "3", "", "", ""), ("Xray-DNS", "3", "", "", "7"),
        ("SS2022", "3", "", "Y", ""), ("SS2022-DNS", "3", "", "Y", "7"),
        ("Trojan", "4", "Trojan", "", ""),
        ("Trojan-Go", "4", "Trojan-Go", "", ""),
        ("Hysteria2", "4", "Hysteria2", "", ""),
        ("AnyTLS", "4", "AnyTLS", "", ""), ("Naive", "5", "", "", ""),
    )

    def run_start(self, case, mode="ready", action="restart", udp=True, missing_udp=False):
        name, node_type, protocol, ss2022, dns = case
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            # Reserve three distinct ephemeral ports until the shell is ready to start.
            reservations = [socket.socket() for _ in range(3)]
            for sock in reservations:
                sock.bind(("127.0.0.1", 0))
            redir, socks, dnsport = [sock.getsockname()[1] for sock in reservations]
            tcp_ports = [redir] if name in ("SS", "SSR", "Naive", "Xray-DNS") else [redir, socks]
            udp_enabled = udp and name not in ("Hysteria2", "AnyTLS", "Naive")
            udp_ports = [redir] if udp_enabled and not missing_udp else []
            if name == "Xray-DNS":
                udp_ports.append(dnsport)
            core = directory / "core.py"
            core.write_text(CORE)
            for binary in ("ss-redir", "rss-redir", "xray", "hysteria", "anytls", "naive"):
                executable = directory / binary
                executable.write_text(f'#!/bin/sh\nexec {shlex.quote(sys.executable)} {shlex.quote(str(core))} "$@"\n')
                executable.chmod(0o755)
            functions = FUNCTIONS
            # Only extracted startup functions are remapped. All router helpers below are inert.
            core_functions = ("start_ss_redir", "xray_wait_ready", "start_xray_core", "start_xray",
                              "start_trojan", "start_trojango", "start_ss2022", "start_hy2",
                              "hy2_spawn", "start_anytls", "start_naiveproxy")
            for function_name in core_functions:
                original = function(function_name)
                mapped = original.replace("/koolshare/bin", shlex.quote(temporary))
                mapped = mapped.replace("/var/run/shadowsocks.pid", shlex.quote(str(directory / "ss.pid")))
                mapped = mapped.replace("3333", str(redir)).replace("23456", str(socks))
                functions = functions.replace(original, mapped)
            inert = set(CLEANUP + STARTUP) - set(core_functions)
            helpers = "\n".join(f"{item}(){{ :; }}" for item in inert)
            helpers += r'''
echo_date(){ printf '%s\n' "$*" >> "$LOG"; }
# This fixture starts with no old plugin ingress. Run the real HOLD helper,
# but expose only empty built-in tables; any unexpected mutation must fail.
# Frozen running-policy behavior is covered by test_546_udp_guard.py.
iptables(){
    case "$*" in
        '-t nat -S') printf '%s\n' '-P PREROUTING ACCEPT' '-P INPUT ACCEPT' '-P OUTPUT ACCEPT' '-P POSTROUTING ACCEPT' ;;
        '-t mangle -S') printf '%s\n' '-P PREROUTING ACCEPT' '-P INPUT ACCEPT' '-P FORWARD ACCEPT' '-P OUTPUT ACCEPT' '-P POSTROUTING ACCEPT' ;;
        '-t filter -S') printf '%s\n' '-P INPUT ACCEPT' '-P FORWARD ACCEPT' '-P OUTPUT ACCEPT' ;;
        *) printf 'unexpected fixture iptables: %s\n' "$*" >&2; return 97 ;;
    esac
}
ipset(){
    case "$*" in '-X ss_hold_'*) return 0 ;; esac
    printf 'unexpected fixture ipset: %s\n' "$*" >&2; return 97
}
ps(){ :; }
nvram(){ :; }
ss_arg(){ :; }
start_haveged(){ :; }
hy2_validate_final_json(){ return 0; }
hy2_prepare_current_profile(){ HY2_PROFILE_SERVER=example.com; HY2_PROFILE_PORT=443; HY2_PROFILE_PASSWORD=pw; HY2_PROFILE_SNI=sni.example; HY2_PROFILE_INSECURE=0; return 0; }
set_lock(){ :; }
unset_lock(){ echo UNLOCK >> "$LOG"; }
set_ulimit(){ :; }
write_numbers(){ :; }
logger(){ :; }
load_nat(){ echo LOAD_NAT >> "$LOG"; }
start_dns(){ echo START_DNS >> "$LOG"; }
disable_ss(){ printf 'DISABLE_SS ENABLE=%s\n' "${DB[ss_basic_enable]}" >> "$LOG"; }
sleep(){ command sleep "$@"; }
'''
            if mode == "no-listener" or missing_udp:
                helpers += '\nsleep(){ command sleep .05; }\n'
            log = directory / "commands"
            values = {"LOG": str(log), "LOG_FILE": str(log), "PATH": temporary + ":" + os.environ["PATH"],
                      "ss_basic_type": node_type, "ss_basic_trojan_binary": protocol, "SS2022": ss2022,
                      "ss_basic_server": "example.com", "ss_basic_port": "443", "ss_basic_enable": "1",
                      "ss_basic_trojan_sni": "sni.example",
                      "ss_foreign_dns": dns, "DNSF_PORT": dnsport, "mangle": "1" if udp_enabled else "",
                      "ACTION": action, "CONFIG_FILE": str(directory / "unused.json"),
                      "SS_FIREWALL_HOLD_FILE": str(directory / "hold.expected"),
                      "V2RAY_CONFIG_FILE": str(directory / "unused.json"),
                      "NAIVE_CONFIG_FILE": str(directory / "unused.json"), "HY2_CONFIG_FILE": str(directory / "unused.json")}
            assignments = "\n".join(f"{key}={shlex.quote(str(value))}" for key, value in values.items())
            # Skip only the cosmetic shutdown countdown; readiness keeps real waits.
            close = function("close_in_five").replace("\tsleep 1", "\t:")
            guard_helper = ROOT / "shadowsocks/scripts/ss_quic_guard.sh"
            script = "\n".join((functions, MOCKS, close, f'. {shlex.quote(str(HELPER))}',
                                f'. {shlex.quote(str(guard_helper))}', helpers,
                                assignments, SOURCE[SOURCE.index("case $ACTION in\n"):]))
            env = {**os.environ, "CORE_MODE": mode, "CORE_PORTS": json.dumps({"tcp": tcp_ports, "udp": udp_ports}),
                   "CORE_PIDS": str(directory / "children")}
            for sock in reservations:
                sock.close()
            process = subprocess.Popen(["bash"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                       stderr=subprocess.PIPE, text=True, env=env, start_new_session=True)
            try:
                stdout, stderr = process.communicate(script, timeout=15)
                self.assertEqual(stderr, "", stderr)
                return process.returncode, stdout, log.read_text() if log.exists() else ""
            finally:
                # This new session contains only the test shell and its temporary core processes.
                try:
                    os.killpg(process.pid, signal.SIGTERM)
                except ProcessLookupError:
                    pass
                process.communicate(timeout=5)

    def test_every_core_that_exits_early_aborts_before_dns_and_nat(self):
        for case in self.cases:
            with self.subTest(core=case[0]):
                status, _, log = self.run_start(case, mode="short-lived")
                self.assertEqual(status, 1, log)
                self.assertIn("DISABLE_SS ENABLE=0", log)
                self.assertNotIn("LOAD_NAT", log)
                self.assertNotIn("START_DNS", log)
                self.assertNotIn("启动完毕", log)
                self.assertEqual(log.splitlines().count("UNLOCK"), 1)

    def test_every_ready_core_continues_to_dns_and_nat(self):
        for case in self.cases:
            with self.subTest(core=case[0]):
                status, _, log = self.run_start(case)
                self.assertEqual(status, 0, log)
                self.assertIn("LOAD_NAT", log)
                self.assertIn("START_DNS", log)
                self.assertIn("启动完毕", log)
                self.assertNotIn("DISABLE_SS", log)

    def test_live_core_without_listeners_aborts_for_all_actions(self):
        for action in ("start", "restart", ""):
            with self.subTest(action=action):
                status, _, log = self.run_start(self.cases[2], mode="no-listener", action=action)
                self.assertEqual(status, 1, log)
                self.assertIn("DISABLE_SS ENABLE=0", log)
                self.assertNotIn("LOAD_NAT", log)
                self.assertNotIn("START_DNS", log)

    def test_udp_listener_required_only_when_transparent_udp_is_enabled(self):
        status, _, log = self.run_start(self.cases[2], missing_udp=True)
        self.assertEqual(status, 1, log)
        self.assertNotIn("LOAD_NAT", log)
        status, _, log = self.run_start(self.cases[2], udp=False)
        self.assertEqual(status, 0, log)
        self.assertIn("LOAD_NAT", log)


if __name__ == "__main__":
    unittest.main(verbosity=2)
