"""Shared helpers for Xray VLESS+Reality and UDP/QUIC offline tests.

These helpers execute production shell functions against the existing router
command doubles. They never touch the host firewall, routes, or a real router.
"""
from pathlib import Path
import json
import os
import re
import shlex
import shutil
import subprocess
import tempfile

from test_routing import ROOT, run_shell
from test_546_udp_guard import SNAP, STOP_STUBS, rules_from, snapshot


FIXTURES = ROOT / "tests/fixtures"
XRAY_DUMP = FIXTURES / "status_xray_chn_quic_20261229.txt"
HY2_DUMP = FIXTURES / "status_hy2_chn_20261229.txt"
HELPER = ROOT / "shadowsocks/scripts/ss_xray_config.sh"
BIN_DIR = ROOT / "shadowsocks/bin"

VLESS_REALITY = dict(
    ss_basic_type="3",
    ss_basic_mode="2",
    ss_basic_udp_sync="2",
    ss_basic_quic_auto="1",
    ss_basic_v2ray_use_json="0",
    ss_basic_v2ray_protocol="vless",
    ss_basic_v2ray_network="tcp",
    ss_basic_v2ray_headtype_tcp="none",
    ss_basic_v2ray_network_security="reality",
    ss_basic_v2ray_network_flow="xtls-rprx-vision",
    ss_basic_v2ray_uuid="11111111-1111-4111-8111-111111111111",
    ss_basic_server="node.example",
    ss_basic_port="443",
    ss_basic_v2ray_network_tlshost="www.apple.com",
    ss_basic_fingerprint="chrome",
    ss_basic_xray_publicKey="AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
    ss_basic_xray_shortId="a1b2",
    ss_basic_v2ray_mux_enable="0",
    ss_basic_xray_sniffing="1",
    ss_acl_default_port="all",
    ss_acl_default_mode="2",
    ss_basic_dns_hijack="1",
    ss_basic_ssh_bypass="1",
    ss_basic_ssh_port="22",
    ss_foreign_dns="3",
    mangle="1",
    SS_UDP_REQ="2",
    ip_prefix_hex="0xc0a80100/0xffffff00",
)


def qemu_arm():
    return shutil.which("qemu-arm") or shutil.which("qemu-arm-static")


def packaged_xray_command():
    emulator = qemu_arm()
    binary = BIN_DIR / "xray"
    if not emulator or not binary.is_file():
        return None
    return [emulator, str(binary)]


def packaged_jq_prefix():
    emulator = qemu_arm()
    binary = BIN_DIR / "jq"
    if emulator and binary.is_file():
        return f'jq(){{ {shlex.quote(emulator)} {shlex.quote(str(binary))} "$@"; }}\n'
    return ""


def write_manual_config(output, *, udp="1", dns="", quic_auto="1", socks="23456",
                        qport1="23461", qport2="23462", extra=None):
    values = dict(VLESS_REALITY)
    if extra:
        values.update(extra)
    script = packaged_jq_prefix() + f". {shlex.quote(str(HELPER))}\n"
    script += "echo_date(){ echo \"$*\" >&2; }\n"
    script += "\n".join(f"{k}={shlex.quote(str(v))}" for k, v in values.items()) + "\n"
    script += (
        f"ss_xray_write_manual vless {shlex.quote(str(output))} "
        f"{shlex.quote(socks)} 1 {shlex.quote(udp)} {shlex.quote(dns)} "
        f"{shlex.quote(quic_auto)} {shlex.quote(qport1)} {shlex.quote(qport2)}\n"
    )
    result = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=30)
    if result.returncode:
        raise AssertionError(result.stderr + result.stdout)
    return json.loads(Path(output).read_text(encoding="utf-8"))


def xray_test_config(path):
    command = packaged_xray_command()
    if not command:
        return None
    return subprocess.run(
        command + ["run", "-test", "-config=" + str(path)],
        text=True, capture_output=True, timeout=30,
    )


def apply_xray_chn(**overrides):
    values = dict(VLESS_REALITY)
    values.update(overrides)
    db = {
        "ss_acl_default_mode": values.get("ss_acl_default_mode", "2"),
        "ss_acl_default_port": values.get("ss_acl_default_port", "all"),
    }
    body = """base64_decode(){ base64 -d; }
nvram(){ case "$2" in lan_ipaddr) echo 192.168.1.1;; ipv6_service) echo disabled;; wan0_dns) echo '223.5.5.5 223.6.6.6';; ctf_disable) echo 0;; ctf_disable_force) echo 0;; ss_mode) echo 1;; esac; }
ifconfig(){ :; }
initialize_runtime
apply_nat_rules || exit 1
""" + SNAP
    out, log = run_shell(body, db=db, values=values, timeout=60)
    return out, rules_from(snapshot(out)), log, snapshot(out)


def run_xray_case(body, **overrides):
    values = dict(VLESS_REALITY)
    values.update(overrides)
    db = {
        "ss_acl_default_mode": values.get("ss_acl_default_mode", "2"),
        "ss_acl_default_port": values.get("ss_acl_default_port", "all"),
    }
    script = """base64_decode(){ base64 -d; }
nvram(){ case "$2" in lan_ipaddr) echo 192.168.1.1;; ipv6_service) echo disabled;; wan0_dns) echo '223.5.5.5 223.6.6.6';; ctf_disable) echo 0;; ctf_disable_force) echo 0;; ss_mode) echo 1;; esac; }
ifconfig(){ :; }
initialize_runtime
""" + body + SNAP
    out, log = run_shell(script, db=db, values=values, timeout=60)
    return out, rules_from(snapshot(out)), log, snapshot(out)


def parse_pkt_count(token):
    token = token.strip()
    scale = {"K": 1000, "M": 1000_000, "G": 1000_000_000}
    if token[-1:] in scale:
        return int(float(token[:-1]) * scale[token[-1]])
    return int(token)


def parse_dump_chains(path):
    """Parse iptables -L style chains from a status dump into {table:chain: [lines]}."""
    text = Path(path).read_text(encoding="utf-8", errors="replace")
    chains = {}
    current = None
    table = "unknown"
    for raw in text.splitlines():
        if "nat表" in raw:
            table = "nat"
        elif "mangle表" in raw:
            table = "mangle"
        elif "filter表" in raw:
            table = "filter"
        match = re.match(r"Chain (\S+) ", raw)
        if match:
            current = f"{table}:{match.group(1)}"
            chains[current] = []
            continue
        if current and raw.startswith(" pkts "):
            continue
        if current and re.match(r"\s*\d+\s+\d+[KMG]?\s+\S+", raw):
            chains[current].append(" ".join(raw.split()))
        elif current and raw.startswith("---"):
            current = None
    return chains


def dump_rule_packets(path, chain, target, needle=""):
    rows = parse_dump_chains(path).get(chain, [])
    total = 0
    for row in rows:
        parts = row.split()
        if len(parts) < 3 or parts[2] != target:
            continue
        if needle and needle not in row:
            continue
        total += parse_pkt_count(parts[0])
    return total


def dump_field(path, key):
    text = Path(path).read_text(encoding="utf-8", errors="replace")
    match = re.search(rf"{re.escape(key)}\s*=\s*\[([^\]]*)\]", text)
    return match.group(1) if match else None


def chain_targets(rows):
    targets = []
    for row in rows:
        parts = row.split()
        if len(parts) >= 3:
            targets.append(parts[2])
    return targets
