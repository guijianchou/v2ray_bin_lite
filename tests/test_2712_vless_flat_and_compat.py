"""27.1.2 regression tests: dual vnext/flat VLESS custom JSON pipeline, lightweight Xray
version probe fast-path, X7.2 ss_versioncmp() fallback, and 27.1.2 calendar version upgrades.
"""
import base64
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / "shadowsocks/scripts"
SS_DIR = ROOT / "shadowsocks/ss"
COMPAT_SH = SCRIPTS / "ss_compat.sh"
XRAY_CFG_SH = SCRIPTS / "ss_xray_config.sh"
PROC_STATUS_SH = SCRIPTS / "ss_proc_status.sh"
REBOOT_SH = SCRIPTS / "ss_reboot_job.sh"
UPDATE_CHECK_SH = SCRIPTS / "ss_update_check.sh"
SSCONFIG_SH = SS_DIR / "ssconfig.sh"
VERSION_FILE = SS_DIR / "version"


def extract_fn(source: str, name: str) -> str:
    m = re.search(r"(?ms)^" + re.escape(name) + r"\(\)\s*\{.*?^\}", source)
    if not m:
        raise AssertionError(f"Missing shell function: {name}")
    return m[0]


class V2712BackendTests(unittest.TestCase):
    def run_sh(self, script: str, *, env=None) -> subprocess.CompletedProcess:
        return subprocess.run(
            ["bash"],
            input=script,
            text=True,
            capture_output=True,
            timeout=20,
            env=env,
        )

    def test_flat_vless_validator_accepts_valid_and_rejects_malformed(self):
        good_flat = {
            "outbounds": [{
                "tag": "proxy",
                "protocol": "vless",
                "settings": {
                    "address": "vless.example.com",
                    "port": 443,
                    "id": "11111111-1111-4111-8111-111111111111",
                    "encryption": "none",
                    "flow": "xtls-rprx-vision",
                    "level": 0,
                },
                "streamSettings": {
                    "network": "tcp",
                    "security": "reality",
                    "realitySettings": {
                        "serverName": "www.microsoft.com",
                        "fingerprint": "chrome",
                        "publicKey": "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQ",
                        "shortId": "",
                    },
                },
            }]
        }
        bad_cases = {
            "missing_port": {
                "outbounds": [{"protocol": "vless", "settings": {"address": "a.example", "id": "u1"}}]
            },
            "float_port": {
                "outbounds": [{"protocol": "vless", "settings": {"address": "a.example", "port": 443.5, "id": "u1"}}]
            },
            "zero_port": {
                "outbounds": [{"protocol": "vless", "settings": {"address": "a.example", "port": 0, "id": "u1"}}]
            },
            "missing_id": {
                "outbounds": [{"protocol": "vless", "settings": {"address": "a.example", "port": 443}}]
            },
            "mixed_vnext_and_flat": {
                "outbounds": [{"protocol": "vless", "settings": {"vnext": [], "address": "a.example", "port": 443, "id": "u1"}}]
            },
            "ipv6_flat": {
                "outbounds": [{"protocol": "vless", "settings": {"address": "2001:db8::1", "port": 443, "id": "u1"}}]
            },
            "missing_sni_reality": {
                "outbounds": [{
                    "protocol": "vless",
                    "settings": {"address": "a.example", "port": 443, "id": "u1"},
                    "streamSettings": {"network": "tcp", "security": "reality", "realitySettings": {}},
                }]
            },
        }
        with tempfile.TemporaryDirectory() as tmp:
            p_good = Path(tmp) / "good.json"
            p_good.write_text(json.dumps(good_flat))
            res = self.run_sh(f""". {shlex.quote(str(XRAY_CFG_SH))}
ss_xray_validate_custom_outbounds {shlex.quote(str(p_good))}
printf 'RC=%s ERR=%s\\n' "$?" "$SS_XRAY_CUSTOM_ERR"
""")
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertIn("RC=0 ERR=", res.stdout)

            for name, payload in bad_cases.items():
                with self.subTest(bad=name):
                    p_bad = Path(tmp) / f"{name}.json"
                    p_bad.write_text(json.dumps(payload))
                    res = self.run_sh(f""". {shlex.quote(str(XRAY_CFG_SH))}
ss_xray_validate_custom_outbounds {shlex.quote(str(p_bad))}
printf 'RC=%s ERR=%s\\n' "$?" "$SS_XRAY_CUSTOM_ERR"
""")
                    self.assertEqual(res.returncode, 0, res.stderr)
                    self.assertIn("RC=1", res.stdout, res.stdout)

    def test_flat_vless_write_custom_vision_quic_auto_mux_strip_and_no_xudp_pollution(self):
        raw_flat = {
            "outbounds": [{
                "tag": "proxy",
                "protocol": "vless",
                "mux": {"enabled": True, "concurrency": 8},
                "settings": {
                    "address": "198.51.100.77",
                    "port": 8443,
                    "id": "11111111-1111-4111-8111-111111111111",
                    "encryption": "none",
                    "flow": "xtls-rprx-vision",
                    "level": 0,
                },
                "streamSettings": {
                    "network": "tcp",
                    "security": "reality",
                    "realitySettings": {
                        "serverName": "www.cloudflare.com",
                        "fingerprint": "none",
                        "publicKey": "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQ",
                        "shortId": "aa11",
                    },
                },
            }]
        }
        with tempfile.TemporaryDirectory() as tmp:
            raw_p = Path(tmp) / "raw.json"
            out_p = Path(tmp) / "v2ray.json"
            raw_p.write_text(json.dumps(raw_flat))
            res = self.run_sh(f""". {shlex.quote(str(XRAY_CFG_SH))}
ss_xray_is_plain_vision_config {shlex.quote(str(raw_p))}
printf 'PLAIN=%s\\n' "$?"
ss_xray_custom_quic_auto_eligible_stdin < {shlex.quote(str(raw_p))}
printf 'QELIG=%s\\n' "$?"
ss_xray_write_custom {shlex.quote(str(raw_p))} {shlex.quote(str(out_p))} 23456 1 1 '' 1 23461 23462
printf 'WRITE=%s\\n' "$?"
""")
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertIn("PLAIN=0", res.stdout)
            self.assertIn("QELIG=0", res.stdout)
            self.assertIn("WRITE=0", res.stdout)

            cfg = json.loads(out_p.read_text())
            self.assertEqual(len(cfg["outbounds"]), 2)
            primary, udp_ob = cfg["outbounds"][0], cfg["outbounds"][1]
            # Primary keeps flat layout, strips conflicting Mux, normalizes REALITY fp to chrome, never injects packetEncoding
            self.assertNotIn("mux", primary)
            self.assertNotIn("vnext", primary["settings"])
            self.assertNotIn("packetEncoding", primary["settings"])
            self.assertEqual(primary["settings"]["flow"], "xtls-rprx-vision")
            self.assertEqual(primary["streamSettings"]["realitySettings"]["fingerprint"], "chrome")
            # Derived agentout-udp upgrades flat settings.flow to -udp443 without vnext or packetEncoding
            self.assertEqual(udp_ob["tag"], "agentout-udp")
            self.assertNotIn("vnext", udp_ob["settings"])
            self.assertNotIn("packetEncoding", udp_ob["settings"])
            self.assertEqual(udp_ob["settings"]["flow"], "xtls-rprx-vision-udp443")

            # Verify mangle stat port jq and proc_status outbound summary jq handle flat VLESS cleanly
            ssconfig_src = SSCONFIG_SH.read_text()
            stat_jq = re.search(r"stat_ports=\$\(jq -r '([^']+)'", ssconfig_src)[1]
            stat_res = subprocess.run(["jq", "-r", stat_jq, str(out_p)], text=True, capture_output=True, timeout=10)
            self.assertEqual(stat_res.returncode, 0, stat_res.stderr)
            self.assertEqual(stat_res.stdout.strip(), "8443")

            proc_src = PROC_STATUS_SH.read_text()
            summary_jq = re.search(r'xsummary=\$\("\$xjq" -r \'\n(.*?)\n\t\t\t\' "\$xcfg"', proc_src, re.S)[1]
            sum_res = subprocess.run(["jq", "-r", summary_jq, str(out_p)], text=True, capture_output=True, timeout=10)
            self.assertEqual(sum_res.returncode, 0, sum_res.stderr)
            self.assertIn("protocol=[vless]", sum_res.stdout)
            self.assertIn("schema=[flat]", sum_res.stdout)
            self.assertIn("flow=[xtls-rprx-vision]", sum_res.stdout)
            self.assertIn("udp_flow=[xtls-rprx-vision-udp443]", sum_res.stdout)
            self.assertNotIn("packetEncoding=[", sum_res.stdout)

    def test_proc_status_xray_version_probe_fast_path(self):
        with tempfile.TemporaryDirectory() as tmp:
            tdir = Path(tmp)
            fake_bin = tdir / "bin"
            fake_bin.mkdir()
            db_file = tdir / "db.tsv"
            diag_log = Path("/tmp/ss_proc_status_probe_sentinel.log")
            fake_xray = tdir / "xray"
            fake_xray.write_text("#!/bin/sh\necho 'Xray 26.12.31 (Xray, Penetrates Everything.) Custom'\n")
            fake_xray.chmod(0o755)
            fake_dbus = fake_bin / "dbus"
            fake_dbus.write_text(f"""#!/bin/sh
DB={shlex.quote(str(db_file))}
touch "$DB"
case "$1" in
  get) awk -F= -v k="$2" '$1==k{{sub(/^[^=]*=/,""); print; exit}}' "$DB" ;;
  set)
    k="${{2%%=*}}"; v="${{2#*=}}"
    awk -F= -v k="$k" '$1!=k' "$DB" > "$DB.tmp"
    printf '%s=%s\\n' "$k" "$v" >> "$DB.tmp"
    mv -f "$DB.tmp" "$DB"
    ;;
  remove)
    awk -F= -v k="$2" '$1!=k' "$DB" > "$DB.tmp"
    mv -f "$DB.tmp" "$DB"
    ;;
esac
""")
            fake_dbus.chmod(0o755)
            db_file.write_text("ss_basic_enable=0\nss_xray_probe_req=1700000000-1\n")

            env = os.environ.copy()
            env["PATH"] = f"{fake_bin}:{env['PATH']}"
            env["SS_XRAY_BIN"] = str(fake_xray)
            res = subprocess.run(["sh", str(PROC_STATUS_SH)], text=True, capture_output=True, timeout=10, env=env)
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertEqual(res.stdout, "", "Fast probe must not emit diagnostic text")
            kv = dict(line.split("=", 1) for line in db_file.read_text().splitlines() if "=" in line)
            self.assertNotIn("ss_xray_probe_req", kv)
            self.assertEqual(kv["ss_basic_xray_version"], "26.12.31")
            self.assertEqual(kv["ss_runtime_xray_probe"], "v=1 req=1700000000-1 ver=26.12.31")

            # Missing binary reports ver=unknown without crashing or writing bad cache
            db_file.write_text("ss_basic_enable=0\nss_xray_probe_req=1700000000-2\n")
            env["SS_XRAY_BIN"] = str(tdir / "missing_xray")
            res2 = subprocess.run(["sh", str(PROC_STATUS_SH)], text=True, capture_output=True, timeout=10, env=env)
            self.assertEqual(res2.returncode, 0, res2.stderr)
            kv2 = dict(line.split("=", 1) for line in db_file.read_text().splitlines() if "=" in line)
            self.assertNotIn("ss_basic_xray_version", kv2)
            self.assertEqual(kv2["ss_runtime_xray_probe"], "v=1 req=1700000000-2 ver=unknown")
            self.assertFalse(diag_log.exists())

    def test_ss_versioncmp_fallback_and_delegation(self):
        # 1) POSIX awk fallback when firmware versioncmp is absent
        cases = [
            ("7.1", "7.2", "1"),
            ("7.2", "7.2", "0"),
            ("7.9.1", "7.2", "-1"),
            ("7.10", "7.2", "-1"),
            ("26.6.1", "26.12.22", "1"),
            ("26.12.22", "26.6.1", "-1"),
            ("2.14.1", "2.9.2", "-1"),
            ("v2.8.0", "2.8.1", "1"),
            ("5.5.1", "27.1.2", "1"),
            ("27.1.2", "5.5.1", "-1"),
            ("27.1.2", "27.1.2", "0"),
        ]
        checks = "\n".join(
            f'printf "%s:%s=%s\\n" {shlex.quote(a)} {shlex.quote(b)} "$(ss_versioncmp {shlex.quote(a)} {shlex.quote(b)})"'
            for a, b, _ in cases
        )
        res = self.run_sh(f""". {shlex.quote(str(COMPAT_SH))}
# Ensure versioncmp is not defined as a function or found in stripped test PATH
unset -f versioncmp 2>/dev/null || true
{checks}
""")
        self.assertEqual(res.returncode, 0, res.stderr)
        for a, b, expected in cases:
            self.assertIn(f"{a}:{b}={expected}", res.stdout)

        # 2) Delegates to firmware versioncmp when present
        res_del = self.run_sh(f""". {shlex.quote(str(COMPAT_SH))}
versioncmp(){{ printf 'DELEGATED:%s:%s\\n' "$1" "$2"; }}
ss_versioncmp 7.2 7.9.1
""")
        self.assertEqual(res_del.returncode, 0, res_del.stderr)
        self.assertEqual(res_del.stdout.strip(), "DELEGATED:7.2:7.9.1")

    def test_calendar_version_27_1_2_accepted_by_update_check(self):
        self.assertEqual(VERSION_FILE.read_text().strip(), "27.1.2")
        uc_src = UPDATE_CHECK_SH.read_text()
        script = (
            extract_fn(uc_src, "ss_parse_version")
            + "\n"
            + extract_fn(uc_src, "ss_compare_version")
            + '\nprintf "PARSED=%s\\n" "$(ss_parse_version v27.1.2)"'
            + '\nss_compare_version 5.5.1 27.1.2; printf "CMP_UP=%s\\n" "$?"'
            + '\nss_compare_version 27.1.2 27.1.2; printf "CMP_EQ=%s\\n" "$?"'
            + '\nss_compare_version 27.1.2 5.5.1; printf "CMP_DN=%s\\n" "$?"\n'
        )
        res = self.run_sh(script)
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("PARSED=27.1.2", res.stdout)
        self.assertIn("CMP_UP=2", res.stdout)
        self.assertIn("CMP_EQ=1", res.stdout)
        self.assertIn("CMP_DN=0", res.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
