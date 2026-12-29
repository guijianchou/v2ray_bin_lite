"""Real packaged ARM AnyTLS TLS verification against local test certificates."""
import json
import os
from pathlib import Path
import shutil
import socket
import ssl
import subprocess
import tempfile
import threading
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(shutil.which("qemu-arm") and shutil.which("openssl"), "ARM QEMU and OpenSSL required")
class AnyTLSTrust(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temporary = tempfile.TemporaryDirectory(prefix="merlin-anytls-test-")
        cls.directory = Path(cls.temporary.name)
        def openssl(*args):
            subprocess.run(["openssl", *args], cwd=cls.directory, check=True, capture_output=True)
        openssl("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", "ca.key", "-out", "ca.pem", "-subj", "/CN=Merlin Test CA", "-days", "1")
        openssl("req", "-newkey", "rsa:2048", "-nodes", "-keyout", "server.key", "-out", "server.csr", "-subj", "/CN=localhost")
        (cls.directory / "extensions").write_text("subjectAltName=DNS:localhost\nextendedKeyUsage=serverAuth\n")
        openssl("x509", "-req", "-in", "server.csr", "-CA", "ca.pem", "-CAkey", "ca.key", "-CAcreateserial", "-out", "server.pem", "-days", "1", "-extfile", "extensions")
        openssl("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", "self.key", "-out", "self.pem", "-subj", "/CN=localhost", "-addext", "subjectAltName=DNS:localhost", "-days", "1")

    @classmethod
    def tearDownClass(cls):
        cls.temporary.cleanup()

    def connect(self, trusted=False, insecure=False, hostname="localhost", selfsigned=False):
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        prefix = "self" if selfsigned else "server"
        context.load_cert_chain(self.directory / (prefix + ".pem"), self.directory / (prefix + ".key"))
        listener = socket.socket(); listener.bind(("127.0.0.1", 0)); listener.listen(10); listener.settimeout(.2)
        reservations = [socket.socket(), socket.socket()]
        for sock in reservations: sock.bind(("127.0.0.1", 0))
        socks_port, nat_port = [sock.getsockname()[1] for sock in reservations]
        for sock in reservations: sock.close()
        observations = []; finished = threading.Event()
        def serve():
            while not finished.is_set():
                try: conn, _ = listener.accept()
                except socket.timeout: continue
                try:
                    conn.settimeout(2)
                    with context.wrap_socket(conn, server_side=True) as secured:
                        observations.append(("verified", len(secured.recv(2048))))
                except (OSError, ssl.SSLError) as error: observations.append(("rejected", str(error)))
        thread = threading.Thread(target=serve, daemon=True); thread.start()
        command = ["qemu-arm", str(ROOT / "shadowsocks/bin/anytls"), "-socks", f"127.0.0.1:{socks_port}", "-nat", f"127.0.0.1:{nat_port}",
                   "-s", f"127.0.0.1:{listener.getsockname()[1]}", "-p", "test-password", "-sni", hostname]
        if trusted: command += ["-ca", str(self.directory / "ca.pem")]
        if insecure: command += ["-insecure"]
        process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        client = None
        try:
            for _ in range(70):
                try: client = socket.create_connection(("127.0.0.1", socks_port), .2); break
                except OSError:
                    if process.poll() is not None: break
                    time.sleep(.05)
            self.assertIsNotNone(client, "SOCKS listener must start")
            # Both production listeners exist even when the remote certificate is invalid.
            # qemu-arm can publish SOCKS before the REDIRECT listener is bound.
            nat_ready = False
            for _ in range(40):
                try:
                    with socket.create_connection(("127.0.0.1", nat_port), .5):
                        nat_ready = True
                        break
                except OSError:
                    if process.poll() is not None: break
                    time.sleep(.05)
            self.assertTrue(nat_ready, "REDIRECT listener must start")
            client.settimeout(2); client.sendall(bytes.fromhex("050100")); self.assertEqual(client.recv(2), bytes.fromhex("0500"))
            client.sendall(bytes.fromhex("050100017f0000010050"))
            try: client.recv(20)
            except OSError: pass
            for _ in range(60):
                if observations: break
                time.sleep(.05)
            self.assertTrue(observations, "TLS handshake must reach local server")
            # Give qemu-arm a short window to flush the TLS error line before SIGTERM.
            time.sleep(.2)
        finally:
            if client: client.close()
            process.terminate()
            try: log = process.communicate(timeout=3)[0]
            except subprocess.TimeoutExpired: process.kill(); log = process.communicate()[0]
            finished.set(); thread.join(timeout=2); listener.close()
        return any(status == "verified" and size > 0 for status, size in observations), log

    def test_trusted_local_ca_succeeds(self):
        accepted, log = self.connect(trusted=True)
        self.assertTrue(accepted, log)

    def test_selfsigned_default_fails(self):
        accepted, log = self.connect(selfsigned=True)
        self.assertFalse(accepted, log)
        self.assertIn("unknown authority", log)

    def test_explicit_insecure_succeeds(self):
        accepted, log = self.connect(insecure=True, selfsigned=True)
        self.assertTrue(accepted, log)
        self.assertIn("explicitly disabled", log)

    def test_hostname_mismatch_fails(self):
        accepted, log = self.connect(trusted=True, hostname="wrong.invalid")
        self.assertFalse(accepted, log)
        lowered = log.lower()
        self.assertTrue(
            "wrong.invalid" in log or "hostname" in lowered or "certificate" in lowered,
            log,
        )


if __name__ == "__main__":
    unittest.main()
