"""Xray 5.4.6 effective-outbound regressions (Linux/WSL).

Run real shell helpers and, when available, packaged ARM jq/Xray under qemu-arm.
Router DBus and firewall commands use test_routing's isolated mocks; no network
requests, production workers or host firewall changes are performed.
"""

import base64
import copy
import json
from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile
import unittest

import test_routing as routing


ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / "shadowsocks/scripts/ss_xray_config.sh"


def vision(flow="xtls-rprx-vision", tag="proxy"):
    return {
        "tag": tag, "protocol": "vless",
        "settings": {"vnext": [{
            "address": "127.0.0.1", "port": 443,
            "users": [{"id": "11111111-1111-4111-8111-111111111111",
                       "encryption": "none", "flow": flow}],
        }]},
        "streamSettings": {
            "network": "tcp", "security": "reality",
            "realitySettings": {"serverName": "www.google.com", "fingerprint": "chrome",
                                "publicKey": "A" * 43, "shortId": ""},
        },
    }


class EffectiveOutbounds(unittest.TestCase):
    jq_prefix = ""
    core_command = None

    def detect(self, config):
        with tempfile.TemporaryDirectory() as tmp:
            raw = Path(tmp) / "raw.json"
            raw.write_text(json.dumps(config))
            script = self.jq_prefix + f'''
. {shlex.quote(str(HELPER))}
ss_xray_extract_outbounds {shlex.quote(str(raw))}
printf 'extract=%s\n' "$?"
ss_xray_is_plain_vision_stdin < {shlex.quote(str(raw))}
printf 'plain=%s\n' "$?"
ss_xray_custom_quic_auto_eligible_stdin < {shlex.quote(str(raw))}
printf 'eligible=%s\n' "$?"
'''
            result = subprocess.run(["/bin/sh"], input=script, text=True,
                                    capture_output=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, "")
        lines = result.stdout.splitlines()
        status = dict(line.split("=", 1) for line in lines[-3:])
        normalized = json.loads(lines[0]) if status["extract"] == "0" else None
        return normalized, status

    def compile_runtime(self, config, auto):
        with tempfile.TemporaryDirectory() as tmp:
            raw = Path(tmp) / "raw.json"
            generated = Path(tmp) / "generated.json"
            raw.write_text(json.dumps(config))
            encoded = base64.b64encode(json.dumps(config).encode()).decode()
            body = self.jq_prefix + f'''
base64_decode(){{ base64 -d; }}
ss_basic_type=3
ss_basic_v2ray_use_json=1
ss_basic_mode=2
ss_basic_dns_hijack=1
ss_basic_quic_auto={auto}
ss_basic_udp_sync=2
ss_basic_v2ray_json={shlex.quote(encoded)}
initialize_runtime
printf 'ACTIVE=%s VISION=%s ORIG=%s\n' "$SS_QUIC_AUTO_ACTIVE" "$SS_VISION_NO_UDP443" "$SS_VISION_ORIG_PLAIN"
ss_xray_write_custom {shlex.quote(str(raw))} {shlex.quote(str(generated))} 23456 1 "$mangle" '' "$SS_QUIC_AUTO_ACTIVE" "$SS_QUIC_PROBE_PORT1" "$SS_QUIC_PROBE_PORT2" || exit 21
apply_nat_rules || exit 22
'''
            output, log = routing.run_shell(body, values={
                "ss_acl_default_port": "all", "ip_prefix_hex": "0xc0a80100/0xffffff00",
            })
            effective = json.loads(generated.read_text())
            if self.core_command:
                result = subprocess.run(self.core_command + ["run", "-test", "-config=" + str(generated)],
                                        capture_output=True, text=True, timeout=15)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn("Configuration OK", result.stdout)
        rules = [line for line in log.splitlines() if line.startswith("iptables ")]
        return output.strip(), effective, rules

    def test_empty_array_legacy_matches_effective_array_auto_and_static(self):
        primary = vision()
        for auto in (0, 1):
            with self.subTest(auto=auto):
                legacy = self.compile_runtime({"outbounds": [], "outbound": primary}, auto)
                normal = self.compile_runtime({"outbounds": [primary]}, auto)
                self.assertEqual(legacy, normal)
                state, config, rules = legacy
                self.assertEqual(state, f"ACTIVE={auto} VISION={1 - auto} ORIG=1")
                generated_primary = json.loads(json.dumps(config["outbounds"][0]))
                self.assertNotIn("packetEncoding", generated_primary["settings"])
                expected = json.loads(json.dumps(primary))
                vnext = expected["settings"].pop("vnext")[0]
                expected["settings"] = {"address": vnext["address"], "port": vnext["port"],
                                        **vnext["users"][0]}
                self.assertEqual(generated_primary, expected)
                if auto:
                    self.assertEqual(config["outbounds"][1]["settings"]["flow"],
                                     "xtls-rprx-vision-udp443")
                    self.assertEqual(config["routing"]["rules"][0]["outboundTag"], "agentout-udp")
                    self.assertTrue(any("--dport 443 -j RETURN" in line and "-t mangle " in line
                                        for line in rules))
                else:
                    self.assertEqual(len(config["outbounds"]), 1)
                    udp_enabled = any(i["tag"] == "in-tproxy" for i in config["inbounds"])
                    self.assertTrue(not udp_enabled or any(
                        "-t mangle " in line and "--dport 443 -j RETURN" in line for line in rules))

    def test_legacy_fallback_and_nonempty_array_precedence(self):
        primary = vision()
        for custom in ({"outbound": primary}, {"outbounds": None, "outbound": primary},
                       {"outbounds": {}, "outbound": primary}):
            with self.subTest(custom=custom):
                normalized, status = self.detect(custom)
                self.assertEqual(normalized, [primary])
                self.assertEqual(status, {"extract": "0", "plain": "0", "eligible": "0"})
        suffix = vision("xtls-rprx-vision-udp443")
        normalized, status = self.detect({"outbounds": [suffix], "outbound": primary})
        self.assertEqual(normalized, [suffix])
        self.assertEqual(status, {"extract": "0", "plain": "1", "eligible": "0"})

    def test_actual_first_outbound_is_not_selected_by_fragment_tag(self):
        primary = vision()
        fragment = {"tag": "fragment", "protocol": "freedom"}
        for outs, plain, eligible in (([fragment, primary], "1", "1"),
                                      ([primary, fragment], "0", "0"),
                                      ([vision(tag="fragment")], "0", "0")):
            with self.subTest(outbounds=outs):
                normalized, status = self.detect({"outbounds": outs, "outbound": primary})
                self.assertEqual(normalized, outs)
                self.assertEqual(status["plain"], plain)
                self.assertEqual(status["eligible"], eligible)

    def test_invalid_or_missing_effective_outbounds_fail_detection(self):
        for custom in ({}, None, {"outbounds": []}, {"outbound": []}):
            with self.subTest(custom=custom):
                normalized, status = self.detect(custom)
                self.assertIsNone(normalized)
                self.assertNotEqual(status["extract"], "0")
                self.assertEqual(status["plain"], "1")
                self.assertEqual(status["eligible"], "1")

    def test_legacy_fallback_preserves_quic_eligibility_rejections(self):
        multiple = vision()
        multiple["settings"]["vnext"][0]["users"].append(
            copy.deepcopy(multiple["settings"]))
        for primary in (vision(tag="agentout-udp"), multiple):
            with self.subTest(primary=primary):
                normalized, status = self.detect({"outbounds": [], "outbound": primary})
                self.assertEqual(normalized, [primary])
                self.assertEqual(status["plain"], "0")
                self.assertEqual(status["eligible"], "1")


class PackagedArmEffectiveOutbounds(EffectiveOutbounds):
    @classmethod
    def setUpClass(cls):
        emulator = shutil.which("qemu-arm")
        jq_binary = ROOT / "shadowsocks/bin/jq"
        xray_binary = ROOT / "shadowsocks/bin/xray"
        if not emulator or not jq_binary.is_file() or not xray_binary.is_file():
            raise unittest.SkipTest("packaged ARM jq/Xray require qemu-arm and package binaries")
        cls.jq_prefix = f'jq(){{ {shlex.quote(emulator)} {shlex.quote(str(jq_binary))} "$@"; }}\n'
        cls.core_command = [emulator, str(xray_binary)]


if __name__ == "__main__":
    unittest.main(verbosity=2)
