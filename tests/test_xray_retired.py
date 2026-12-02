"""Retired aggregate signatures and webtest early-return regressions (Linux/WSL).

Production shell helpers and webtest functions run with temporary files and mocked
router/core commands. No router settings, firewall rules or saved nodes are changed.
"""

import base64
import json
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / "shadowsocks/scripts/ss_xray_config.sh"
WEBTEST = (ROOT / "shadowsocks/scripts/ss_webtest.sh").read_text()


def function(name):
    return re.search(r"(?ms)^" + re.escape(name) + r"\(\)\s*\{.*?^\}", WEBTEST)[0]


class RetiredAggregateSignature(unittest.TestCase):
    shell_prefix = ""

    def retired(self, custom):
        payload = custom if isinstance(custom, str) else json.dumps(custom)
        result = subprocess.run(
            ["bash", "-c", self.shell_prefix + '. "$1"; ss_xray_is_retired_aggregate', "test", str(HELPER)],
            input=payload, capture_output=True, text=True, timeout=10,
        )
        self.assertEqual(result.stdout, "")
        self.assertEqual(result.stderr, "")
        if not isinstance(custom, str):
            self.assertIn(result.returncode, (0, 1), "jq must evaluate valid JSON without runtime errors")
        return result.returncode == 0

    def test_current_legacy_generator_metadata_is_rejected(self):
        custom = {"outbounds": [
            {"tag": "xagg_meta", "protocol": "blackhole", "settings": {"strategy": "leastPing"}},
            {"tag": "xagg_1", "protocol": "trojan"},
            {"tag": "xagg_2", "protocol": "vless"},
        ]}
        self.assertTrue(self.retired(custom))

    def test_older_numbered_outbounds_without_metadata_are_rejected(self):
        self.assertTrue(self.retired({"outbounds": [{"tag": "xagg_1", "protocol": "vmess"}]}))
        self.assertTrue(self.retired({"outbound": {"tag": "xagg_12", "protocol": "vless"}}))

    def test_tag_match_is_exact_and_does_not_reject_normal_blackholes(self):
        for tag in ("block", "xagg_custom", "xagg_meta_backup", "prefix_xagg_1", "xagg_1_suffix", "XAGG_1", "",
                    "xagg_", "xagg_-1", "xagg_1.5", "xagg_1e2", "xagg_\u0661", "xagg_1\n"):
            with self.subTest(tag=tag):
                self.assertFalse(self.retired({"outbounds": [{"tag": tag, "protocol": "blackhole"}]}))

    def test_reserved_tag_is_found_after_other_outbounds(self):
        self.assertTrue(self.retired({"outbounds": [
            {"tag": "normal", "protocol": "freedom"}, {"tag": "xagg_meta", "protocol": "blackhole"},
        ]}))

    def test_other_custom_json_is_not_classified_as_legacy(self):
        for custom in ({"outbound": {"protocol": "freedom"}}, {"outbounds": [{"protocol": "blackhole"}]},
                       {"outbounds": [{"tag": 5}, {"tag": None}]}, {}, None, "{broken"):
            with self.subTest(custom=custom):
                self.assertFalse(self.retired(custom))


class PackagedJqRetiredAggregateSignature(RetiredAggregateSignature):
    """Run the same behavior against the firmware jq when ARM emulation exists."""

    @classmethod
    def setUpClass(cls):
        emulator = shutil.which("qemu-arm")
        binary = ROOT / "shadowsocks/bin/jq"
        if not emulator or not binary.is_file():
            raise unittest.SkipTest("packaged ARM jq requires qemu-arm and the package binary")
        probe = subprocess.run([emulator, str(binary), "--version"], capture_output=True, text=True, timeout=10)
        if probe.returncode != 0:
            raise unittest.SkipTest("packaged ARM jq cannot run: " + probe.stderr.strip())
        cls.shell_prefix = f'jq(){{ command {shlex.quote(emulator)} {shlex.quote(str(binary))} "$@"; }}\n'


class WebtestRetirement(unittest.TestCase):
    def test_retired_config_cannot_start_core_or_reuse_previous_config(self):
        custom = {"outbounds": [
            {"tag": "xagg_meta", "protocol": "blackhole", "settings": {"strategy": "leastPing"}},
            {"tag": "xagg_1", "protocol": "freedom"},
        ]}
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            (folder / "tmp_v2ray.json").write_text('{"outbounds":[{"protocol":"freedom"}]}')
            shell_functions = "\n".join(function(n) for n in (
                "create_v2ray_json", "ss_webtest_node_record", "ss_webtest_publish",
                "ss_webtest_stop_core", "ss_webtest_launch", "start_webtest",
            ))
            encoded = base64.b64encode(json.dumps(custom).encode()).decode()
            script = f'. {shlex.quote(str(HELPER))}\n' + shell_functions + r'''
echo_date(){ :; }
base64_decode(){ base64 -d; }
base64_encode(){ base64 | tr -d '\n'; }
dbus(){
    case "$1:$2" in
        get:ssconf_basic_server_1) echo 127.0.0.1 ;;
        get:ssconf_basic_port_1) echo 443 ;;
        get:ssconf_basic_type_1) echo 3 ;;
        get:ssconf_basic_mode_1) echo 2 ;;
        get:ssconf_basic_v2ray_use_json_1) echo 1 ;;
        get:ssconf_basic_v2ray_json_1) printf '%s' "$JSON_ENC" ;;
        list:ssconf_basic)
            printf 'ssconf_basic_server_1=127.0.0.1\nssconf_basic_port_1=443\nssconf_basic_type_1=3\nssconf_basic_mode_1=2\nssconf_basic_v2ray_use_json_1=1\nssconf_basic_v2ray_json_1=%s\n' "$JSON_ENC" ;;
        set:*) printf '%s\n' "$2" >> "$RESULT" ;;
    esac
    return 0
}
ss_config_get(){ dbus get "$1"; }
ss_config_list(){ dbus list "$1"; }
xray(){ echo core-started >> "$STARTED"; }
speed_test_curl(){ echo curl-started >> "$STARTED"; }
ss_wait_core_ready(){ return 0; }
ss_process_start_time(){ echo 100; }
sleep(){ :; }
nu=1
'''
            script += f"SS_WEBTEST_DIR={shlex.quote(temporary)}\n"
            script += f"RESULT={shlex.quote(str(folder / 'result'))}\n"
            script += f"STARTED={shlex.quote(str(folder / 'started'))}\n"
            script += f"JSON_ENC={shlex.quote(encoded)}\nstart_webtest\n"
            result = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=10)
            self.assertNotEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stderr, "")
            self.assertIn("ssconf_basic_webtest_1=failed", (folder / "result").read_text().splitlines())
            self.assertFalse((folder / "started").exists())
            self.assertFalse((folder / "tmp_v2ray.json").exists())
            self.assertFalse((folder / "tmp_user.json").exists())


if __name__ == "__main__":
    unittest.main()
