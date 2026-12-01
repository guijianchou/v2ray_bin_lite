"""Decode/import regressions with the koolbox base64 command deliberately broken.

The production shell functions use the existing base64_decode interface. Its
implementation is mocked by host base64; this is not an ARM/uClibc runtime test.
"""

import base64
import json
from pathlib import Path
import re
import shlex
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "shadowsocks/scripts/ss_online_update.sh").read_text()
MOCKS = r'''
echo_date(){ :; }
base64(){ echo 'koolbox: libptcsrv.so unavailable' >&2; return 127; }
base64_decode(){ command base64 --decode; }
base64_encode(){ command base64 --wrap=0; }
'''


def function(name):
    return re.search(r"(?ms)^" + re.escape(name) + r"\(\)\s*\{.*?^\}", SOURCE)[0]


class SubscriptionDecodeTests(unittest.TestCase):
    def decode(self, encoded):
        return subprocess.run(
            ["bash", "-c", MOCKS + function("base64decode_link") + '\nbase64decode_link "$1"', "test", encoded],
            capture_output=True, timeout=10,
        )

    def test_standard_and_urlsafe_with_or_without_padding(self):
        for payload in (b"a", b"ab", b"abc", b"\xfb\xff\xef", '节点与密码'.encode()):
            for encode in (base64.b64encode, base64.urlsafe_b64encode):
                for padded in (True, False):
                    encoded = encode(payload).decode()
                    if not padded:
                        encoded = encoded.rstrip("=")
                    with self.subTest(payload=payload, encoded=encoded):
                        result = self.decode(encoded)
                        self.assertEqual(result.returncode, 0, result.stderr)
                        self.assertEqual(result.stderr, b"")
                        self.assertEqual(result.stdout, payload)

    def test_wrapped_subscription_whitespace_is_normalized_before_padding(self):
        payload = b"vmess://encoded-node\nss://second-node"
        encoded = base64.urlsafe_b64encode(payload).decode().rstrip("=")
        wrapped = " \t" + " \r\n".join(encoded[i:i + 7] for i in range(0, len(encoded), 7)) + "\n"
        result = self.decode(wrapped)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, payload)
        self.assertEqual(result.stderr, b"")

    def test_impossible_base64_length_is_rejected(self):
        result = self.decode("a")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, b"")

    def test_vmess_import_parses_node_when_koolbox_cannot_run(self):
        payload = {
            "v": "2", "ps": "节点A", "add": "proxy.example.test", "port": "443",
            "id": "00000000-0000-0000-0000-000000000001", "aid": "0", "net": "ws",
            "type": "none", "host": "tls.example.test", "path": "/socket", "tls": "tls",
        }
        encoded = base64.urlsafe_b64encode(json.dumps(payload, ensure_ascii=False).encode()).decode().rstrip("=")
        with tempfile.TemporaryDirectory() as temporary:
            source = MOCKS + function("base64decode_link") + "\n" + function("get_vmess_config")
            source = source.replace("/tmp/", temporary + "/")
            source += f'\nget_vmess_config {shlex.quote(encoded)} test-group\nstatus=$?\n'
            source += 'printf "STATUS=%s\\nSERVER=%s\\nNAME=%s\\nPATH=%s\\n" "$status" "$v2ray_add" "$v2ray_ps" "$v2ray_path"\n'
            result = subprocess.run(["bash"], input=source, capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, "")
        self.assertIn("STATUS=0", result.stdout)
        self.assertIn("SERVER=proxy.example.test", result.stdout)
        self.assertIn("NAME=节点A", result.stdout)
        self.assertIn("PATH=/socket", result.stdout)


if __name__ == "__main__":
    unittest.main()
