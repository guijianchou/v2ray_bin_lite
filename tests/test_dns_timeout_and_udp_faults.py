"""DNS timeout and UDP delay/drop behaviour around the Xray/dns2socks path."""
import socket
import threading
import time
import unittest

from xray_udp_support import XRAY_DUMP


def dns_query(server, port, timeout):
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(timeout)
    # Minimal DNS query for github.com A
    payload = (
        b"\x12\x34\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00"
        b"\x06github\x03com\x00\x00\x01\x00\x01"
    )
    started = time.monotonic()
    try:
        sock.sendto(payload, (server, port))
        sock.recvfrom(512)
        return True, time.monotonic() - started
    except socket.timeout:
        return False, time.monotonic() - started
    finally:
        sock.close()


class DnsTimeoutAndUdpFaultTests(unittest.TestCase):
    def test_silent_dns_upstream_times_out_without_answer(self):
        server = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        server.bind(("127.0.0.1", 0))
        port = server.getsockname()[1]
        stop = threading.Event()

        def hang():
            server.settimeout(0.2)
            while not stop.is_set():
                try:
                    server.recvfrom(512)
                except socket.timeout:
                    continue

        threading.Thread(target=hang, daemon=True).start()
        ok, elapsed = dns_query("127.0.0.1", port, 0.6)
        stop.set()
        time.sleep(0.25)
        server.close()
        self.assertFalse(ok)
        self.assertGreaterEqual(elapsed, 0.5)

    def test_udp_drop_then_recover_succeeds_on_retry(self):
        echo = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        echo.bind(("127.0.0.1", 0))
        echo_port = echo.getsockname()[1]
        proxy = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        proxy.bind(("127.0.0.1", 0))
        proxy_port = proxy.getsockname()[1]
        stop = threading.Event()
        dropped = {"n": 0}

        def echo_loop():
            echo.settimeout(0.2)
            while not stop.is_set():
                try:
                    data, addr = echo.recvfrom(1024)
                except socket.timeout:
                    continue
                echo.sendto(data, addr)

        def proxy_loop():
            proxy.settimeout(0.2)
            clients = {}
            while not stop.is_set():
                try:
                    data, addr = proxy.recvfrom(1024)
                except socket.timeout:
                    continue
                if addr[1] == echo_port:
                    client = clients.get("last")
                    if client:
                        proxy.sendto(data, client)
                    continue
                clients["last"] = addr
                if dropped["n"] < 2:
                    dropped["n"] += 1
                    continue
                time.sleep(0.05)
                proxy.sendto(data, ("127.0.0.1", echo_port))

        threading.Thread(target=echo_loop, daemon=True).start()
        threading.Thread(target=proxy_loop, daemon=True).start()
        client = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        client.settimeout(0.3)
        recovered = False
        for _ in range(6):
            client.sendto(b"quic-probe", ("127.0.0.1", proxy_port))
            try:
                data, _ = client.recvfrom(1024)
                if data == b"quic-probe":
                    recovered = True
                    break
            except socket.timeout:
                continue
        stop.set()
        time.sleep(0.25)
        client.close()
        echo.close()
        proxy.close()
        self.assertTrue(recovered)
        self.assertEqual(dropped["n"], 2)

    def test_dump_dns_path_is_single_dns2socks_upstream(self):
        text = XRAY_DUMP.read_text(encoding="utf-8")
        self.assertIn("dns2socks", text)
        self.assertIn("server=127.0.0.1#7913", text)
        self.assertNotIn("server=8.8.8.8", text)


if __name__ == "__main__":
    unittest.main(verbosity=2)
