"""Focused runtime/webtest parity and packaged ARM protocol regressions (Linux)."""
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import tempfile
import unittest
import urllib.parse

ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / "shadowsocks/scripts/ss_xray_config.sh"
RUNTIME = (ROOT / "shadowsocks/ss/ssconfig.sh").read_text()
WEB = (ROOT / "shadowsocks/scripts/ss_webtest.sh").read_text()


def function(source, name):
    return re.search(r"(?ms)^" + name + r"\(\)\s*\{.*?^\}", source)[0]


DEFAULTS = dict(ss_basic_server="127.0.0.1", ss_basic_port="443", ss_basic_password='p"ass\\&@ :',
                ss_basic_v2ray_uuid="12345678-1234-1234-1234-123456789abc", ss_basic_v2ray_network="tcp",
                ss_basic_v2ray_network_security="tls", ss_basic_fingerprint="chrome", ss_basic_v2ray_mux_concurrency="13",
                ss_basic_v2ray_network_host="one.example,two.example", ss_basic_v2ray_network_path="/path",
                ss_basic_v2ray_serviceName="test", ss_basic_v2ray_network_tlshost="one.example", ss_basic_trojan_sni="one.example", ss_basic_method="2022-blake3-aes-128-gcm")


class ProtocolSupport(unittest.TestCase):
    def shell(self, script, values=None):
        values = DEFAULTS | (values or {})
        prefix = '. ' + shlex.quote(str(HELPER)) + '\necho_date(){ echo "$*" >&2; }\n'
        prefix += '\n'.join(k + '=' + shlex.quote(str(v)) for k, v in values.items()) + '\n'
        return subprocess.run(["bash"], input=prefix + script, text=True, capture_output=True, timeout=30)

    def config(self, protocol="vmess", **values):
        result = self.shell(f'ss_xray_outbounds {protocol}', values)
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)

    def test_unsupported_manual_transports_and_vmess_reality_rejected(self):
        for network in ("h2", "kcp"):
            for protocol in ("vmess", "vless"):
                self.assertNotEqual(self.shell(f'ss_xray_outbounds {protocol}', {"ss_basic_v2ray_network": network}).returncode, 0)
        self.assertNotEqual(self.shell('ss_xray_outbounds vmess', {"ss_basic_v2ray_network_security": "reality"}).returncode, 0)

    def test_fragment_is_connected_to_tls_dialer_for_all_supported_protocols(self):
        for protocol in ("vmess", "vless", "trojan"):
            outbound = self.config(protocol, ss_basic_fragment="1")
            self.assertEqual(outbound[0]["streamSettings"]["sockopt"]["dialerProxy"], "fragment")
            self.assertEqual(outbound[1]["tag"], "fragment")
        self.assertNotEqual(self.shell('ss_xray_outbounds vless', {"ss_basic_fragment": "1", "ss_basic_v2ray_network_security": "reality"}).returncode, 0)

    def test_multihost_sni_and_mux_and_trojan_password(self):
        outbound = self.config(ss_basic_v2ray_network="ws", ss_basic_v2ray_mux_enable="1")[0]
        self.assertEqual(outbound["streamSettings"]["tlsSettings"]["serverName"], "one.example")
        self.assertEqual(outbound["streamSettings"]["wsSettings"]["host"], "one.example")
        self.assertEqual(outbound["mux"]["concurrency"], 13)
        self.assertEqual(self.config("trojan")[0]["settings"]["servers"][0]["password"], DEFAULTS["ss_basic_password"])

    def test_naive_runtime_both_configs_roundtrip_credentials(self):
        with tempfile.TemporaryDirectory() as folder:
            values = {"NAIVE_CONFIG_FILE": folder + "/redir.json", "NAIVE2_CONFIG_FILE": folder + "/socks.json",
                      "ss_basic_naive_protocol": "https", "ss_basic_naive_user": 'u"ser:@ /', "ss_basic_type": "5"}
            result = self.shell(function(RUNTIME, "create_naive_json") + '\ndbus(){ echo 127.0.0.1; }\nclose_in_five(){ exit 1; }\ncreate_naive_json\n', values)
            self.assertEqual(result.returncode, 0, result.stderr)
            for name in ("redir", "socks"):
                config = json.loads(Path(folder, name + ".json").read_text())
                url = urllib.parse.urlsplit(config["proxy"])
                self.assertEqual(urllib.parse.unquote(url.username), values["ss_basic_naive_user"])
                self.assertEqual(urllib.parse.unquote(url.password), DEFAULTS["ss_basic_password"])

    def test_runtime_webtest_outbound_parity(self):
        with tempfile.TemporaryDirectory() as folder:
            functions = '\n'.join(function(WEB, n) for n in ("ss_webtest_load_profile", "create_v2ray_json", "create_trojan_json", "create_trojango_json", "create_ss2022_json"))
            profile = {"SS_WEBTEST_DIR": folder, "nu": "1", "array1": DEFAULTS["ss_basic_server"], "array2": "443", "array3": DEFAULTS["ss_basic_password"], "array4": "aes-128-gcm", "array13": "vmess"}
            for key, value in (DEFAULTS | {"ss_basic_v2ray_network": "ws", "ss_basic_fragment": "1"}).items():
                profile[key.replace("ss_basic_", "ssconf_basic_") + "_1"] = value
            script = 'ss_config_get(){ eval \'printf %s "${\'"$1"\'-}"\'; }\n' + functions + '\ncreate_v2ray_json\n'
            result = self.shell(script, profile)
            self.assertEqual(result.returncode, 0, result.stderr)
            actual = json.loads(Path(folder, "tmp_v2ray.json").read_text())["outbounds"]
            expected = self.config(ss_basic_v2ray_network="ws", ss_basic_fragment="1")
            self.assertEqual(actual, expected)

    def test_webtest_dispatch_is_independent_after_ss2022(self):
        with tempfile.TemporaryDirectory() as folder:
            capture = Path(folder, "dispatch")
            values = {"CAPTURE": str(capture), "SS_WEBTEST_DIR": folder}
            for number, (node_type, method, binary) in enumerate((("0", "2022-blake3-aes-128-gcm", ""), ("4", "", "Hysteria2"), ("4", "", "AnyTLS"), ("5", "", ""), ("3", "", "")), 1):
                for key, value in dict(type=node_type, method=method, trojan_binary=binary, server="127.0.0.1", port="443", mode="2", password="test").items():
                    values[f"ssconf_basic_{key}_{number}"] = value
            stubs = '\n'.join(f'{name}(){{ :; }}' for name in ("xray", "hysteria", "naive", "sleep", "kill", "ps", "rm", "speed_test_curl"))
            stubs += '\nbase64_decode(){ cat; }\nss_wait_core_ready(){ return 0; }\nss_process_start_time(){ echo 100; }\njq(){ return 1; }\n'
            stubs += '\ndbus(){ case "$1" in get) eval \'printf %s "${\'"$2"\'-}"\' ;; list) for k in $(compgen -v "$2"); do eval \'printf "%s=%s\\n" "$k" "${\'"$k"\'-}"\'; done ;; esac; }\n'
            stubs += '\nss_config_get(){ dbus get "$1"; }\nss_config_list(){ dbus list "$1"; }\n'
            stubs += '\nss_webtest_publish(){ :; }\nss_webtest_stop_core(){ :; }\nss_webtest_launch(){ "$@"; }\n'
            stubs += '\nanytls(){ echo "$nu:anytls" >> "$CAPTURE"; }\n'
            for name in ("create_ss2022_json", "create_hy2_json", "create_naive_json", "create_v2ray_json"):
                stubs += f'\n{name}(){{ echo "$nu:{name}" >> "$CAPTURE"; }}\n'
            funcs = "\n".join(function(WEB, n) for n in ("ss_webtest_node_record", "start_webtest"))
            result = self.shell(funcs + '\n' + stubs + '\nfor nu in 1 2 3 4 5; do start_webtest; done\nwait\n', values)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(capture.read_text().splitlines(), ["1:create_ss2022_json", "2:create_hy2_json", "3:anytls", "4:create_naive_json", "5:create_v2ray_json"])

    def test_socks5_argv_and_unsupported_plugin(self):
        source = (ROOT / "shadowsocks/scripts/ss_socks5.sh").read_text()
        script = function(source, "start_socks5") + '\nss-local(){ printf "%s\\n" "$@"; }\nss_wait_core_ready(){ :; }\nstart_socks5\n'
        values = {"ss_local_server": "127.0.0.1", "ss_local_port": "443", "ss_local_proxyport": "1082", "ss_local_password": 'p" & word',
                  "ss_local_method": "aes-128-gcm", "ss_local_v2ray_plugin": "2", "ss_local_v2ray_plugin_opts": "obfs=http;obfs-host=some host", "ss_local_acl": "1", "ss_basic_ss_v2ray_plugin": "0"}
        result = self.shell(script, values)
        self.assertEqual(result.returncode, 0, result.stderr)
        argv = result.stdout.splitlines()
        self.assertEqual(argv[argv.index("--plugin") + 1], "obfs-local")
        self.assertEqual(argv[argv.index("--plugin-opts") + 1], values["ss_local_v2ray_plugin_opts"])
        self.assertEqual(argv[argv.index("-k") + 1], values["ss_local_password"])
        self.assertEqual(argv[argv.index("-t") + 1], "600")
        custom = self.shell(script, values | {"ss_local_timeout": "123"}).stdout.splitlines()
        self.assertEqual(custom[custom.index("-t") + 1], "123")
        self.assertNotEqual(self.shell(script, values | {"ss_local_timeout": "0"}).returncode, 0)
        self.assertNotIn("-u", argv)
        self.assertNotEqual(self.shell(script, values | {"ss_local_v2ray_plugin": "1"}).returncode, 0)

    def test_webtest_ip_plugin_reset_and_ssr_auth_parameter(self):
        with tempfile.TemporaryDirectory() as folder:
            capture = Path(folder, "args")
            values = {"CAPTURE": str(capture), "SS_WEBTEST_DIR": folder}
            nodes = [dict(type="0", server="198.51.100.1"),
                     dict(type="0", server="node.example", ss_v2ray_plugin="2", ss_v2ray_plugin_opts="obfs=http;obfs-host=some host"),
                     dict(type="0", server="203.0.113.2", ss_v2ray_plugin="0"),
                     dict(type="1", server="198.51.100.2", rss_protocol="auth_chain_a", rss_protocol_param='123:p"ass')]
            for number, node in enumerate(nodes, 1):
                for key, value in (dict(method="aes-128-gcm", password='p"ass', mode="2", port="443") | node).items():
                    values[f"ssconf_basic_{key}_{number}"] = value
            stubs = f'. {shlex.quote(str(ROOT / "shadowsocks/scripts/ss_compat.sh"))}\n. {shlex.quote(str(ROOT / "shadowsocks/scripts/ss_dns.sh"))}\n' + r'''
dbus(){ case "$1" in get) eval 'printf %s "${'"$2"'-}"' ;; list) for k in $(compgen -v "$2"); do eval 'printf "%s=%s\n" "$k" "${'"$k"'-}"'; done ;; esac; }
ss_config_get(){ dbus get "$1"; }
ss_config_list(){ dbus list "$1"; }
base64_decode(){ cat; }
ss_webtest_publish(){ :; }
ss_webtest_stop_core(){ :; }
ss_webtest_launch(){ "$@"; }
ss-local(){
  printf 'node=%s:server=%s:' "$nu" "$(jq -r .server "$SS_WEBTEST_DIR/tmp_ss.json")" >> "$CAPTURE"
  printf '<%s>' "$@" >> "$CAPTURE"; printf '\n' >> "$CAPTURE"
}
rss-local(){ :; }
nslookup(){ return 1; }
resolveip(){ echo 192.0.2.1; }
ps(){ :; }; top(){ :; }; kill(){ :; }; rm(){ :; }; speed_test_curl(){ :; }
'''
            funcs = "\n".join(function(WEB, n) for n in ("ss_webtest_load_profile", "ss_webtest_node_record", "start_webtest"))
            result = self.shell(funcs + '\n' + stubs + '\nfor nu in 1 2 3 4; do start_webtest; done\n', values)
            self.assertEqual(result.returncode, 0, result.stderr)
            lines = capture.read_text().splitlines()
            self.assertIn('server=198.51.100.1:', lines[0])
            self.assertIn('server=192.0.2.1:', lines[1])
            self.assertIn('<--plugin-opts><obfs=http;obfs-host=some host>', lines[1])
            self.assertIn('server=203.0.113.2:', lines[2]); self.assertNotIn('--plugin', lines[2])
            ssr_cfg = json.loads(Path(folder, "tmp_ss.json").read_text())
            self.assertEqual(ssr_cfg["protocol_param"], '123:p"ass')
            self.assertEqual(ssr_cfg["password"], 'p"ass')

    @unittest.skipUnless(shutil.which("qemu-arm"), "ARM QEMU required")
    def test_firmware_jq_serializes_protocol_and_uri(self):
        wrapper = 'jq(){ qemu-arm ' + shlex.quote(str(ROOT / "shadowsocks/bin/jq")) + ' "$@"; }\n'
        result = self.shell(wrapper + 'ss_xray_outbounds trojan\n')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout)[0]["settings"]["servers"][0]["password"], DEFAULTS["ss_basic_password"])
        with tempfile.TemporaryDirectory() as folder:
            output = Path(folder, 'naive.json')
            result = self.shell(wrapper + f'ss_naive_write_config {shlex.quote(str(output))} socks://127.0.0.1:23456 https user "$ss_basic_password" example.com 443\n')
            self.assertEqual(result.returncode, 0, result.stderr)
            parsed = urllib.parse.urlsplit(json.loads(output.read_text())["proxy"])
            self.assertEqual(urllib.parse.unquote(parsed.password), DEFAULTS["ss_basic_password"])

    @unittest.skipUnless(shutil.which("qemu-arm"), "ARM QEMU required")
    def test_packaged_arm_core_accepts_supported_configs_and_fragment(self):
        with tempfile.TemporaryDirectory() as folder:
            for protocol, network in (("vmess", "tcp"), ("vmess", "ws"), ("vless", "grpc"), ("trojan", "tcp"), ("trojan-go", "ws")):
                with self.subTest(protocol=protocol, network=network):
                    output = Path(folder, "config.json")
                    result = self.shell(f'ss_xray_write_manual {protocol} {shlex.quote(str(output))} 23456 1 1 ""',
                                        {"ss_basic_v2ray_network": network, "ss_basic_fragment": "0" if protocol == "trojan-go" else "1", "ss_basic_trojan_network": "1"})
                    self.assertEqual(result.returncode, 0, result.stderr)
                    core = subprocess.run(["qemu-arm", str(ROOT / "shadowsocks/bin/xray"), "run", "-test", "-config=" + str(output)], capture_output=True, text=True, timeout=20)
                    self.assertEqual(core.returncode, 0, core.stdout + core.stderr)

    def test_xray_low_memory_policy_loopback_socks_sniffing_and_vision_mux_guard(self):
        with tempfile.TemporaryDirectory() as folder:
            cfg_off = Path(folder, "off.json")
            cfg_on = Path(folder, "on.json")
            res_off = self.shell(
                f'ss_xray_write_manual vless {shlex.quote(str(cfg_off))} 23456 1 1 ""',
                {"ss_basic_v2ray_network": "tcp", "ss_basic_v2ray_network_security": "tls",
                 "ss_basic_v2ray_network_flow": "xtls-rprx-vision-udp443",
                 "ss_basic_v2ray_mux_enable": "1", "ss_basic_xray_sniffing": "0"},
            )
            self.assertEqual(res_off.returncode, 0, res_off.stderr)
            self.assertIn("已自动关闭 Mux", res_off.stderr)
            data_off = json.loads(cfg_off.read_text())
            self.assertEqual(data_off["policy"]["levels"]["0"]["bufferSize"], 4)
            self.assertEqual(data_off["policy"]["levels"]["1"]["connIdle"], 180)
            self.assertFalse(data_off["outbounds"][0]["mux"]["enabled"])
            inbounds_off = {ib["tag"]: ib for ib in data_off["inbounds"]}
            self.assertEqual(inbounds_off["in-socks"]["listen"], "127.0.0.1")
            self.assertNotIn("sniffing", inbounds_off["in-redir"])
            self.assertNotIn("sniffing", inbounds_off["in-tproxy"])

            res_on = self.shell(
                f'ss_xray_write_manual vless {shlex.quote(str(cfg_on))} 23456 1 1 ""',
                {"ss_basic_v2ray_network": "tcp", "ss_basic_v2ray_network_security": "tls",
                 "ss_basic_v2ray_network_flow": "xtls-rprx-vision-udp443",
                 "ss_basic_xray_sniffing": "1"},
            )
            self.assertEqual(res_on.returncode, 0, res_on.stderr)
            data_on = json.loads(cfg_on.read_text())
            inbounds_on = {ib["tag"]: ib for ib in data_on["inbounds"]}
            self.assertEqual(inbounds_on["in-redir"]["sniffing"],
                             {"enabled": True, "destOverride": ["http", "tls"], "routeOnly": False})
            self.assertNotIn("sniffing", inbounds_on["in-tproxy"])
            self.assertNotIn("sniffing", inbounds_on["in-socks"])
            if shutil.which("qemu-arm"):
                env = dict(os.environ, GOMEMLIMIT="80MiB", GOGC="50")
                core = subprocess.run(["qemu-arm", str(ROOT / "shadowsocks/bin/xray"), "run", "-test", "-config=" + str(cfg_on)],
                                      env=env, capture_output=True, text=True, timeout=20)
                self.assertEqual(core.returncode, 0, core.stdout + core.stderr)

    def test_create_v2ray_json_manual_succeeds_with_stdout_echo_date_and_sniffing_off(self):
        # Firmware base.sh echo_date writes to stdout. Manual VLESS+Vision+Mux with sniffing=0
        # must return 0 (never trigger close_in_five), pass xray run -test, and must not corrupt JSON with log lines.
        with tempfile.TemporaryDirectory() as folder:
            cfg = Path(folder, "v2ray.json")
            cfg_tmp = Path(folder, "v2ray_tmp.json")
            bin_dir = Path(folder, "bin")
            bin_dir.mkdir()
            (bin_dir / "xray").write_text("fake-xray-binary")
            md5_file = Path(folder, "xray.md5")
            for sniff in ("0", "1"):
                with self.subTest(sniff=sniff):
                    script = (
                        f'. {shlex.quote(str(ROOT / "shadowsocks/scripts/ss_compat.sh"))}\n'
                        f'. {shlex.quote(str(HELPER))}\n'
                        'echo_date(){ printf "LOG: %s\\n" "$*"; }\n'
                        'close_in_five(){ echo CLOSED_IN_FIVE; exit 90; }\n'
                        'xray(){ [ "$1" = run ] && [ "$2" = -test ]; }\n'
                        + function(RUNTIME, "ss_xray_memlimit") + "\n"
                        + function(RUNTIME, "ss_xray_test_config") + "\n"
                        + function(RUNTIME, "create_v2ray_json") + "\n"
                        + "\n".join(f"{k}={shlex.quote(str(v))}" for k, v in (DEFAULTS | {
                            "SS_BIN_DIR": str(bin_dir),
                            "SS_XRAY_TEST_MD5_FILE": str(md5_file),
                            "V2RAY_CONFIG_FILE": str(cfg),
                            "V2RAY_CONFIG_FILE_TMP": str(cfg_tmp),
                            "ss_basic_v2ray_use_json": "0",
                            "ss_basic_v2ray_protocol": "vless",
                            "ss_basic_v2ray_network": "tcp",
                            "ss_basic_v2ray_network_security": "tls",
                            "ss_basic_v2ray_network_flow": "xtls-rprx-vision",
                            "ss_basic_v2ray_mux_enable": "1",
                            "ss_basic_xray_sniffing": sniff,
                            "ss_foreign_dns": "3",
                            "mangle": "1",
                        }).items())
                        + "\ncreate_v2ray_json\n"
                    )
                    res = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=15)
                    self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
                    self.assertNotIn("CLOSED_IN_FIVE", res.stdout)
                    self.assertIn("已自动关闭 Mux", res.stderr)
                    self.assertIn("Xray配置文件通过测试", res.stdout)
                    data = json.loads(cfg.read_text())
                    self.assertFalse(data["outbounds"][0]["mux"]["enabled"])
                    redir = next(ib for ib in data["inbounds"] if ib["tag"] == "in-redir")
                    self.assertEqual("sniffing" in redir, sniff == "1")


if __name__ == "__main__":
    unittest.main()
