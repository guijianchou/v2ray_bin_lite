"""Linux/WSL: offline and core upgrades must report the installed binary version.

Production installation/version code runs against temporary fake binaries and an
in-memory dbus. No router files, network, firewall or real processes are touched.
"""

from pathlib import Path
import re
import shlex
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
INSTALL = (ROOT / "shadowsocks/install.sh").read_text()
UPDATER = (ROOT / "shadowsocks/scripts/ss_v2ray_xray.sh").read_text()
STATUS = (ROOT / "shadowsocks/scripts/ss_proc_status.sh").read_text()
CORES = ("xray", "naive", "hysteria", "anytls")
MOCKS = r'''
declare -A DB
echo_date(){ :; }
dbus(){
    case "$1" in
        remove) unset 'DB[$2]' ;;
        set) DB[${2%%=*}]=${2#*=} ;;
        export) for key in "${!DB[@]}"; do printf '%s=%q\n' "$key" "${DB[$key]}"; done ;;
        *) echo "Unexpected dbus call: $*" >&2; return 97 ;;
    esac
    return 0
}
'''


def function(source, name):
    match = re.search(r"(?ms)^" + re.escape(name) + r"\(\)\s*\{.*?^\}", source)
    if not match:
        raise AssertionError(f"Missing production function: {name}")
    return match[0]


class UpgradeVersionTests(unittest.TestCase):
    def run_shell(self, source):
        result = subprocess.run(["bash"], input=MOCKS + source, text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, "")
        return result.stdout

    def write_binary(self, target, output):
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text("#!/bin/sh\nprintf '%s\\n' " + shlex.quote(output) + "\n")
        target.chmod(0o755)

    def test_offline_upgrade_discards_old_versions_before_status_probe(self):
        block = re.search(
            r'(?ms)^for binary in \$TARGET_BIN; do\n\tcp -f .*?^for core in .*?^done$', INSTALL
        )[0]
        versions = {"xray": "26.6.1", "naive": "127.0.6533.64", "hysteria": "v2.14.0", "anytls": "anytls/0.0.13"}
        output = {"xray": "Xray 26.6.1", "naive": "naive 127.0.6533.64", "hysteria": "Version:\tv2.14.0", "anytls": "anytls/0.0.13"}
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            (folder / "installed").mkdir()
            (folder / "version").write_text("5.3.1\n")
            for core in CORES:
                self.write_binary(folder / "package" / core, output[core])
                self.write_binary(folder / "installed" / core, "old 0.0.1")
            block = block.replace("/tmp/shadowsocks/bin", str(folder / "package"))
            block = block.replace("/koolshare/bin", str(folder / "installed"))
            status = function(STATUS, "echo_version").replace("/koolshare/bin", str(folder / "installed"))
            status = status.replace("/koolshare/ss/version", str(folder / "version"))
            script = status + '\nTARGET_BIN="' + " ".join(CORES) + '"\n'
            script += '\n'.join(f'DB[ss_basic_{core}_version]=0.0.1' for core in CORES)
            script += '\nDB[ss_basic_server]=saved.example\n' + block
            script += '\neval "$(dbus export ss)"\necho_version\n'
            script += '\n'.join(f'printf "CACHE_{core}=%s\\n" "${{DB[ss_basic_{core}_version]}}"' for core in CORES)
            script += '\nprintf "SERVER=%s\\n" "${DB[ss_basic_server]}"\n'
            actual = self.run_shell(script)
        for core, version in versions.items():
            self.assertIn(f"CACHE_{core}={version}", actual)
        self.assertNotRegex(actual, r"(?:^|\s)0\.0\.1(?:\s|$)")
        self.assertIn("SERVER=saved.example", actual)

    def run_core_upgrade(self, output):
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            self.write_binary(folder / "download/xray", output)
            self.write_binary(folder / "installed/xray", "Xray 0.0.1")
            # A different PATH binary must not be mistaken for the installed core.
            self.write_binary(folder / "path/xray", "Xray 99.0.0")
            source = "\n".join(function(UPDATER, name) for name in ("get_bin_version", "refresh_bin_version", "move_binary"))
            source = source.replace("/koolshare/bin", str(folder / "installed"))
            source = source.replace("$update_work/${core_bin}", str(folder / "download/xray"))
            source += "\nupdate_stage=" + shlex.quote(str(folder / "installed/.new")) + "\n"
            source += f'\nPATH={shlex.quote(str(folder / "path"))}:"$PATH"\ncore_bin=xray\n'
            source += 'DB[ss_basic_xray_version]=0.0.1\nmove_binary\nprintf "STATUS=%s\\n" "$?"\n'
            source += 'printf "CACHE=%s\\n" "${DB[ss_basic_xray_version]:-missing}"\n'
            return self.run_shell(source)

    def test_core_upgrade_reads_replaced_binary_not_path_shadow(self):
        self.assertIn("CACHE=26.6.1", self.run_core_upgrade("Xray 26.6.1"))

    def test_failed_version_probe_cannot_keep_previous_version(self):
        actual = self.run_core_upgrade("")
        self.assertIn("CACHE=missing", actual)
        self.assertIn("STATUS=1", actual)


if __name__ == "__main__":
    unittest.main()
