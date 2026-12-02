"""Runtime UDP readiness uses real process-owned sockets, with no router changes."""
from contextlib import contextmanager
from pathlib import Path
import json
import shlex
import socket
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / "shadowsocks/scripts/ss_socket.sh"


@contextmanager
def listener(address):
    child = subprocess.Popen([sys.executable, "-c", '''
import os,socket,sys,time
s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
s.bind((sys.argv[1],3333))
print(os.getpid(),flush=True)
time.sleep(30)
''', address], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        line = child.stdout.readline()
        if not line:
            raise AssertionError(child.stderr.read())
        yield child, int(line)
    finally:
        if child.poll() is None:
            child.terminate()
        child.communicate(timeout=5)


def invoke(body, owner):
    script = '. ' + shlex.quote(str(HELPER)) + '\nSS_UDP_OWNER_FILE=' + shlex.quote(str(owner)) + '\n' + body
    return subprocess.run(["sh"], input=script, text=True, capture_output=True, timeout=5)


class UDPListenerOwnerTests(unittest.TestCase):
    def test_missing_owner_cannot_be_hidden_by_unrelated_loopback_socket(self):
        with listener("127.0.0.1"), tempfile.TemporaryDirectory() as temp:
            result = invoke("ss_udp_core_ready", Path(temp) / "owner")
            self.assertNotEqual(result.returncode, 0)

    def test_recording_loopback_only_listener_is_rejected(self):
        with listener("127.0.0.1") as (_, pid), tempfile.TemporaryDirectory() as temp:
            owner = Path(temp) / "owner"
            result = invoke(f'ss_udp_record_core {pid} "$(ss_process_start_time {pid})"', owner)
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(owner.exists())

    def test_recorded_wildcard_owner_and_process_identity(self):
        with listener("0.0.0.0") as (child, pid), tempfile.TemporaryDirectory() as temp:
            owner = Path(temp) / "owner"
            result = invoke(f'ss_udp_record_core {pid} "$(ss_process_start_time {pid})" && ss_udp_core_ready', owner)
            self.assertEqual(result.returncode, 0, result.stderr)
            saved = owner.read_text()
            owner.write_text(f"{pid} 1\n")
            self.assertNotEqual(invoke("ss_udp_core_ready", owner).returncode, 0)
            owner.write_text(saved)
            child.terminate()
            child.wait(timeout=3)
            self.assertNotEqual(invoke("ss_udp_core_ready", owner).returncode, 0)

    def test_valid_unrelated_pid_cannot_claim_someone_elses_port(self):
        with listener("0.0.0.0"), tempfile.TemporaryDirectory() as temp:
            owner = Path(temp) / "owner"
            result = invoke('printf "%s %s\\n" "$$" "$(ss_process_start_time $$)" > "$SS_UDP_OWNER_FILE"\nss_udp_core_ready', owner)
            self.assertNotEqual(result.returncode, 0)

    def test_startup_records_transparent_udp_and_cleanup_removes_identity(self):
        with listener("0.0.0.0") as (_, pid), tempfile.TemporaryDirectory() as temp:
            owner = Path(temp) / "owner"
            result = invoke(f'ss_wait_core_ready {pid} "" 3333 && ss_udp_core_ready', owner)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertTrue(owner.exists())
            self.assertEqual(invoke("ss_udp_forget_core", owner).returncode, 0)
            self.assertFalse(owner.exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
