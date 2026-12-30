"""BusyBox ash robustness for Xray helpers, missing nvram/dbus values, and apply lock."""
from pathlib import Path
import shlex
import subprocess
import tempfile
import unittest

from xray_udp_support import HELPER, ROOT


LIFECYCLE = ROOT / "shadowsocks/scripts/ss_lifecycle.sh"


class AshApplyRobustnessTests(unittest.TestCase):
    def ash(self, script, timeout=10):
        return subprocess.run(["busybox", "ash", "-c", script], text=True,
                              capture_output=True, timeout=timeout)

    def test_xray_trim_and_reality_validation_under_busybox_ash(self):
        script = f'''
. {shlex.quote(str(HELPER))}
echo_date(){{ echo "$*" >&2; }}
[ "$(ss_xray_trim "  abc  ")" = abc ] || exit 11
ss_basic_type=3
SS2022=N
ss_basic_v2ray_use_json=0
ss_basic_v2ray_protocol=vless
ss_basic_server="node.example"
ss_basic_port="443"
ss_basic_v2ray_uuid="11111111-1111-4111-8111-111111111111"
ss_basic_v2ray_network=tcp
ss_basic_v2ray_network_security=reality
ss_basic_v2ray_headtype_tcp=none
ss_basic_v2ray_network_tlshost="www.apple.com"
ss_basic_fingerprint=chrome
ss_basic_xray_publicKey="AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
ss_basic_xray_shortId="a1b2"
ss_basic_v2ray_network_flow="xtls-rprx-vision"
ss_xray_quic_auto_eligible || exit 12
ss_basic_xray_publicKey=""
ss_xray_outbounds vless >/dev/null 2>&1 && exit 13
exit 0
'''
        result = self.ash(script)
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)

    def test_special_characters_in_sni_are_preserved_or_rejected_cleanly(self):
        script = f'''
. {shlex.quote(str(HELPER))}
echo_date(){{ echo "$*" >&2; }}
ss_basic_server='node.example'
ss_basic_port=443
ss_basic_v2ray_uuid='11111111-1111-4111-8111-111111111111'
ss_basic_v2ray_network=tcp
ss_basic_v2ray_network_security=reality
ss_basic_v2ray_headtype_tcp=none
ss_basic_v2ray_network_tlshost='www.apple.com;id'
ss_basic_fingerprint=chrome
ss_basic_xray_publicKey='AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
ss_basic_xray_shortId='a1b2'
ss_basic_v2ray_network_flow='xtls-rprx-vision'
ss_xray_outbounds vless
'''
        result = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=10)
        # Generator currently interpolates through jq --arg, so the odd SNI is kept as data.
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("www.apple.com;id", result.stdout)

    def test_lifecycle_lock_serializes_under_busybox_ash(self):
        with tempfile.TemporaryDirectory() as tmp:
            lock = Path(tmp) / "koolss.lock"
            events = Path(tmp) / "events"
            worker = f'''
. {shlex.quote(str(LIFECYCLE))}
LOCK_FILE={shlex.quote(str(lock))}
ss_lifecycle_lock || exit 1
printf 'ENTER\\n' >> {shlex.quote(str(events))}
sleep 0.2
printf 'LEAVE\\n' >> {shlex.quote(str(events))}
ss_lifecycle_unlock
'''
            procs = [subprocess.Popen(["busybox", "ash", "-c", worker]) for _ in range(3)]
            for proc in procs:
                self.assertEqual(proc.wait(timeout=10), 0)
            active = 0
            peak = 0
            for line in events.read_text().splitlines():
                active += 1 if line == "ENTER" else -1
                peak = max(peak, active)
            self.assertEqual(peak, 1)
            self.assertEqual(active, 0)

    def test_missing_nvram_lan_ip_does_not_crash_prefix_generation(self):
        script = r'''
nvram(){ return 0; }
lan_ipaddr=$(nvram get lan_ipaddr)
ip_prefix_hex=`echo "$lan_ipaddr" | awk -F "." '{printf ("0x%02x", $1)} {printf ("%02x", $2)} {printf ("%02x", $3)} {printf ("00/0xffffff00\n")}'`
printf 'PREFIX=%s\n' "$ip_prefix_hex"
'''
        result = self.ash(script)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("PREFIX=", result.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
