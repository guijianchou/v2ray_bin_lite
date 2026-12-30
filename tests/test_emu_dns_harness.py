"""Lightweight checks for the ChinaDNS-NG ARM emulation harness.

The full qemu-system-arm matrix is manual: tests/emu/run.sh
"""
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
SSCONFIG = ROOT / "shadowsocks" / "ss" / "ssconfig.sh"
EMU = ROOT / "tests" / "emu"


class EmuHarnessTests(unittest.TestCase):
    def test_ssconfig_chinadns_ng_argv_is_unchanged(self):
        text = SSCONFIG.read_text(encoding="utf-8", errors="replace")
        self.assertIn(
            'chinadns-ng -N -l "$DNSF_PORT" -c "$CDN#$DNSC_PORT" -t 127.0.0.1#1055 -g /tmp/gfwlist.txt -m /koolshare/ss/rules/cdn.txt -M',
            text,
        )
        self.assertIn(
            'dns2socks 127.0.0.1:23456 "${ss_dns2socks_user:-8.8.8.8:53}" "127.0.0.1:$DNSF_PORT"',
            text,
        )

    def test_guest_launcher_reuses_packaged_flags(self):
        launch = (EMU / "guest" / "launch_stack.sh").read_text(encoding="utf-8")
        self.assertIn('chinadns-ng -N -l "$DNSF_PORT" -c "$CDN#$DNSC_PORT" -t 127.0.0.1#1055', launch)
        self.assertIn("-g /tmp/gfwlist.txt -m /koolshare/ss/rules/cdn.txt -M", launch)
        self.assertIn('dns2socks 127.0.0.1:23456 "$FOREIGN_DNS" "127.0.0.1:$DNSF_PORT"', launch)

    def test_one_click_runner_and_docs_exist(self):
        self.assertTrue((EMU / "run.sh").is_file())
        self.assertTrue((EMU / "setup.sh").is_file())
        docs = (ROOT / "docs" / "testing.md").read_text(encoding="utf-8")
        self.assertIn("tests/emu/run.sh", docs)


if __name__ == "__main__":
    unittest.main()
