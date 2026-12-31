"""DNS generation on the Xray path: 大陆白名单 foreign-first plan and scheme fallbacks."""
from pathlib import Path
import os
import stat
import subprocess
import tempfile
import textwrap
import unittest

from xray_udp_support import HY2_DUMP, ROOT, XRAY_DUMP


POSTCONF = ROOT / "shadowsocks/ss/rules/dnsmasq.postconf"


def write_exec(path, content):
    path.write_text(content, encoding="utf-8")
    path.chmod(path.stat().st_mode | stat.S_IEXEC)


class DnsXrayPathTests(unittest.TestCase):
    def run_postconf(self, *, mode="2", dns_china="2", dns_china_user="", direct="8.8.8.8#53"):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            etc = root / "etc"
            jffs = root / "jffs"
            ks = root / "koolshare"
            tools = root / "bin"
            for path in (etc, jffs / "configs", ks / "ss/rules", tools):
                path.mkdir(parents=True)
            (etc / "dnsmasq.conf").write_text("no-poll\ncache-size=1500\n", encoding="utf-8")
            (ks / "ss/rules/chnroute.txt").write_text("1.0.1.0/24\n", encoding="utf-8")
            write_exec(tools / "helper.sh", "#!/bin/sh\n")
            write_exec(tools / "dbus", textwrap.dedent(f"""\
                #!/bin/sh
                case "$1:$2" in
                  get:ss_basic_mode) echo {mode} ;;
                  get:ss_dns_china) echo {dns_china} ;;
                  get:ss_dns_china_user) echo {dns_china_user} ;;
                  get:ss_direct_user) echo {direct} ;;
                  list:ss_acl_mode_) ;;
                  set:*) ;;
                esac
            """))
            write_exec(tools / "nvram", textwrap.dedent("""\
                #!/bin/sh
                [ "$1" = get ] && [ "$2" = wan0_dns ] && echo "223.5.5.5 223.6.6.6"
            """))
            write_exec(tools / "logger", "#!/bin/sh\nexit 0\n")
            script = POSTCONF.read_text(encoding="utf-8")
            script = script.replace("source /usr/sbin/helper.sh", f". {tools / 'helper.sh'}")
            script = script.replace("/etc/dnsmasq.conf", str(etc / "dnsmasq.conf"))
            script = script.replace("/koolshare/ss/rules/chnroute.txt", str(ks / "ss/rules/chnroute.txt"))
            # Provide Merlin pc_* helpers used by the production postconf.
            script = textwrap.dedent("""\
                pc_replace(){ sed -i "s|$1|$2|" "$3"; }
                pc_insert(){ grep -qF "$2" "$3" || sed -i "/$1/a $2" "$3"; }
            """) + script
            conf = root / "postconf.sh"
            conf.write_text(script, encoding="utf-8")
            env = dict(os.environ, PATH=f"{tools}:{os.environ['PATH']}")
            shell = ["busybox", "ash"] if Path("/bin/busybox").exists() or __import__("shutil").which("busybox") else ["bash"]
            result = subprocess.run(shell + [str(conf), str(etc / "dnsmasq.conf")],
                                    env=env, text=True, capture_output=True, timeout=10)
            self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
            return (etc / "dnsmasq.conf").read_text(encoding="utf-8")

    def test_chn_mode_foreign_first_writes_single_dns2socks_upstream(self):
        conf = self.run_postconf(mode="2")
        self.assertIn("no-resolv", conf)
        self.assertIn("server=127.0.0.1#7913", conf)
        self.assertNotIn("server=223.5.5.5", conf)
        dump = XRAY_DUMP.read_text(encoding="utf-8")
        self.assertIn("server=127.0.0.1#7913", dump)
        hy2 = HY2_DUMP.read_text(encoding="utf-8")
        self.assertIn("server=127.0.0.1#7913", hy2)

    def test_gfwlist_mode_without_acl_keeps_china_upstream(self):
        conf = self.run_postconf(mode="1")
        self.assertIn("server=223.5.5.5#53", conf)
        self.assertNotIn("server=127.0.0.1#7913", conf)

    def test_smartdns_china_option_uses_loopback_5335_in_gfwlist_mode(self):
        conf = self.run_postconf(mode="1", dns_china="13")
        self.assertIn("server=127.0.0.1#5335", conf)

    def test_dns2socks_start_command_is_single_socks_upstream(self):
        source = (ROOT / "shadowsocks/ss/ssconfig.sh").read_text(encoding="utf-8")
        self.assertIn('dns2socks 127.0.0.1:23456 "${ss_dns2socks_user:-8.8.8.8:53}" "127.0.0.1:$DNSF_PORT"', source)
        start = source[source.index("start_dns(){"):source.index("detect_domain(){")]
        dns2socks_branch = start.split("3)")[1].split("4)")[0]
        self.assertIn("dns2socks", dns2socks_branch)
        self.assertNotIn("server=", dns2socks_branch)


if __name__ == "__main__":
    unittest.main(verbosity=2)
