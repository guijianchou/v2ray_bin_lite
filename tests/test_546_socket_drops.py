"""Real UDP/3333 ownership with isolated proc-table drops and DBus snapshots."""
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / "shadowsocks/scripts"


class SocketDrops546Tests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name)
        self.child = subprocess.Popen([sys.executable, "-u", "-c", '''
import json,os,socket,sys
from pathlib import Path
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.bind(('0.0.0.0',3333))
pid=os.getpid()
start=Path(f'/proc/{pid}/stat').read_text().rsplit(')',1)[1].split()[19]
inode=os.readlink(f'/proc/{pid}/fd/{s.fileno()}')[8:-1]
print(json.dumps([str(pid),start,str(s.fileno()),inode]))
sys.stdin.read()
'''], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        self.addCleanup(self.stop_child)
        row = self.child.stdout.readline()
        self.assertTrue(row, self.child.stderr.read() if self.child.poll() is not None else "child failed")
        self.pid, self.start, self.fd, self.inode = json.loads(row)
        self.owner = self.folder / "owner"
        self.owner.write_text(f"{self.pid} {self.start} {self.fd} {self.inode}\n")
        self.table = self.folder / "udp"
        self.empty = self.folder / "udp6"
        self.empty.write_text("header\n")
        self.write_drops(72)
        self.env = {**os.environ, "SS_UDP_OWNER_FILE": str(self.owner), "SS_PROC_UDP_TABLE": str(self.table),
                    "SS_PROC_UDP6_TABLE": str(self.empty)}

    def stop_child(self):
        if self.child.poll() is None:
            self.child.communicate(timeout=3)
        else:
            self.child.stdout.close()
            self.child.stderr.close()
            self.child.stdin.close()

    def write_drops(self, drops, columns=13):
        fields = ["5:", "00000000:0D05", "00000000:0000", "07", "00000000:00000000",
                  "00:00000000", "00000000", "0", "0", self.inode, "2", "cde38000", str(drops)]
        self.table.write_text("header\n" + " ".join(fields[:columns]) + "\n")

    def previous(self, drops=72, now=100, inode=None):
        return f"{self.pid} {self.start} {inode or self.inode} {drops} {now} - -"

    def sample(self, previous="", now=160):
        script = f'. {shlex.quote(str(SCRIPTS / "ss_socket.sh"))}\nss_udp_drops_sample "$PREVIOUS" "$NOW"\n'
        return subprocess.run(["sh"], input=script, env={**self.env, "PREVIOUS": previous, "NOW": str(now)},
                              text=True, capture_output=True, timeout=4)

    def test_same_socket_72_to_122_is_50_with_60_second_interval(self):
        first = self.sample(now=100)
        self.assertEqual(first.returncode, 0, first.stderr)
        self.assertEqual(first.stdout.strip(), self.previous())
        self.write_drops(122)
        result = self.sample(first.stdout.strip(), 160)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.split(), [self.pid, self.start, self.inode, "122", "160", "50", "60"])

    def test_inode_change_clock_rollback_and_counter_reset_never_fake_delta(self):
        cases = ((self.previous(inode=str(int(self.inode) + 1)), 160, 122),
                 (self.previous(now=200), 160, 122), (self.previous(drops=200), 160, 122))
        for previous, now, drops in cases:
            with self.subTest(previous=previous):
                self.write_drops(drops)
                result = self.sample(previous, now)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.split()[-2:], ["-", "-"])

    def test_stale_pid_starttime_or_fd_owner_is_unavailable(self):
        for owner in (f"{self.pid} 0 {self.fd} {self.inode}", f"{self.pid} {self.start} 99999 {self.inode}",
                      f"999999999 {self.start} {self.fd} {self.inode}"):
            with self.subTest(owner=owner):
                self.owner.write_text(owner + "\n")
                result = self.sample()
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(result.stdout, "")

    def test_missing_thirteenth_field_or_invalid_drops_is_unavailable(self):
        for drops, columns in ((72, 12), ("unknown", 13), (-1, 13)):
            with self.subTest(drops=drops, columns=columns):
                self.write_drops(drops, columns)
                result = self.sample()
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(result.stdout, "")

    def test_diagnostics_rejects_mismatched_owner_and_reports_age_and_unknown_delta(self):
        source = (SCRIPTS / "ss_proc_status.sh").read_text()
        function = re.search(r"(?ms)^ss_status_udp_socket_sample\(\)\{.*?^\}", source)[0]
        uptime = self.folder / "uptime"
        uptime.write_text("165.23 0.0\n")
        script = f'''
. {shlex.quote(str(SCRIPTS / "ss_compat.sh"))}
. {shlex.quote(str(SCRIPTS / "ss_socket.sh"))}
dbus(){{ printf '%s' "$SAMPLE"; }}
{function}
ss_status_udp_socket_sample
'''
        for sample, expected in (
            (f"{self.pid} {self.start} {self.inode} 122 160 50 60", "累计 drops=122；最近 60 秒新增 50；采样年龄 5 秒"),
            (self.previous(now=160), "增量未知"),
            (self.previous(inode=str(int(self.inode) + 1)), "不可用"),
            (self.previous(now=200), "不可用"),
            ("", "不可用"),
        ):
            with self.subTest(sample=sample):
                result = subprocess.run(["sh"], input=script, env={**self.env, "SS_UPTIME_FILE": str(uptime), "SAMPLE": sample},
                                        text=True, capture_output=True, timeout=4)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(expected, result.stdout)


if __name__ == "__main__":
    unittest.main()
