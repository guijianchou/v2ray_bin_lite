"""Optional real ARM SOCKS/REDIRECT forwarding, run inside an isolated netns.

Requires ANYTLS_TEST_SERVER (upstream v0.0.13 server built from the pinned source),
IPTABLES_BIN and its library environment. It never alters the host network: the
test refuses to run outside a separate user + network namespace.
"""
import os
from pathlib import Path
import socket
import subprocess
import threading
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(os.environ.get("ANYTLS_TEST_NETNS") == "1", "isolated netns forwarding test")
class AnyTLSForwarding(unittest.TestCase):
    def test_arm_client_forwards_socks(self):
        self.forward(["qemu-arm", str(ROOT / "shadowsocks/bin/anytls")], redirect=False)

    @unittest.skipUnless(os.environ.get("ANYTLS_NATIVE_CLIENT"), "same-source native build required for SO_ORIGINAL_DST")
    def test_same_source_native_client_forwards_redirect(self):
        # qemu-user rejects SO_ORIGINAL_DST with ENOPROTOOPT; exercise the exact
        # overlay natively against the namespace kernel instead.
        self.forward([os.environ["ANYTLS_NATIVE_CLIENT"]], redirect=True)

    def forward(self, executable, redirect):
        self.assertTrue(os.environ.get("ANYTLS_HOST_NETNS"), "parent namespace identity is required")
        self.assertNotEqual(os.readlink("/proc/self/ns/net"), os.environ["ANYTLS_HOST_NETNS"])
        subprocess.run(["ip", "link", "set", "lo", "up"], check=True)
        echo = socket.socket(); echo.bind(("127.0.0.1", 0)); echo.listen(10); echo.settimeout(.2)
        finished = threading.Event()
        def serve():
            while not finished.is_set():
                try: conn, _ = echo.accept()
                except socket.timeout: continue
                with conn:
                    conn.settimeout(3)
                    try:
                        data = conn.recv(2048)
                        conn.sendall(data)
                    except OSError: pass
        thread = threading.Thread(target=serve, daemon=True); thread.start()
        reservations = [socket.socket() for _ in range(4)]
        for sock in reservations: sock.bind(("127.0.0.1", 0))
        server_port, socks_port, nat_port, original_port = [sock.getsockname()[1] for sock in reservations]
        for sock in reservations: sock.close()
        server = subprocess.Popen([os.environ["ANYTLS_TEST_SERVER"], "-l", f"127.0.0.1:{server_port}", "-p", "test-password"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        client = subprocess.Popen(executable + ["-s", f"127.0.0.1:{server_port}", "-p", "test-password", "-insecure", "-socks", f"127.0.0.1:{socks_port}", "-nat", f"127.0.0.1:{nat_port}"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        try:
            for _ in range(80):
                try: probe = socket.create_connection(("127.0.0.1", socks_port), .1); probe.close(); break
                except OSError: time.sleep(.05)
            time.sleep(.2)
            with socket.create_connection(("127.0.0.1", socks_port), 3) as conn:
                conn.sendall(bytes.fromhex("050100")); self.assertEqual(conn.recv(2), bytes.fromhex("0500"))
                conn.sendall(bytes.fromhex("050100017f000001") + echo.getsockname()[1].to_bytes(2, "big"))
                self.assertEqual(conn.recv(10)[:2], bytes.fromhex("0500"))
                conn.sendall(b"merlin-socks-forwarding")
                self.assertEqual(conn.recv(100), b"merlin-socks-forwarding")
            # The original target is the echo server. Redirect only sockets
            # owned by this test process using a unique source port; server
            # outbound connections then reach echo without recursing.
            if not redirect:
                return
            with socket.socket() as conn:
                conn.bind(("127.0.0.1", original_port)); conn.settimeout(5)
                subprocess.run([os.environ["IPTABLES_BIN"], "-t", "nat", "-A", "OUTPUT", "-p", "tcp", "--sport", str(original_port), "--dport", str(echo.getsockname()[1]), "-j", "REDIRECT", "--to-ports", str(nat_port)], check=True)
                conn.connect(echo.getsockname()); conn.sendall(b"merlin-redirect-forwarding")
                self.assertEqual(conn.recv(100), b"merlin-redirect-forwarding")
        finally:
            for process in (client, server):
                process.terminate()
                try:
                    output = process.communicate(timeout=3)[0]
                    if output: print(output)
                except subprocess.TimeoutExpired: process.kill(); process.communicate()
            finished.set(); thread.join(timeout=2); echo.close()


if __name__ == "__main__":
    unittest.main()
