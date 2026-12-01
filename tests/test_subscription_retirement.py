"""Exercise production import/reorder and DNS status paths with retired settings.

DBus and process lookups are mocked. Generated DBus-only restore scripts are
sourced into the same mock store. No router, real DBus, core or firewall is used.
"""
from pathlib import Path
import re
import shlex
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SUBSCRIPTION = (ROOT / "shadowsocks/scripts/ss_online_update.sh").read_text()
STATUS = (ROOT / "shadowsocks/scripts/ss_proc_status.sh").read_text()
CONFIG = (ROOT / "shadowsocks/ss/ssconfig.sh").read_text()
MIGRATE = (ROOT / "shadowsocks/scripts/ss_migrate.sh").read_text()
RETIRED = (
    "ss_kcp_support", "ss_udp_support", "ss_kcp_opts", "ss_sskcp_server",
    "ss_sskcp_port", "ss_ssudp_server", "ss_ssudp_port", "ss_ssudp_mtu",
    "ss_udp_opts", "use_kcp", "use_lb", "lbmode", "weight",
)
LINK = "YWVzLTEyOC1nY206cGFzcw==@198.51.100.1:8388#Audit"
MOCKS = r'''
declare -A DB
dbus(){
  local key
  case "$1" in
    get) printf '%s' "${DB[$2]-}" ;;
    set) DB[${2%%=*}]=${2#*=}; printf 'SET %s\n' "$2" >> "$AUDIT_LOG" ;;
    remove) unset 'DB[$2]' ;;
    list) for key in "${!DB[@]}"; do
      [[ "$key" == "$2"* ]] && printf '%s=%s\n' "$key" "${DB[$key]}"
    done ;;
    *) echo "Unexpected DBus action: $*" >&2; return 99 ;;
  esac
  return 0
}
echo_date(){ :; }
base64_decode(){ base64 -d; }
base64_encode(){ base64 -w0; }
usleep(){ :; }
sh(){ source "$1"; }
'''


def function(source, name):
    match = re.search(r"(?ms)^" + re.escape(name) + r"\(\)\s*\{.*?^\}", source)
    if not match:
        raise AssertionError(f"Missing production function: {name}")
    return match[0]


class SubscriptionRetirementTests(unittest.TestCase):
    def run_subscription(self, body, values=None):
        names = ("prepare", "remove_node_gap", "base64decode_link", "get_ss_config",
                 "add_ss_servers", "dbus_update_if_diff", "update_ss_config")
        source = MOCKS + "\n" + MIGRATE
        source += "\n" + "\n".join(function(SUBSCRIPTION, name) for name in names)
        with tempfile.TemporaryDirectory() as temporary:
            Path(temporary, "configs").mkdir()
            source = source.replace("/tmp/", temporary + "/")
            source = source.replace("/koolshare/configs/", temporary + "/configs/")
            source += f"\nAUDIT_LOG={shlex.quote(temporary + '/dbus.log')}\n"
            source += ': > "$AUDIT_LOG"\nssr_subscribe_mode=2\n'
            for key, value in (values or {}).items():
                source += f"DB[{shlex.quote(key)}]={shlex.quote(value)}\n"
            source += body.replace("/tmp/", temporary + "/")
            source += '\nfor key in "${!DB[@]}"; do printf "DB %s=%s\\n" "$key" "${DB[$key]}"; done\n'
            result = subprocess.run(["bash"], input=source, capture_output=True, text=True, timeout=15)
            log = Path(temporary, "dbus.log").read_text()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, "")
        values = dict(line[3:].split("=", 1) for line in result.stdout.splitlines() if line.startswith("DB "))
        return values, log

    def assert_no_retired_writes(self, values, log):
        for suffix in RETIRED:
            self.assertNotRegex(log, rf"SET ssconf_basic_{suffix}_\d+=")
            self.assertFalse(any(re.fullmatch(rf"ssconf_basic_{suffix}_[1-9]\d*", key) for key in values))

    def test_manual_and_subscription_ss_import_create_only_supported_fields(self):
        for group, index in (("", "1"), ("auditgroup", "1001")):
            with self.subTest(group=group):
                body = f'\nget_ss_config {shlex.quote(LINK)} {shlex.quote(group)}\n'
                body += 'add_ss_servers ' + ("1" if not group else "1000") + "\n"
                values, log = self.run_subscription(body)
                self.assertEqual(values[f"ssconf_basic_server_{index}"], "198.51.100.1")
                self.assertEqual(values[f"ssconf_basic_method_{index}"], "aes-128-gcm")
                self.assertEqual(values[f"ssconf_basic_port_{index}"], "8388")
                self.assertEqual(values[f"ssconf_basic_type_{index}"], "0")
                if group:
                    self.assertEqual(values[f"ssconf_basic_group_{index}"], group)
                self.assert_no_retired_writes(values, log)

    def test_existing_subscription_update_does_not_recreate_old_zero_flags(self):
        values = {"ssconf_basic_group_1001": "auditgroup", "ssconf_basic_port_1001": "8388",
                  "ss_basic_udp_sync": "3", "ss_lb_port": "1090"}
        body = f'\nget_ss_config {shlex.quote(LINK.replace(":8388", ":8443"))} auditgroup\n'
        body += r'''
printf '%s %s 1001 %s\n' "$server_base64" "$group_base64" "$remarks_base64" > /tmp/all_localservers
update_ss_config 1000
'''
        values, log = self.run_subscription(body, values)
        self.assertEqual(values["ssconf_basic_port_1001"], "8443")
        self.assertEqual(values["ssconf_basic_group_1001"], "auditgroup")
        self.assertEqual(values["ss_basic_udp_sync"], "3")
        self.assertEqual(values["ss_lb_port"], "1090")
        self.assert_no_retired_writes(values, log)

    def test_reordering_drops_retired_options_and_preserves_identity_and_transport(self):
        for entry in ("prepare", "remove_node_gap"):
            for old_index, new_index in (("4", "1"), ("1004", "1001")):
                with self.subTest(entry=entry, old_index=old_index):
                    values = {f"ssconf_basic_{suffix}_{old_index}": "legacy" for suffix in RETIRED}
                    supported = {"name": "LegacyNode", "server": "127.0.0.1", "port": "1090",
                                 "group": "subscription-A", "koolgame_udp": "1", "type": "2",
                                 "v2ray_network": "kcp", "v2ray_headtype_kcp": "wechat-video"}
                    values.update({f"ssconf_basic_{key}_{old_index}": val for key, val in supported.items()})
                    values.update({"ssconf_basic_node": old_index, "ss_basic_udp_sync": "3", "ss_lb_port": "1090"})
                    values, log = self.run_subscription(f'\nssconf_basic_node={old_index}\n{entry}\n', values)
                    for key, val in supported.items():
                        self.assertEqual(values[f"ssconf_basic_{key}_{new_index}"], val)
                    self.assertEqual(values["ssconf_basic_node"], new_index)
                    self.assertEqual(values["ss_basic_udp_sync"], "3")
                    self.assertEqual(values["ss_lb_port"], "1090")
                    self.assert_no_retired_writes(values, log)

    def test_already_contiguous_nodes_also_discard_old_settings(self):
        for entry in ("prepare", "remove_node_gap"):
            with self.subTest(entry=entry):
                seed = {"ssconf_basic_name_1": "Current", "ssconf_basic_type_1": "0",
                        "ssconf_basic_group_1": "subscription-A"}
                seed.update({f"ssconf_basic_{suffix}_1": "0" for suffix in RETIRED})
                values, log = self.run_subscription(f"\n{entry}\n", seed)
                self.assertEqual(values["ssconf_basic_name_1"], "Current")
                self.assertEqual(values["ssconf_basic_group_1"], "subscription-A")
                self.assert_no_retired_writes(values, log)


class DnsStatusRetirementTests(unittest.TestCase):
    def status(self, node_type, marker, rss_protocol=""):
        # Stop after the production process-status section, before all firewall
        # and filesystem diagnostics. Process lookups and version output are mocked.
        fragment = function(STATUS, "check_status").split('\n\techo ③ 检测iptbales工作状态：', 1)[0] + "\n}"
        script = function(STATUS, "get_status_node_type") + "\n"
        script += function(STATUS, "get_mode_name") + "\n" + function(STATUS, "get_dns_name") + "\n"
        script += r'''
pidof(){ echo 123; }
ps(){ :; }
dbus(){ :; }
echo_version(){ :; }
ss_foreign_dns=3
ss_dnschina=13
ss_basic_mode=2
'''
        for key, value in {"ss_basic_type": node_type, "ss_basic_koolgame_udp": marker,
                           "ss_basic_rss_protocol": rss_protocol}.items():
            script += f"{key}={shlex.quote(value)}\n"
        script += fragment + "\ncheck_status\n"
        result = subprocess.run(["bash"], input=script, capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, "")
        return result.stdout

    def test_supported_current_types_ignore_stale_koolgame_flags(self):
        for node_type in ("0", "1", "3", "4", "5"):
            for marker in ("", "0", "1"):
                with self.subTest(node_type=node_type, marker=marker):
                    output = self.status(node_type, marker)
                    self.assertRegex(output, r"dns2socks\s+工作中")
                    self.assertRegex(output, r"SmartDNS\s+工作中")
                    self.assertNotIn("已废弃", output)

    def test_retired_legacy_and_invalid_types_do_not_claim_proxy_dns_running(self):
        for node_type, marker in (("2", ""), ("2", "1"), ("", "1"), ("99", "1")):
            with self.subTest(node_type=node_type, marker=marker):
                output = self.status(node_type, marker)
                self.assertNotRegex(output, r"(?:dns2socks|SmartDNS)\s+工作中")
                if node_type != "99":
                    self.assertIn("已废弃", output)
                self.assertRegex(output, r"dnsmasq\s+工作中")

    def test_legacy_ssr_identity_has_same_precedence_as_startup(self):
        output = self.status("", "1", rss_protocol="auth_aes128_md5")
        self.assertIn("正在使用SSR-libev", output)
        self.assertRegex(output, r"dns2socks\s+工作中")

    def test_dns_eight_is_named_as_direct_dns_in_startup_and_status(self):
        for source in (CONFIG, STATUS):
            result = subprocess.run(["bash"], input=function(source, "get_dns_name") + "\nget_dns_name 8\n",
                                    capture_output=True, text=True, timeout=5)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.strip(), "直连 DNS（回国模式）")


if __name__ == "__main__":
    unittest.main(verbosity=2)
