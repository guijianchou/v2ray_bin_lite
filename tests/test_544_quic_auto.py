"""5.4.4 tests: QUIC-first probe & automatic TCP fallback, Xray dual-outbound +
loopback UDP probe bridges, cross-mode filter/FORWARD QUIC guard (F01 closure),
atomic mangle UDP/443 rule toggling, state machine hysteresis & drift guard,
and 5.4.4 diagnostics/lifecycle contracts.

All router commands, DBus state, and sockets are isolated in temporary directories;
no host firewall, route table, or external network is touched.
"""
import base64
import json
import os
from pathlib import Path
import shlex
import shutil
import socket
import subprocess
import sys
import tempfile
import unittest

import test_guard_packets as guard
import test_routing as routing


ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / "shadowsocks/scripts"
BIN_DIR = ROOT / "shadowsocks/bin"
STATUS_SH = (SCRIPTS / "ss_proc_status.sh").read_text(encoding="utf-8")
INSTALL_SH = (ROOT / "shadowsocks/install.sh").read_text(encoding="utf-8")
UNINSTALL_SH = (ROOT / "shadowsocks/uninstall.sh").read_text(encoding="utf-8")
VERSION_TXT = (ROOT / "shadowsocks/ss/version").read_text(encoding="utf-8").strip()


def b64(text):
    return base64.b64encode(text.encode("utf-8")).decode("ascii")


def process_start_time(pid):
    stat = Path(f"/proc/{pid}/stat").read_text(encoding="utf-8")
    after = stat.rsplit(") ", 1)[1].split()
    return after[19]


class QuicAuto544Tests(unittest.TestCase):
    def test_xray_manual_dual_outbound_and_real_arm_validate(self):
        qemu = shutil.which("qemu-arm")
        jq_bin = BIN_DIR / "jq"
        xray_bin = BIN_DIR / "xray"
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            tools = base / "bin"
            tools.mkdir()
            for tool in ("awk", "cat", "grep", "mktemp", "mv", "rm", "sed", "tr"):
                found = shutil.which(tool)
                if found:
                    (tools / tool).symlink_to(found)
            if qemu and jq_bin.exists():
                jq_wrap = tools / "jq"
                jq_wrap.write_text(f"#!/bin/sh\nexec {shlex.quote(qemu)} {shlex.quote(str(jq_bin))} \"$@\"\n")
                jq_wrap.chmod(0o755)
            else:
                (tools / "jq").symlink_to(shutil.which("jq"))

            cfg = base / "v2ray.json"
            script = f'''
export PATH={shlex.quote(str(tools))}:$PATH
. {shlex.quote(str(SCRIPTS / "ss_xray_config.sh"))}
echo_date(){{ echo "$*" >&2; }}
ss_basic_type=3
ss_basic_v2ray_use_json=0
ss_basic_server=node.example
ss_basic_port=443
ss_basic_v2ray_protocol=vless
ss_basic_v2ray_uuid=11111111-1111-4111-8111-111111111111
ss_basic_v2ray_network=tcp
ss_basic_v2ray_headtype_tcp=none
ss_basic_v2ray_network_security=reality
ss_basic_v2ray_network_tlshost=www.apple.com
ss_basic_fingerprint=chrome
ss_basic_xray_publicKey=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
ss_basic_xray_shortId=a1b2
ss_basic_v2ray_network_flow=xtls-rprx-vision
ss_basic_v2ray_mux_enable=0
ss_basic_xray_sniffing=1
ss_xray_quic_auto_eligible || exit 11
ss_xray_write_manual vless {shlex.quote(str(cfg))} 23456 1 1 "" 1 23461 23462 || exit 12
# Non-eligible variants must fail ss_xray_quic_auto_eligible.
ss_basic_v2ray_network_flow=""
ss_xray_quic_auto_eligible && exit 13
ss_basic_v2ray_network_flow=xtls-rprx-vision
ss_basic_v2ray_network=ws
ss_xray_quic_auto_eligible && exit 14
ss_basic_v2ray_network=tcp
ss_basic_v2ray_protocol=vmess
ss_xray_quic_auto_eligible && exit 15
exit 0
'''
            res = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=20)
            self.assertEqual(res.returncode, 0, res.stderr)
            doc = json.loads(cfg.read_text(encoding="utf-8"))
            self.assertEqual([o["tag"] for o in doc["outbounds"]], ["agentout", "agentout-udp"])
            self.assertEqual(doc["outbounds"][0]["settings"]["vnext"][0]["users"][0]["flow"], "xtls-rprx-vision")
            self.assertEqual(doc["outbounds"][1]["settings"]["vnext"][0]["users"][0]["flow"], "xtls-rprx-vision-udp443")
            inbounds = {i["tag"]: i for i in doc["inbounds"]}
            self.assertIn("in-redir", inbounds)
            self.assertIn("in-tproxy", inbounds)
            self.assertIn("in-socks", inbounds)
            self.assertEqual(inbounds["in-quic-probe-1"]["listen"], "127.0.0.1")
            self.assertEqual(inbounds["in-quic-probe-1"]["port"], 23461)
            self.assertEqual(inbounds["in-quic-probe-1"]["settings"], {
                "address": "www.cloudflare.com", "port": 443, "network": "udp"
            })
            self.assertEqual(inbounds["in-quic-probe-2"]["listen"], "127.0.0.1")
            self.assertEqual(inbounds["in-quic-probe-2"]["port"], 23462)
            self.assertEqual(inbounds["in-quic-probe-2"]["settings"], {
                "address": "www.google.com", "port": 443, "network": "udp"
            })
            self.assertEqual(doc["routing"]["rules"], [{
                "type": "field",
                "inboundTag": ["in-tproxy", "in-quic-probe-1", "in-quic-probe-2"],
                "outboundTag": "agentout-udp",
            }])

            if qemu and xray_bin.exists():
                chk = subprocess.run([qemu, str(xray_bin), "run", "-test", "-c", str(cfg)],
                                     text=True, capture_output=True, timeout=20)
                self.assertEqual(chk.returncode, 0, chk.stdout + chk.stderr)
                self.assertIn("Configuration OK", chk.stdout)

    def test_initialize_runtime_quic_auto_and_initial_failsafe_rules(self):
        # 1) Eligible VLESS+Vision + udp_sync=2 + ss_basic_quic_auto=1 activates QUIC auto without degrading mangle.
        base = '''
ss_basic_type=3
ss_basic_v2ray_use_json=0
ss_basic_v2ray_protocol=vless
ss_basic_v2ray_network=tcp
ss_basic_v2ray_headtype_tcp=none
ss_basic_v2ray_network_security=reality
ss_basic_v2ray_network_flow=xtls-rprx-vision
ss_basic_mode=2
ss_basic_dns_hijack=1
ss_basic_quic_auto=1
'''
        for tier, extra in (("2", ""), ("3", 'ss_basic_udp_sync_game_port="7777-7778"\n')):
            out, _ = routing.run_shell(
                base + f"ss_basic_udp_sync={tier}\n{extra}initialize_runtime\n"
                'printf "ACTIVE=%s REASON=%s VISION=%s MANGLE=%s DEGRADE=%s\\n" '
                '"$SS_QUIC_AUTO_ACTIVE" "$SS_QUIC_AUTO_REASON" "$SS_VISION_NO_UDP443" "$mangle" "$SS_UDP_DEGRADE"\n'
            )
            self.assertIn("ACTIVE=1 REASON= VISION=0 MANGLE=1 DEGRADE=", out, f"tier={tier}: {out}")

        # 2) Custom JSON falls back to Scheme A and reports custom_json.
        custom_vision = b64(json.dumps({
            "outbounds": [{"tag": "proxy", "protocol": "vless",
                           "settings": {"vnext": [{"address": "v.example", "port": 443,
                                                   "users": [{"id": "u", "flow": "xtls-rprx-vision"}]}]}}]
        }))
        out_cj, _ = routing.run_shell(
            f'base64_decode(){{ base64 -d; }}\n{base}ss_basic_v2ray_use_json=1\n'
            f'ss_basic_v2ray_json={shlex.quote(custom_vision)}\nss_basic_udp_sync=2\ninitialize_runtime\n'
            'printf "ACTIVE=%s REASON=%s VISION=%s MANGLE=%s\\n" '
            '"$SS_QUIC_AUTO_ACTIVE" "$SS_QUIC_AUTO_REASON" "$SS_VISION_NO_UDP443" "$mangle"\n'
        )
        self.assertIn("ACTIVE=0 REASON=custom_json VISION=1 MANGLE=", out_cj)

        # 3) Tier 1 (full UDP) -> tier_not_applicable; plain SS -> unsupported_node.
        out_t1, _ = routing.run_shell(
            base + 'ss_basic_udp_sync=1\ninitialize_runtime\n'
            'printf "ACTIVE=%s REASON=%s\\n" "$SS_QUIC_AUTO_ACTIVE" "$SS_QUIC_AUTO_REASON"\n'
        )
        self.assertIn("ACTIVE=0 REASON=tier_not_applicable", out_t1)

        out_ss, _ = routing.run_shell(
            'ss_basic_type=0\nss_basic_mode=2\nss_basic_udp_sync=2\nss_basic_quic_auto=1\n'
            'initialize_runtime\nprintf "ACTIVE=%s REASON=%s\\n" "$SS_QUIC_AUTO_ACTIVE" "$SS_QUIC_AUTO_REASON"\n'
        )
        self.assertIn("ACTIVE=0 REASON=unsupported_node", out_ss)

        # 4) apply_nat_rules installs initial fail-safe UDP/443 RETURN in mangle/SHADOWSOCKS + PREROUTING hook + QUIC guard.
        with tempfile.TemporaryDirectory() as tmp:
            ipt_log = Path(tmp) / "ipt.log"
            script = f'''
{base}
ss_basic_udp_sync=2
ss_acl_default_mode=2
ss_acl_default_port=all
ip_prefix_hex=0xc0a80100/0xffffff00
initialize_runtime
load_tproxy(){{ return 0; }}
setup_udp_route(){{ return 0; }}
save_udp_rules(){{ return 0; }}
apply_forward_guard(){{ FORWARD_GUARD_ACTIVE=1; }}
apply_ipv6_leak_guard(){{ return 0; }}
write_udp_runtime_state(){{ return 0; }}
lan_acess_control(){{ return 0; }}
iptables(){{ printf '%s\\n' "$*" >> {shlex.quote(str(ipt_log))}; return 0; }}
apply_nat_rules || exit 1
'''
            routing.run_shell(script)
            rules = ipt_log.read_text()
            self.assertIn("-t mangle -A SHADOWSOCKS -p udp --dport 443 -j RETURN", rules)
            self.assertIn("-t mangle -I PREROUTING 1 -i br+ -p udp --dport 443 -j SHADOWSOCKS", rules)
            self.assertIn("-t filter -I FORWARD 1 -i br+ -p udp --dport 443 -j SHADOWSOCKS_QUIC_GUARD", rules)

    def test_cross_mode_quic_guard_packet_verdicts_and_f01_established(self):
        # Verify filter/FORWARD SHADOWSOCKS_QUIC_GUARD covers all modes (1/2/5/6),
        # ACL priority/fallthrough, white_list > black_list, and ESTABLISHED packets (F01).
        for mode, proxy_sets, direct_sets in [
            ("1", {"gfwlist"}, set()),
            ("1", {"black_list"}, {"white_list", "black_list"}),
            ("2", set(), {"chnroute"}),
            ("2", {"black_list", "chnroute"}, {"white_list", "black_list"}),
            ("5", set(), {"white_list"}),
            ("6", {"chnroute"}, set()),
        ]:
            rules, _ = guard.generated(mode=mode, sync="2", default_mode=mode,
                                       values={"SS_QUIC_AUTO_ACTIVE": "1"})
            # Pre-existing ESTABLISHED UDP/443 packet MUST still hit QUIC guard at FORWARD 1!
            self.assertEqual(rules.verdict("filter", "FORWARD", proto="udp", port=443,
                                           state="ESTABLISHED", sets=proxy_sets),
                             "REJECT", (mode, "proxy", proxy_sets))
            self.assertEqual(rules.verdict("filter", "FORWARD", proto="udp", port=443,
                                           state="ESTABLISHED", sets=direct_sets),
                             "RETURN", (mode, "direct", direct_sets))
            # Non-443 UDP and TCP/443 ESTABLISHED packets are not rejected by QUIC guard.
            self.assertEqual(rules.verdict("filter", "FORWARD", proto="udp", port=7777,
                                           state="ESTABLISHED", sets=proxy_sets),
                             "RETURN", (mode, "udp7777"))
            self.assertEqual(rules.verdict("filter", "FORWARD", proto="tcp", port=443,
                                           state="ESTABLISHED", sets=proxy_sets),
                             "RETURN", (mode, "tcp443"))

        # ACL direct host returns while another host follows default CHN;
        # ACL mode=1 non-GFW return does NOT fall through to Global default;
        # ACL port-limited (80) falls through for UDP/443.
        rules_acl, _ = guard.generated(
            mode="5", sync="2", default_mode="5",
            acl=[
                ("192.168.1.10", "0", "all"),
                ("192.168.1.11", "1", "all"),
                ("192.168.1.12", "0", "80"),
            ],
            values={"SS_QUIC_AUTO_ACTIVE": "1"},
        )
        self.assertEqual(rules_acl.verdict("filter", "FORWARD", src="192.168.1.10", state="ESTABLISHED"), "RETURN")
        self.assertEqual(rules_acl.verdict("filter", "FORWARD", src="192.168.1.11", state="ESTABLISHED", sets=set()), "RETURN")
        self.assertEqual(rules_acl.verdict("filter", "FORWARD", src="192.168.1.11", state="ESTABLISHED", sets={"gfwlist"}), "REJECT")
        self.assertEqual(rules_acl.verdict("filter", "FORWARD", src="192.168.1.12", state="ESTABLISHED"), "REJECT")
        self.assertEqual(rules_acl.verdict("filter", "FORWARD", src="192.168.1.99", state="ESTABLISHED"), "REJECT")

    def test_quic_probe_state_machine_transitions_hysteresis_and_drift_abort(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            bin_dir = base / "bin"
            bin_dir.mkdir()
            for tool in ("awk", "cat", "chmod", "cut", "date", "dirname", "flock", "grep", "kill",
                         "mkdir", "mktemp", "mv", "readlink", "rm", "sed", "sleep", "tr"):
                found = shutil.which(tool)
                if found:
                    (bin_dir / tool).symlink_to(found)

            # Live dummy process holding 3 real UDP sockets + 1 real TCP socket for /proc verification.
            socks = []
            ports = []
            for _ in range(3):
                s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                s.bind(("127.0.0.1", 0))
                socks.append(s)
                ports.append(s.getsockname()[1])
            tcp_sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
            tcp_sock.bind(("127.0.0.1", 0))
            tcp_sock.listen(1)
            socks_port = tcp_sock.getsockname()[1]

            try:
                my_pid = os.getpid()
                my_start = process_start_time(my_pid)
                tproxy_port, port1, port2 = ports

                db_file = base / "db.json"
                ipt_file = base / "mangle.json"
                rules_file = base / "ss_udp_rules.expected"
                uptime_file = base / "uptime"
                curl_mode_file = base / "curl_mode.json"
                quic_owner = base / "ss_quic_probe.owner"
                exit_owner = base / "ss_exit_socks.owner"

                gen = "1796300000-42"
                rev = "rev544"
                quic_owner.write_text(f"{gen} {rev} {my_pid} {my_start} {port1} {port2}\n")
                exit_owner.write_text(f"{gen} {my_pid} {my_start} shared {my_pid} {my_start} {socks_port}\n\n\n")
                uptime_file.write_text("1000.00 500.00\n")

                def write_db(data):
                    db_file.write_text(json.dumps(data))

                def read_db():
                    return json.loads(db_file.read_text())

                initial_mangle = [
                    "-N SHADOWSOCKS",
                    "-N SHADOWSOCKS_CHN",
                    "-A PREROUTING -i br+ -p udp --dport 443 -j SHADOWSOCKS",
                    "-A SHADOWSOCKS -p udp --dport 53 -j RETURN",
                    "-A SHADOWSOCKS -p udp --dport 443 -j RETURN",
                    "-A SHADOWSOCKS -m set --match-set white_list dst -j RETURN",
                    "-A SHADOWSOCKS -j SHADOWSOCKS_CHN",
                    "-A SHADOWSOCKS_CHN -p udp -m set ! --match-set chnroute dst -j TPROXY --on-port 3333 --tproxy-mark 0x7/0xffffffff",
                ]
                ipt_file.write_text(json.dumps(initial_mangle))

                # Mock dbus (JSON-backed).
                dbus_bin = bin_dir / "dbus"
                dbus_bin.write_text(f"""#!{sys.executable}
import json, sys
from pathlib import Path
p = Path({str(db_file)!r})
db = json.loads(p.read_text()) if p.exists() else {{}}
cmd = sys.argv[1]
if cmd == "get":
    sys.stdout.write(str(db.get(sys.argv[2], "")))
elif cmd == "set":
    k, v = sys.argv[2].split("=", 1)
    db[k] = v
    p.write_text(json.dumps(db))
elif cmd == "remove":
    db.pop(sys.argv[2], None)
    p.write_text(json.dumps(db))
""")
                dbus_bin.chmod(0o755)

                # Stateful mock iptables supporting -t mangle -S [chain], -I SHADOWSOCKS <pos> ..., -D SHADOWSOCKS ...
                ipt_bin = bin_dir / "iptables"
                ipt_bin.write_text(f"""#!{sys.executable}
import json, sys
from pathlib import Path
p = Path({str(ipt_file)!r})
rules = json.loads(p.read_text())
args = sys.argv[1:]
if len(args) >= 3 and args[0] == "-t" and args[1] == "mangle":
    op = args[2]
    if op == "-S":
        chain = args[3] if len(args) > 3 else None
        for r in rules:
            if chain is None or r.startswith("-N " + chain) or r.startswith("-A " + chain + " "):
                print(r)
        sys.exit(0)
    elif op == "-I":
        chain = args[3]
        pos = int(args[4])
        spec = "-A " + chain + " " + " ".join(args[5:])
        idxs = [i for i, r in enumerate(rules) if r.startswith("-A " + chain + " ")]
        insert_at = idxs[pos - 1] if pos - 1 < len(idxs) else (idxs[-1] + 1 if idxs else len(rules))
        rules.insert(insert_at, spec)
        p.write_text(json.dumps(rules))
        sys.exit(0)
    elif op == "-D":
        chain = args[3]
        spec = "-A " + chain + " " + " ".join(args[4:])
        if spec in rules:
            rules.remove(spec)
            p.write_text(json.dumps(rules))
            sys.exit(0)
        sys.exit(1)
sys.exit(0)
""")
                ipt_bin.chmod(0o755)

                # Seed expected baseline using real ss_udp_rules.awk against initial_mangle.
                seed = subprocess.run(
                    ["awk", "-f", str(SCRIPTS / "ss_udp_rules.awk")],
                    input="\n".join(initial_mangle) + "\n",
                    text=True, capture_output=True, check=True,
                )
                rules_file.write_text(seed.stdout)

                # Programmable mock ss-curl supporting --version, --http3-only, and --socks5-hostname.
                curl_bin = bin_dir / "ss-curl"
                curl_bin.write_text(f"""#!{sys.executable}
import json, sys
from pathlib import Path
cfg = json.loads(Path({str(curl_mode_file)!r}).read_text())
args = sys.argv[1:]
if "--version" in args:
    print("curl 8.10.1 (arm-unknown-linux-musleabi) Features: " + ("HTTP3 HTTPS" if cfg.get("http3_feature", True) else "HTTPS"))
    sys.exit(0)
out_path = None
if "-o" in args:
    out_path = args[args.index("-o") + 1]
url = args[-1]
if "--http3-only" in args:
    key = "cf" if "cloudflare.com" in url else "google"
    entry = cfg[key]
    if out_path and out_path != "/dev/null" and entry.get("body") is not None:
        Path(out_path).write_text(entry["body"])
    sys.stdout.write(f"{{entry['code']}} {{entry['ver']}} {{entry.get('time', '0.120')}}")
    sys.exit(entry["rc"])
if "--socks5-hostname" in args:
    entry = cfg.get("tcp", {{"rc": 0, "code": "204"}})
    sys.stdout.write(entry["code"])
    sys.exit(entry["rc"])
sys.exit(1)
""")
                curl_bin.chmod(0o755)

                def run_probe(confirm_delay="0", ttl="600", extra_env=None, arg_gen=None):
                    env = {
                        "PATH": str(bin_dir),
                        "SS_QUIC_OWNER_FILE": str(quic_owner),
                        "SS_EXIT_OWNER_FILE": str(exit_owner),
                        "SS_QUIC_PROBE_LOCK": str(base / "qprobe.lock"),
                        "SS_LIFECYCLE_LOCK": str(base / "koolss.lock"),
                        "SS_UDP_STATE_LOCK": str(base / "udp_state.lock"),
                        "SS_UDP_RULES_FILE": str(rules_file),
                        "SS_UDP_RULES_AWK": str(SCRIPTS / "ss_udp_rules.awk"),
                        "SS_UPTIME_FILE": str(uptime_file),
                        "SS_QUIC_TPROXY_PORT": str(tproxy_port),
                        "SS_QUIC_CONFIRM_DELAY": confirm_delay,
                        "SS_QUIC_TTL": ttl,
                        "SS_QUIC_CURL_BIN": str(curl_bin),
                    }
                    if extra_env:
                        env.update(extra_env)
                    cmd = ["/bin/sh", str(SCRIPTS / "ss_quic_probe.sh")]
                    if arg_gen is not None:
                        cmd.append(arg_gen)
                    r = subprocess.run(cmd, env=env, text=True, capture_output=True, timeout=15)
                    self.assertEqual(r.returncode, 0, r.stderr)
                    return read_db(), json.loads(ipt_file.read_text())

                write_db({
                    "ss_basic_enable": "1",
                    "ss_runtime_exit_generation": gen,
                    "ss_runtime_config_revision": rev,
                    "ss_runtime_udp_token": "active-1-1-1",
                    "ss_runtime_quic_policy": "prefer_tcp",
                    "ss_runtime_quic_state": "pending",
                })

                # 1) First Cloudflare HTTP/3 200 pass -> opens quic_allowed & removes UDP/443 RETURN + updates baseline.
                curl_mode_file.write_text(json.dumps({
                    "cf": {"rc": 0, "code": "200", "ver": "3", "body": "ip=43.128.86.20\nloc=SG\n"},
                    "google": {"rc": 28, "code": "000", "ver": "0"},
                }))
                db, mangle = run_probe()
                self.assertEqual(db["ss_runtime_quic_policy"], "quic_allowed")
                self.assertEqual(db["ss_runtime_quic_state"], "passed")
                self.assertNotIn("-A SHADOWSOCKS -p udp --dport 443 -j RETURN", mangle)
                self.assertNotIn("--dport 443 -j RETURN", rules_file.read_text())

                # 2) Cloudflare H3 fails, Google H3 204 succeeds -> stays quic_allowed.
                uptime_file.write_text("1100.00 500.00\n")
                curl_mode_file.write_text(json.dumps({
                    "cf": {"rc": 28, "code": "000", "ver": "0"},
                    "google": {"rc": 0, "code": "204", "ver": "3.0"},
                }))
                db, mangle = run_probe()
                self.assertEqual(db["ss_runtime_quic_policy"], "quic_allowed")
                self.assertEqual(db["ss_runtime_quic_state"], "passed")
                self.assertIn("target=google", db["ss_runtime_quic_meta"])

                # 3) HTTP/2 downgrade on both targets -> probe_error; stays quic_allowed within TTL, then stale after TTL.
                curl_mode_file.write_text(json.dumps({
                    "cf": {"rc": 0, "code": "200", "ver": "2", "body": "ip=43.128.86.20\n"},
                    "google": {"rc": 0, "code": "204", "ver": "2"},
                }))
                uptime_file.write_text("1200.00 500.00\n")
                db, mangle = run_probe(ttl="600")
                self.assertEqual(db["ss_runtime_quic_policy"], "quic_allowed")
                self.assertEqual(db["ss_runtime_quic_state"], "probe_error")
                self.assertNotIn("-A SHADOWSOCKS -p udp --dport 443 -j RETURN", mangle)

                uptime_file.write_text("1800.00 500.00\n")
                db, mangle = run_probe(ttl="600")
                self.assertEqual(db["ss_runtime_quic_policy"], "prefer_tcp")
                self.assertEqual(db["ss_runtime_quic_state"], "stale")
                self.assertIn("-A SHADOWSOCKS -p udp --dport 443 -j RETURN", mangle)

                # Re-open (2 consecutive passes required for hysteresis after degradation!).
                curl_mode_file.write_text(json.dumps({
                    "cf": {"rc": 0, "code": "200", "ver": "3", "body": "ip=43.128.86.20\n"},
                    "google": {"rc": 0, "code": "204", "ver": "3"},
                }))
                uptime_file.write_text("1900.00 500.00\n")
                db, mangle = run_probe()
                self.assertEqual(db["ss_runtime_quic_policy"], "prefer_tcp")
                self.assertEqual(db["ss_runtime_quic_state"], "recovering")
                self.assertIn("-A SHADOWSOCKS -p udp --dport 443 -j RETURN", mangle)

                uptime_file.write_text("1960.00 500.00\n")
                db, mangle = run_probe()
                self.assertEqual(db["ss_runtime_quic_policy"], "quic_allowed")
                self.assertEqual(db["ss_runtime_quic_state"], "passed")
                self.assertNotIn("-A SHADOWSOCKS -p udp --dport 443 -j RETURN", mangle)

                # 4) Both H3 fail + TCP control OK -> first fail suspect (with CONFIRM_DELAY=0), second fail degrades to prefer_tcp.
                curl_mode_file.write_text(json.dumps({
                    "cf": {"rc": 28, "code": "000", "ver": "0"},
                    "google": {"rc": 28, "code": "000", "ver": "0"},
                    "tcp": {"rc": 0, "code": "204"},
                }))
                db, mangle = run_probe(confirm_delay="0")
                self.assertEqual(db["ss_runtime_quic_policy"], "quic_allowed")
                self.assertEqual(db["ss_runtime_quic_state"], "suspect")
                self.assertNotIn("-A SHADOWSOCKS -p udp --dport 443 -j RETURN", mangle)

                db, mangle = run_probe(confirm_delay="0")
                self.assertEqual(db["ss_runtime_quic_policy"], "prefer_tcp")
                self.assertEqual(db["ss_runtime_quic_state"], "path_failed")
                self.assertIn("-A SHADOWSOCKS -p udp --dport 443 -j RETURN", mangle)
                self.assertIn("--dport 443 -j RETURN", rules_file.read_text())

                # 5) Both H3 fail + TCP control fail -> node_down.
                curl_mode_file.write_text(json.dumps({
                    "cf": {"rc": 28, "code": "000", "ver": "0"},
                    "google": {"rc": 28, "code": "000", "ver": "0"},
                    "tcp": {"rc": 28, "code": "000"},
                }))
                db, mangle = run_probe()
                self.assertEqual(db["ss_runtime_quic_policy"], "prefer_tcp")
                self.assertEqual(db["ss_runtime_quic_state"], "node_down")

                # 6) External mangle drift before toggle -> rule_drift_abort, refuses to toggle or overwrite baseline.
                curl_mode_file.write_text(json.dumps({
                    "cf": {"rc": 0, "code": "200", "ver": "3", "body": "ip=43.128.86.20\n"},
                    "google": {"rc": 0, "code": "204", "ver": "3"},
                }))
                db, _ = run_probe()  # pass 1 -> recovering
                self.assertEqual(db["ss_runtime_quic_state"], "recovering")
                drifted = json.loads(ipt_file.read_text())
                drifted.insert(3, "-A SHADOWSOCKS -p udp --dport 9999 -j RETURN")
                ipt_file.write_text(json.dumps(drifted))
                saved_baseline = rules_file.read_text()
                db, mangle = run_probe()  # pass 2 tries to open, must abort on drift!
                self.assertEqual(db["ss_runtime_quic_policy"], "prefer_tcp")
                self.assertIn("rule_drift_abort", db["ss_runtime_quic_meta"])
                self.assertIn("-A SHADOWSOCKS -p udp --dport 443 -j RETURN", mangle)
                self.assertEqual(rules_file.read_text(), saved_baseline)

                # 7) Missing HTTP/3 capability -> probe_error (no_http3_tool).
                curl_mode_file.write_text(json.dumps({"http3_feature": False}))
                db, _ = run_probe()
                self.assertEqual(db["ss_runtime_quic_policy"], "prefer_tcp")
                self.assertEqual(db["ss_runtime_quic_state"], "probe_error")
                self.assertIn("reason=no_http3_tool", db["ss_runtime_quic_meta"])

                # 8) Stale generation argument or DBus mismatch -> no-op.
                snap_before = read_db()
                db, _ = run_probe(arg_gen="9999-1")
                self.assertEqual(db, snap_before)
                snap_before["ss_runtime_exit_generation"] = "1796300000-99"
                write_db(snap_before)
                curl_mode_file.write_text(json.dumps({
                    "cf": {"rc": 0, "code": "200", "ver": "3", "body": "ip=43.128.86.20\n"},
                    "google": {"rc": 0, "code": "204", "ver": "3"},
                }))
                db, _ = run_probe()
                self.assertEqual(db, snap_before)
            finally:
                for s in socks:
                    s.close()
                tcp_sock.close()

    def test_proc_status_544_sections_and_lifecycle_cleanup(self):
        self.assertEqual(VERSION_TXT, "5.4.4")
        self.assertIn("ss_basic_quic_auto", INSTALL_SH)
        for key in ("ss_runtime_exit_meta", "ss_runtime_quic_policy", "ss_runtime_quic_state",
                    "ss_runtime_quic_meta", "/tmp/ss_quic_probe.owner", "koolss-quic-probe.lock"):
            self.assertIn(key, UNINSTALL_SH)

        jq_bin = BIN_DIR / "jq"
        qemu = shutil.which("qemu-arm")
        with tempfile.TemporaryDirectory() as folder:
            base = Path(folder)
            bin_dir = base / "bin"
            bin_dir.mkdir()
            for tool in ("awk", "cat", "cut", "date", "dirname", "grep", "head", "mkdir",
                         "mv", "rm", "sed", "tee", "tr", "wc"):
                found = shutil.which(tool)
                if found:
                    (bin_dir / tool).symlink_to(found)
            if qemu and jq_bin.exists():
                jq_wrap = bin_dir / "jq"
                jq_wrap.write_text(f"#!/bin/sh\nexec {shlex.quote(qemu)} {shlex.quote(str(jq_bin))} \"$@\"\n")
                jq_wrap.chmod(0o755)
            else:
                (bin_dir / "jq").symlink_to(shutil.which("jq"))

            def exe(name, body):
                p = bin_dir / name
                p.write_text("#!/bin/sh\n" + body + "\n")
                p.chmod(0o755)

            exe("ss-curl", 'echo "curl 8.10.1 (arm-unknown-linux-musleabi)"')
            exe("iptables", 'echo "mock iptables $*"')
            for tool in ("ip", "netstat", "mount", "ps", "dnsmasq"):
                exe(tool, 'echo "mock $0 $*"')
            exe("pidof", '[ "$1" = xray ] && echo 999999')
            (base / "ss_compat.sh").write_bytes((SCRIPTS / "ss_compat.sh").read_bytes())
            (base / "version").write_text("5.4.4\n")
            cfg = base / "v2ray.json"
            cfg.write_text(json.dumps({
                "log": {"loglevel": "error"},
                "inbounds": [
                    {"tag": "in-redir", "port": 3333, "settings": {"network": "tcp"}, "sniffing": {"enabled": True}},
                    {"tag": "in-tproxy", "port": 3333, "settings": {"network": "udp"}},
                ],
                "outbounds": [
                    {"tag": "agentout", "protocol": "vless",
                     "settings": {"vnext": [{"address": "v.example", "port": 443,
                                             "users": [{"id": "u", "flow": "xtls-rprx-vision"}]}]},
                     "streamSettings": {"network": "tcp", "security": "reality"}},
                    {"tag": "agentout-udp", "protocol": "vless",
                     "settings": {"vnext": [{"address": "v.example", "port": 443,
                                             "users": [{"id": "u", "flow": "xtls-rprx-vision-udp443"}]}]},
                     "streamSettings": {"network": "tcp", "security": "reality"}},
                ],
            }))
            patched = (
                STATUS_SH
                .replace("/tmp/", folder + "/")
                .replace("/koolshare/ss/version", str(base / "version"))
                .replace("/koolshare/bin/", str(bin_dir) + "/")
            )
            script_path = base / "ss_proc_status.sh"
            script_path.write_text(patched)

            # Case 1: Active QUIC auto mode shows ss-curl, exit IPv4 meta, QUIC auto state, and udp_flow.
            exe("dbus", """case "$2" in
                ss_runtime_diag_request) echo 544-1;;
                ss_basic_enable) echo 1;;
                ss_basic_type) echo 3;;
                ss_basic_mode|ss_basic_udp_sync) echo 2;;
                ss_basic_quic_auto) echo 1;;
                ss_foreign_dns) echo 3;;
                ssconf_basic_node|ss_runtime_active_node) echo 1;;
                ss_runtime_udp_state) echo quic;;
                ss_runtime_exit_generation) echo 100-1;;
                ss_runtime_exit_report) echo "100-1 39.180.146.20 43.128.86.20";;
                ss_runtime_exit_meta) echo "gen=100-1 time=20:15:00 tool=ss-curl cn=bilibili:ok fg=dual:ok fg_fail=0";;
                ss_runtime_quic_policy) echo quic_allowed;;
                ss_runtime_quic_state) echo passed;;
                ss_runtime_quic_meta) echo "gen=100-1 target=cloudflare ver=3 code=200 ms=180 reason=cloudflare:h3_ok";;
                *_version) echo 26.6.1;;
                esac""")
            res = subprocess.run(
                ["/bin/bash", str(script_path)], cwd=base,
                env={**os.environ, "PATH": str(bin_dir), "SS_V2RAY_CONFIG_FILE": str(cfg)},
                text=True, capture_output=True, timeout=20,
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertIn("ss-curl", res.stdout)
            self.assertIn("8.10.1", res.stdout)
            self.assertIn("udp_flow=[xtls-rprx-vision-udp443]", res.stdout)
            self.assertIn("出口 IPv4 探测状态", res.stdout)
            self.assertIn("QUIC 优先探测与自动回退状态", res.stdout)
            self.assertIn("ss_runtime_quic_policy = [quic_allowed]", res.stdout)
            self.assertIn("SHADOWSOCKS_QUIC_GUARD", res.stdout)

            # Case 2: UDP degraded_node suppresses bogus mangle SHADOWSOCKS_GFW/CHN/etc. dump.
            exe("dbus", """case "$2" in
                ss_runtime_diag_request) echo 544-2;;
                ss_basic_enable) echo 1;;
                ss_basic_type) echo 3;;
                ss_basic_mode) echo 2;;
                ss_basic_udp_sync) echo 2;;
                ss_basic_quic_auto) echo 0;;
                ss_foreign_dns) echo 3;;
                ssconf_basic_node|ss_runtime_active_node) echo 1;;
                ss_runtime_udp_state) echo degraded_node;;
                ss_runtime_udp_text) echo "已跳过 QUIC TPROXY";;
                *_version) echo 26.6.1;;
                esac""")
            res_deg = subprocess.run(
                ["/bin/bash", str(script_path)], cwd=base,
                env={**os.environ, "PATH": str(bin_dir), "SS_V2RAY_CONFIG_FILE": str(cfg)},
                text=True, capture_output=True, timeout=20,
            )
            self.assertEqual(res_deg.returncode, 0, res_deg.stderr)
            self.assertIn("未创建 mangle SHADOWSOCKS* 插件链属于预期行为", res_deg.stdout)
            self.assertNotIn("mangle表 SHADOWSOCKS_GFW 链", res_deg.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
