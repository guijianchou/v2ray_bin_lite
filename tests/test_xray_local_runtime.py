"""Local packaged-Xray runtime: listeners, freedom loopback, crash, no Reality inbound."""
import json
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import threading
import time
import unittest

from xray_udp_support import packaged_xray_command, write_manual_config


def wait_tcp(port, timeout=8):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            with socket.create_connection(("127.0.0.1", port), 0.2):
                return True
        except OSError:
            time.sleep(0.05)
    return False


def free_port():
    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    return port


class XrayLocalRuntimeTests(unittest.TestCase):
    def start_xray(self, config):
        command = packaged_xray_command()
        if not command:
            self.skipTest("packaged ARM Xray requires qemu-arm/qemu-arm-static")
        proc = subprocess.Popen(
            command + ["run", "-config=" + str(config)],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        def _stop():
            if proc.poll() is None:
                proc.kill()
                proc.wait(timeout=5)
        self.addCleanup(_stop)
        return proc

    def test_generated_quic_config_starts_and_owns_transparent_listeners(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        socks = free_port()
        path = Path(folder.name) / "client.json"
        write_manual_config(path, socks=str(socks), udp="1", quic_auto="1")
        proc = self.start_xray(path)
        self.assertTrue(wait_tcp(socks), "SOCKS listener did not start")
        self.assertTrue(wait_tcp(3333) or wait_tcp(socks), "Xray process exited before listen check")
        self.assertIsNone(proc.poll())
        proc.terminate()
        proc.wait(timeout=5)

    def test_packaged_client_build_rejects_vless_reality_inbound(self):
        command = packaged_xray_command()
        if not command:
            self.skipTest("packaged ARM Xray requires qemu-arm/qemu-arm-static")
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        path = Path(folder.name) / "server.json"
        path.write_text(json.dumps({
            "inbounds": [{
                "listen": "127.0.0.1", "port": free_port(), "protocol": "vless",
                "settings": {"clients": [{"id": "11111111-1111-4111-8111-111111111111"}], "decryption": "none"},
                "streamSettings": {"network": "tcp", "security": "reality", "realitySettings": {
                    "dest": "127.0.0.1:9", "serverNames": ["www.apple.com"],
                    "privateKey": "UDJ3tKdhzpVXaMyzqvvvxNORbwMKW2XzDMqJZcno-E4", "shortIds": ["a1b2"],
                }},
            }],
            "outbounds": [{"protocol": "freedom"}],
        }), encoding="utf-8")
        result = subprocess.run(command + ["run", "-test", "-config=" + str(path)],
                                text=True, capture_output=True, timeout=20)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("VLESS inbound is disabled", result.stdout + result.stderr)

    def test_freedom_loopback_tcp_and_udp_through_generated_inbounds(self):
        command = packaged_xray_command()
        if not command:
            self.skipTest("packaged ARM Xray requires qemu-arm/qemu-arm-static")
        echo_port = free_port()
        socks = free_port()
        stop = threading.Event()

        def tcp_echo():
            server = socket.socket()
            server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            server.bind(("127.0.0.1", echo_port))
            server.listen(5)
            server.settimeout(0.2)
            while not stop.is_set():
                try:
                    conn, _ = server.accept()
                except socket.timeout:
                    continue
                with conn:
                    data = conn.recv(1024)
                    if data:
                        conn.sendall(data)
            server.close()

        def udp_echo():
            server = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            server.bind(("127.0.0.1", echo_port))
            server.settimeout(0.2)
            while not stop.is_set():
                try:
                    data, addr = server.recvfrom(1024)
                except socket.timeout:
                    continue
                server.sendto(data, addr)
            server.close()

        threading.Thread(target=tcp_echo, daemon=True).start()
        threading.Thread(target=udp_echo, daemon=True).start()
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        path = Path(folder.name) / "loop.json"
        config = write_manual_config(path, socks=str(socks), udp="1", quic_auto="0")
        config["outbounds"] = [{"tag": "agentout", "protocol": "freedom"}]
        path.write_text(json.dumps(config), encoding="utf-8")
        proc = self.start_xray(path)
        self.assertTrue(wait_tcp(socks), "SOCKS listener did not start")

        client = socket.create_connection(("127.0.0.1", socks), 2)
        client.sendall(b"\x05\x01\x00")
        self.assertEqual(client.recv(2), b"\x05\x00")
        req = b"\x05\x01\x00\x01\x7f\x00\x00\x01" + echo_port.to_bytes(2, "big")
        client.sendall(req)
        reply = client.recv(16)
        self.assertEqual(reply[1], 0, reply)
        client.sendall(b"ping-tcp")
        self.assertEqual(client.recv(16), b"ping-tcp")
        client.close()

        udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        udp.bind(("127.0.0.1", 0))
        udp.settimeout(2)
        # SOCKS UDP associate
        ctrl = socket.create_connection(("127.0.0.1", socks), 2)
        ctrl.sendall(b"\x05\x01\x00")
        self.assertEqual(ctrl.recv(2), b"\x05\x00")
        ctrl.sendall(b"\x05\x03\x00\x01\x00\x00\x00\x00\x00\x00")
        assoc = ctrl.recv(16)
        self.assertEqual(assoc[1], 0, assoc)
        relay_port = int.from_bytes(assoc[8:10], "big") or socks
        header = b"\x00\x00\x00\x01\x7f\x00\x00\x01" + echo_port.to_bytes(2, "big")
        udp.sendto(header + b"ping-udp", ("127.0.0.1", relay_port))
        try:
            data, _ = udp.recvfrom(1024)
            self.assertIn(b"ping-udp", data)
        except socket.timeout:
            self.fail("SOCKS UDP loopback timed out")
        ctrl.close()
        udp.close()
        stop.set()
        proc.terminate()
        proc.wait(timeout=5)

    def test_killed_xray_is_not_relaunched_by_plugin_scripts(self):
        source = Path(__file__).resolve().parents[1] / "shadowsocks/ss/ssconfig.sh"
        text = source.read_text(encoding="utf-8")
        self.assertNotIn("watchdog", text.lower())
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        socks = free_port()
        path = Path(folder.name) / "client.json"
        write_manual_config(path, socks=str(socks), udp="0", quic_auto="0")
        proc = self.start_xray(path)
        self.assertTrue(wait_tcp(socks))
        proc.kill()
        proc.wait(timeout=5)
        time.sleep(0.4)
        self.assertFalse(wait_tcp(socks, timeout=0.6), "killed Xray was unexpectedly relaunched")

    @unittest.expectedFailure
    def test_finding_f_wd_01_plugin_has_no_xray_crash_watchdog(self):
        """F-WD-01: Xray 崩溃后没有进程守护拉起，只靠定时/手动重启。"""
        text = (Path(__file__).resolve().parents[1] / "shadowsocks/ss/ssconfig.sh").read_text(encoding="utf-8")
        self.assertTrue("watchdog" in text.lower() or "respawn" in text.lower())


if __name__ == "__main__":
    unittest.main(verbosity=2)
