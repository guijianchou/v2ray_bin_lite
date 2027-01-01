"""Update downloads default to local SOCKS unless the user explicitly disables it."""
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import textwrap
import unittest

import test_plugin_update as plugin


ROOT = Path(__file__).resolve().parents[1]
COMPAT = ROOT / "shadowsocks/scripts/ss_compat.sh"
UPDATE = ROOT / "shadowsocks/scripts/ss_update.sh"
RULES = ROOT / "shadowsocks/scripts/ss_rule_update.sh"
CORE = ROOT / "shadowsocks/scripts/ss_v2ray_xray.sh"
INSTALL = ROOT / "shadowsocks/install.sh"


def listening(port):
    sock = socket.socket()
    try:
        sock.bind(("127.0.0.1", port))
        sock.listen(1)
        return sock
    except OSError:
        sock.close()
        return None


class UpdateProxyDefaultTests(unittest.TestCase):
    def helper(self, value, listening_ok):
        script = textwrap.dedent(f"""\
            . "{COMPAT}"
            ss_basic_update_proxy={value!r}
            ss_tcp_listening() {{ return {0 if listening_ok else 1}; }}
            if ss_update_proxy_wanted; then echo wanted; else echo direct; fi
            if ss_update_proxy_ready; then echo ready; else echo down; fi
        """)
        result = subprocess.run(["/bin/sh", "-c", script], text=True, capture_output=True, check=True)
        return result.stdout.split()

    def test_proxy_first_is_always_wanted_regardless_of_legacy_dbus_value(self):
        self.assertEqual(self.helper("", True), ["wanted", "ready"])
        self.assertEqual(self.helper("1", False), ["wanted", "down"])
        self.assertEqual(self.helper("0", True), ["wanted", "ready"])

    def test_install_does_not_reset_update_proxy_to_direct(self):
        text = INSTALL.read_text(encoding="utf-8")
        self.assertNotIn("ss_basic_update_proxy=0", text)
        self.assertNotIn("ss_basic_update_proxy", text)

    def test_rule_and_core_updaters_use_the_shared_default(self):
        for path in (RULES, CORE, UPDATE):
            text = path.read_text(encoding="utf-8")
            self.assertIn("ss_update_proxy_wanted", text)
            self.assertIn("ss_fetch_proxy_first", text)
            self.assertIn("代理不可用，改用直连", text)
            self.assertNotIn('ss_basic_update_proxy" = 1', text)

    def run_plugin(self, proxy_value, listen):
        case = plugin.PluginUpdateTests()
        original = case.run_update

        def wrapped(scenario, **kwargs):
            # Reuse the plugin harness, then rerun with a dbus preference and listener.
            return original(scenario, **kwargs)

        case.run_update = wrapped
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            # The production updater reads dbus export. Provide that preference here
            # by running the existing harness after injecting environment through dbus.
            result, log, curl_log, installed, leftovers = self._run_with_dbus(case, folder, proxy_value, listen)
            return result, log, curl_log, installed, leftovers

    def _run_with_dbus(self, case, folder, proxy_value, listen):
        # Patch the dbus stub used by the plugin harness for this one invocation.
        original_write = plugin.write_exec

        def write_exec(path, content):
            if path.name == "dbus":
                export = "" if proxy_value is None else f"ss_basic_update_proxy={proxy_value}"
                content = "#!/bin/sh\n" + (f"printf '%s\\n' '{export}'\n" if export else "exit 0\n")
            if path.name == "curl":
                content = content.replace(
                    'out=""',
                    'printf \'ARGS %s\\n\' "$*" >> "' + str(path.parent.parent / "curl.log") + '"\n                out=""',
                    1,
                )
            original_write(path, content)

        plugin.write_exec = write_exec
        sock = listening(23456) if listen else None
        try:
            if listen and sock is None:
                self.skipTest("port 23456 is already in use")
            return case.run_update("same", local="5.4.7", remote="5.4.7")
        finally:
            plugin.write_exec = original_write
            if sock is not None:
                sock.close()

    def test_unset_proxy_uses_socks_when_23456_is_listening(self):
        result, log, curl_log, installed, leftovers = self.run_plugin(None, True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr + log)
        self.assertIn("127.0.0.1:23456", log)
        self.assertIn("--socks5-hostname 127.0.0.1:23456", curl_log)
        self.assertEqual(leftovers, [])

    def test_legacy_zero_still_prefers_local_socks_proxy_when_listening(self):
        result, log, curl_log, installed, leftovers = self.run_plugin("0", True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr + log)
        self.assertIn("127.0.0.1:23456", log)
        self.assertIn("--socks5-hostname 127.0.0.1:23456", curl_log)

    def test_unavailable_proxy_falls_back_to_direct_download(self):
        result, log, curl_log, installed, leftovers = self.run_plugin(None, False)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr + log)
        self.assertIn("代理不可用，改用直连", log)
        self.assertNotIn("--socks5-hostname", curl_log)


if __name__ == "__main__":
    unittest.main()
