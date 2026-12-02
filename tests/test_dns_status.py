"""Exercise active DNS status reporting with supported and retired node types.

Process lookups and version output are mocked; no router or real DBus is used.
"""
from pathlib import Path
import re
import shlex
import subprocess
import unittest


ROOT = Path(__file__).resolve().parents[1]
STATUS = (ROOT / "shadowsocks/scripts/ss_proc_status.sh").read_text()
CONFIG = (ROOT / "shadowsocks/ss/ssconfig.sh").read_text()


def function(source, name):
    match = re.search(r"(?ms)^" + re.escape(name) + r"\(\)\s*\{.*?^\}", source)
    if not match:
        raise AssertionError(f"Missing production function: {name}")
    return match[0]


class DnsStatusTests(unittest.TestCase):
    def status(self, node_type, marker, rss_protocol=""):
        # Stop after the production process-status section, before all firewall
        # and filesystem diagnostics. Process lookups and version output are mocked.
        fragment, _ = function(STATUS, "check_status").split('\n\techo ③ 检测 iptables 工作状态：', 1)
        fragment += "\n}"
        script = function(STATUS, "get_status_node_type") + "\n"
        script += function(STATUS, "get_mode_name") + "\n" + function(STATUS, "get_dns_name") + "\n"
        script += r'''
pidof(){ echo 123; }
ps(){ :; }
dbus(){ :; }
echo_version(){ :; }
ss_foreign_dns=3
ss_dns_china=13
ss_basic_mode=2
'''
        for key, value in {"ss_basic_type": node_type, "ss_basic_koolgame_udp": marker,
                           "ss_basic_rss_protocol": rss_protocol}.items():
            script += f"{key}={shlex.quote(value)}\n"
        script += fragment + "\ncheck_status\n"
        result = subprocess.run(["bash"], input=script, capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, "")
        return result.stdout

    def test_supported_current_types_ignore_stale_koolgame_flags(self):
        for node_type in ("0", "1", "3", "4", "5"):
            for marker in ("", "0", "1"):
                with self.subTest(node_type=node_type, marker=marker):
                    output = self.status(node_type, marker)
                    self.assertRegex(output, r"dns2socks\s+工作中")
                    self.assertRegex(output, r"SmartDNS\s+工作中")
                    self.assertNotIn("已废弃", output)

    def test_retired_legacy_and_invalid_types_do_not_claim_proxy_dns_running(self):
        for node_type, marker in (("2", ""), ("2", "1"), ("", "1"), ("99", "1")):
            with self.subTest(node_type=node_type, marker=marker):
                output = self.status(node_type, marker)
                self.assertNotRegex(output, r"(?:dns2socks|SmartDNS)\s+工作中")
                if node_type != "99":
                    self.assertIn("已废弃", output)
                self.assertRegex(output, r"dnsmasq\s+工作中")

    def test_legacy_ssr_identity_has_same_precedence_as_startup(self):
        output = self.status("", "1", rss_protocol="auth_aes128_md5")
        self.assertIn("正在使用SSR-libev", output)
        self.assertRegex(output, r"dns2socks\s+工作中")

    def test_dns_eight_is_named_as_direct_dns_in_startup_and_status(self):
        for source in (CONFIG, STATUS):
            result = subprocess.run(["bash"], input=function(source, "get_dns_name") + "\nget_dns_name 8\n",
                                    capture_output=True, text=True, timeout=5)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.strip(), "直连 DNS（回国模式）")


if __name__ == "__main__":
    unittest.main(verbosity=2)
