"""Router repacking must not redistribute retired scripts restored by hand."""
from pathlib import Path
import re
import shlex
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class RepackRetirementTests(unittest.TestCase):
    def test_current_helpers_copy_but_retired_scripts_and_installer_do_not(self):
        source = (ROOT / "shadowsocks/scripts/ss_pack.sh").read_text()
        copy = re.search(r"(?ms)^copy_plugin_scripts\(\)\{.*?^\}", source)[0]
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            installed = folder / "installed"
            output = folder / "package"
            installed.mkdir()
            (output / "scripts").mkdir(parents=True)
            retained = ("ss_config.sh", "ss_xray_config.sh", "ss_socket.sh", "ss_pack.sh")
            retired = ("ss_install.sh", "ss_fix_conf.sh", "ss_lb_config.sh", "ss_udp_status.sh", "ss_online_update.sh")
            for name in retained + retired:
                (installed / name).write_text(name + "\n")
            copy = copy.replace("/koolshare/scripts/ss_*", shlex.quote(str(installed)) + "/ss_*")
            script = f"TARGET_FOLDER={shlex.quote(str(output))}\n" + copy + "\ncopy_plugin_scripts\n"
            result = subprocess.run(["sh"], input=script, text=True, capture_output=True, timeout=5)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stderr, "")
            self.assertEqual({p.name for p in (output / "scripts").iterdir()}, set(retained))
            for name in retained:
                self.assertEqual((output / "scripts" / name).read_bytes(), (installed / name).read_bytes())


if __name__ == "__main__":
    unittest.main()
