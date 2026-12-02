"""Exercise firmware file and logging helpers without optional BusyBox applets."""
import hashlib
import os
from pathlib import Path
import shlex
import shutil
import stat
import subprocess
import tempfile
import unittest


SCRIPTS = Path(__file__).resolve().parents[1] / "shadowsocks/scripts"


class Merlin380HelperTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.folder = Path(self.temp.name)
        self.bin = self.folder / "bin"
        self.bin.mkdir()
        for command in ("awk", "date", "ln", "md5sum", "mkdir", "mv", "rm", "sort"):
            (self.bin / command).symlink_to(shutil.which(command))

    def shell(self, body):
        # Define the consumer first, as happens when ssconfig.sh sources its modules.
        script = '. ' + shlex.quote(str(SCRIPTS / "ss_dns.sh")) + '\n'
        script += '. ' + shlex.quote(str(SCRIPTS / "ss_compat.sh")) + '\n' + body
        return subprocess.run(["/bin/sh", "-ec", script], cwd=self.folder,
                              env={**os.environ, "PATH": str(self.bin)}, text=True, capture_output=True)

    def test_private_directories_concurrent_and_symlink_collision(self):
        result = self.shell("""
            umask 000
            i=0; workers=""
            while [ "$i" -lt 12 ]; do
                (
                    read -r pid rest < /proc/self/stat
                    ln -s never-created "job.$pid.0"
                    ss_private_dir job > "result.$i"
                ) &
                workers="$workers $!"
                i=$((i + 1))
            done
            for worker in $workers; do wait "$worker"; done
        """)
        self.assertEqual(result.returncode, 0, result.stderr)
        names = [(self.folder / f"result.{i}").read_text().strip() for i in range(12)]
        self.assertEqual(len(set(names)), 12, names)
        for name in names:
            self.assertTrue(name.endswith(".1"), name)
            self.assertEqual(stat.S_IMODE((self.folder / name).stat().st_mode), 0o700)
        self.assertFalse((self.folder / "never-created").exists())

    def test_snapshot_digest_failure_and_log_arguments(self):
        result = self.shell("""
            printf payload | ss_content_md5
            echo_date 'first' 'second %s'
            md5sum(){ printf 'invalid'; }; if ss_content_md5; then exit 1; fi
            md5sum(){ return 1; }; if ss_content_md5; then exit 1; fi
        """)
        self.assertEqual(result.returncode, 0, result.stderr)
        lines = result.stdout.splitlines()
        self.assertEqual(lines[0], hashlib.md5(b"payload").hexdigest())
        self.assertRegex(lines[1], r"^【.+】: first second %s$")

    def test_cache_reuses_same_version_and_keeps_old_file_on_failure(self):
        path, cache = self.folder / "domains", self.folder / "cache"
        path.write_text("b.example\n\na.example\na.example\n")
        call = "ss_dns_cdn_cache domains cache 223.5.5.5 53"
        result = self.shell(call)
        self.assertEqual(result.returncode, 0, result.stderr)
        original = cache.read_bytes()
        self.assertEqual(original.decode().splitlines()[1:], [
            "server=/.a.example/223.5.5.5#53", "server=/.b.example/223.5.5.5#53"])
        inode = cache.stat().st_ino
        self.assertEqual(self.shell(call).returncode, 0)
        self.assertEqual(cache.stat().st_ino, inode)
        path.write_text("other.example\n")
        self.assertNotEqual(self.shell("sort(){ return 1; }\n" + call).returncode, 0)
        self.assertEqual(cache.read_bytes(), original)
        self.assertEqual(list(self.folder.glob("cache.new.*")), [])
        self.assertEqual(self.shell(call.replace(" 53", " 5353")).returncode, 0)
        self.assertIn("server=/.other.example/223.5.5.5#5353", cache.read_text())


if __name__ == "__main__":
    unittest.main()
