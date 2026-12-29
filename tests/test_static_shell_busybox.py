"""BusyBox ash / POSIX syntax checks for plugin shell scripts."""
from pathlib import Path
import shutil
import subprocess
import unittest


ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = sorted((ROOT / "shadowsocks").rglob("*.sh"))


class StaticShellBusyboxTests(unittest.TestCase):
    def test_all_plugin_shell_scripts_parse_with_sh_and_busybox_ash(self):
        shells = [["/bin/sh", "-n"]]
        if shutil.which("busybox"):
            shells.append(["busybox", "ash", "-n"])
        failures = []
        for script in SCRIPTS:
            for shell in shells:
                result = subprocess.run(shell + [str(script)], capture_output=True, text=True)
                if result.returncode:
                    failures.append(f"{' '.join(shell)} {script.relative_to(ROOT)}: {result.stderr.strip()}")
        self.assertEqual(failures, [])

    def test_scripts_avoid_busybox_117_missing_command_v(self):
        offenders = []
        for script in SCRIPTS:
            for idx, line in enumerate(script.read_text(encoding="utf-8").splitlines(), 1):
                if line.lstrip().startswith("#"):
                    continue
                if "command -v" in line:
                    offenders.append(f"{script.relative_to(ROOT)}:{idx}")
        self.assertEqual(offenders, [])

    def test_shellcheck_is_advisory_when_installed(self):
        if not shutil.which("shellcheck"):
            self.skipTest("shellcheck is not installed")
        # BusyBox ash is not a shellcheck dialect; keep this as a non-gating smoke
        # that the binary runs. Findings stay in the report, not as suite failures.
        sample = ROOT / "shadowsocks/scripts/ss_xray_config.sh"
        result = subprocess.run(["shellcheck", "-s", "sh", str(sample)], capture_output=True, text=True)
        self.assertIn(result.returncode, (0, 1))


if __name__ == "__main__":
    unittest.main(verbosity=2)
