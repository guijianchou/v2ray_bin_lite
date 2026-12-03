"""Run on Linux/WSL: real proc socket checks and custom JSON generation regressions."""
import base64
import json
from pathlib import Path
import re
import shlex
import socket
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / "shadowsocks/scripts/ss_socket.sh"


class SocketChecks(unittest.TestCase):
    def check_port(self, port):
        result = subprocess.run(
            ["bash", "-c", '. "$1"; ss_tcp_listening "$2"', "test", str(HELPER), str(port)],
            capture_output=True, text=True,
        )
        self.assertEqual(result.stderr, "")
        return result.returncode == 0

    def test_ipv4_listener_and_closed_port(self):
        with socket.socket() as listener:
            listener.bind(("127.0.0.1", 0))
            port = listener.getsockname()[1]
            self.assertFalse(self.check_port(port))
            listener.listen()
            self.assertTrue(self.check_port(port))
        self.assertFalse(self.check_port(port))

    def test_ipv6_listener(self):
        with socket.socket(socket.AF_INET6) as listener:
            try:
                listener.bind(("::1", 0))
            except OSError:
                self.skipTest("IPv6 unavailable")
            listener.listen()
            self.assertTrue(self.check_port(listener.getsockname()[1]))

    def test_established_connection_is_not_a_listener(self):
        with socket.socket() as listener, socket.socket() as client:
            listener.bind(("127.0.0.1", 0))
            listener.listen()
            client.connect(listener.getsockname())
            peer, _ = listener.accept()
            with peer:
                self.assertFalse(self.check_port(client.getsockname()[1]))

    def test_invalid_ports(self):
        for port in ("", "0", "00022", "65536", "22,2222", "22;true", "x", "9" * 100):
            with self.subTest(port=port):
                self.assertFalse(self.check_port(port))


class WebtestJson(unittest.TestCase):
    def test_custom_outbounds_match_runtime_contract_and_drop_top_level_overrides(self):
        source = (ROOT / "shadowsocks/scripts/ss_webtest.sh").read_text()
        function = re.search(r"^create_v2ray_json\(\)\{.*?^\}", source, re.M | re.S)[0]
        for label, custom, expected_outbounds in (
            (
                "outbounds_array",
                {
                    "outbounds": [{"tag": "proxy", "protocol": "freedom"}],
                    "routing": {"rules": [{"type": "field", "network": "tcp", "outboundTag": "proxy"}]},
                    "dns": {"servers": ["8.8.8.8"]},
                },
                [{"tag": "proxy", "protocol": "freedom"}],
            ),
            (
                "legacy_single_outbound",
                {
                    "outbound": {"tag": "legacy", "protocol": "freedom"},
                    "routing": {"domainStrategy": "AsIs"},
                },
                [{"tag": "legacy", "protocol": "freedom"}],
            ),
        ):
            with self.subTest(case=label), tempfile.TemporaryDirectory() as temporary:
                encoded = base64.b64encode(json.dumps(custom).encode()).decode()
                script = (
                    f'. {shlex.quote(str(ROOT / "shadowsocks/scripts/ss_xray_config.sh"))};\n'
                    'echo_date(){ :; }; base64_decode(){ base64 -d; };\n'
                    'ss_config_get(){ eval \'printf %s "${\'"$1"\'-}"\'; };\n'
                    f'SS_WEBTEST_DIR={shlex.quote(temporary)}; nu=1; ssconf_basic_v2ray_use_json_1=1;\n'
                    f'ssconf_basic_v2ray_json_1={shlex.quote(encoded)};\n'
                    + function + '\ncreate_v2ray_json\n'
                )
                result = subprocess.run(["bash", "-c", script], capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, result.stderr)
                output = json.loads((Path(temporary) / "tmp_v2ray.json").read_text())
                self.assertEqual(output["outbounds"], expected_outbounds)
                self.assertEqual(output["inbounds"][0]["port"], 23458)
                self.assertEqual(output["inbounds"][0]["listen"], "127.0.0.1")
                self.assertNotIn("routing", output)
                self.assertNotIn("dns", output)
                self.assertNotIn("observatory", output)


if __name__ == "__main__":
    unittest.main()
