"""Per-node HY2 migration and real runtime/webtest JSON generation, without a router."""
import base64
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import tempfile
import unittest

from test_retired_features import CLEANUP, STARTUP, function

ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / "shadowsocks/scripts/ss_hy2.sh"
MAIN = (ROOT / "shadowsocks/ss/ssconfig.sh").read_text()
WEB = (ROOT / "shadowsocks/scripts/ss_webtest.sh").read_text()
LEGACY = ("global_json", "cc_mode", "fast_open", "lazy")
DEFAULT = {"bandwidth": {"up": "100 mbps", "down": "200 mbps"}}

# These configuration-generation fixtures have no prior plugin ingress. Real
# HOLD entry/exit reads empty built-in tables and never calls the host firewall.
COLD_FIREWALL = r'''
iptables(){
  case "$*" in
    '-t nat -S') printf '%s\n' '-P PREROUTING ACCEPT' '-P INPUT ACCEPT' '-P OUTPUT ACCEPT' '-P POSTROUTING ACCEPT' ;;
    '-t mangle -S') printf '%s\n' '-P PREROUTING ACCEPT' '-P INPUT ACCEPT' '-P FORWARD ACCEPT' '-P OUTPUT ACCEPT' '-P POSTROUTING ACCEPT' ;;
    '-t filter -S') printf '%s\n' '-P INPUT ACCEPT' '-P FORWARD ACCEPT' '-P OUTPUT ACCEPT' ;;
    *) printf 'unexpected fixture iptables: %s\n' "$*" >&2; return 97 ;;
  esac
}
ipset(){
  case "$*" in '-X ss_hold_'*) return 0 ;; esac
  printf 'unexpected fixture ipset: %s\n' "$*" >&2; return 97
}
'''


def encoded(value):
    return base64.b64encode(json.dumps(value, separators=(",", ":")).encode()).decode()


def node(index, value=None, mode="brutal", fast="1", lazy="1"):
    return {f"ssconf_basic_hy2_{key}_{index}": item for key, item in {
        "json": encoded(DEFAULT if value is None else value), "cc_mode": mode,
        "fast_open": fast, "lazy": lazy,
    }.items()}


def endpoint(index, server=None, port="443", password=None, sni=None, insecure="0"):
    return {f"ssconf_basic_{key}_{index}": value for key, value in {
        "type": "4", "trojan_binary": "Hysteria2", "server": server or f"node-{index}.example",
        "port": port, "password": base64.b64encode((password or f"auth-{index}").encode()).decode(),
        "trojan_sni": sni or f"sni-{index}.example", "allowinsecure": insecure,
    }.items()}


def old_settings(value=None, mode="", fast="0", lazy="1"):
    return {"ss_basic_hy2_global_json": encoded(DEFAULT if value is None else value),
            "ss_basic_hy2_cc_mode": mode, "ss_basic_hy2_fast_open": fast, "ss_basic_hy2_lazy": lazy}


def definitions(source):
    return "\n".join(re.findall(r"(?ms)^[a-zA-Z_][\w]*\(\)\s*\{.*?^\}", source))


MOCK = r'''
declare -A DB
dbus(){
  local key value
  case "$1" in
    get) printf '%s' "${DB[$2]}" ;;
    list) for key in "${!DB[@]}"; do [[ "$key" == "$2"* ]] && printf '%s=%s\n' "$key" "${DB[$key]}"; done ;;
    set)
      key=${2%%=*}; value=${2#*=}
      [ "$key" != "$FAIL_KEY" ] || return 1
      DB[$key]=$value ;;
    remove) unset 'DB[$2]' ;;
    *) echo "Unexpected dbus action" >&2; return 99 ;;
  esac
  return 0
}
base64_decode(){ base64 -d; }
echo_date(){ :; }
hy2_core_version(){ echo 2.14.0; }
hy2_webtest_core_version(){ echo 2.14.0; }
versioncmp(){ echo 0; }
'''


class Hy2NodeTests(unittest.TestCase):
    def run_script(self, values, body, *, sources="", folder=None):
        assignments = "\n".join(f"DB[{shlex.quote(key)}]={shlex.quote(str(value))}" for key, value in values.items())
        compat = ROOT / "shadowsocks/scripts/ss_compat.sh"
        script = f'. {shlex.quote(str(compat))}\n' + sources + "\n" + MOCK + f'\n. {shlex.quote(str(HELPER))}\n' + assignments + "\n" + body
        script += '\nprintf "\\nDATABASE\\n"\ndbus list ss | sort\n'
        result = subprocess.run(["bash"], input=script, capture_output=True, text=True, timeout=20,
                                cwd=folder or ROOT)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(result.stderr, "", result.stderr)
        output, database = result.stdout.rsplit("\nDATABASE\n", 1)
        return output, dict(line.split("=", 1) for line in database.splitlines())

    def test_legacy_all_hy2_nodes_migrate_idempotently_and_keep_other_data(self):
        custom = {"bandwidth": {"up": "27 mbps", "down": "61 mbps"},
                  "obfs": {"type": "salamander", "salamander": {"password": "node-secret"}}}
        original = {**old_settings(custom), "ssconf_basic_type_1": "4", "ssconf_basic_trojan_binary_1": "Hysteria2",
                    "ssconf_basic_trojan_binary_2": "Hysteria2",  # old backup without type
                    "ssconf_basic_type_3": "3", "ssconf_basic_trojan_binary_3": "Hysteria2",
                    "ssconf_basic_type_4": "4", "ssconf_basic_trojan_binary_4": "Trojan",
                    "ssconf_basic_password_1": "password-preserved", "ssconf_basic_server_1": "a.example"}
        _, actual = self.run_script(original, "ss_hy2_migrate_legacy || exit 1\nss_hy2_migrate_legacy || exit 2")
        for index in (1, 2):
            for key, value in node(index, custom, fast="0").items():
                self.assertEqual(actual[key], value)
        self.assertFalse(any(key.startswith("ssconf_basic_hy2_") and key.endswith(("_3", "_4")) for key in actual))
        self.assertFalse(any("ss_basic_hy2_" + suffix in actual for suffix in LEGACY))
        for key, value in original.items():
            if not key.startswith("ss_basic_hy2_"):
                self.assertEqual(actual[key], value)

    def test_partial_independent_node_never_inherits_shared_values(self):
        initial = {**old_settings({"congestion": {"type": "reno"}}),
                   "ssconf_basic_type_2": "4", "ssconf_basic_trojan_binary_2": "Hysteria2",
                   "ssconf_basic_hy2_fast_open_2": "0"}
        _, actual = self.run_script(initial, "ss_hy2_migrate_legacy || exit 1\nss_hy2_init_node 2 || exit 2")
        for key, value in node(2, fast="0").items():
            self.assertEqual(actual[key], value)

    def test_bbr_empty_json_and_false_switches_survive_init_and_load(self):
        initial = {**node(2, {}, "bbr", "0", "0"), **endpoint(2)}
        output, actual = self.run_script(initial, 'ss_hy2_load_profile 2 || exit 1\nprintf "%s|%s|%s|%s" "$HY2_NODE_JSON" "$HY2_NODE_CC_MODE" "$HY2_NODE_FAST_OPEN" "$HY2_NODE_LAZY"')
        self.assertEqual(actual, initial)
        self.assertEqual(output, "e30=|bbr|0|0")

    def test_mode_inference_and_new_node_defaults(self):
        for value, mode in (({}, "bbr"), ({"congestion": {"type": "reno"}}, "reno"),
                            ({"obfs": {"type": "salamander", "salamander": {"password": "obfs-secret"}}}, "bbr"),
                            (DEFAULT, "brutal")):
            with self.subTest(mode=mode, value=value):
                _, actual = self.run_script({"ssconf_basic_hy2_json_1": encoded(value)},
                                            "ss_hy2_init_node 1 || exit 1\nss_hy2_init_node 2 || exit 2")
                self.assertEqual(actual["ssconf_basic_hy2_cc_mode_1"], mode)
                for key, item in node(2).items():
                    self.assertEqual(actual[key], item)

    def test_missing_legacy_and_similarly_named_extension_are_noops(self):
        initial = {"ss_basic_type": "4", "ss_basic_trojan_binary": "Hysteria2",
                   "ss_basic_hy2_cc_mode_backup": "brutal"}
        _, actual = self.run_script(initial, "ss_hy2_migrate_legacy || exit 1")
        self.assertEqual(actual, initial)

    def test_legacy_current_without_node_list_uses_reserved_zero_only(self):
        initial = {**old_settings({}, "bbr", "0", "0"),
                   "ss_basic_type": "4", "ss_basic_trojan_binary": "Hysteria2"}
        for selection, target in (("", 0), ("8", 8), ("bad", 0)):
            with self.subTest(selection=selection):
                _, actual = self.run_script({**initial, "ssconf_basic_node": selection}, "ss_hy2_migrate_legacy || exit 1")
                for key, value in node(target, {}, "bbr", "0", "0").items():
                    self.assertEqual(actual[key], value)
                self.assertNotIn(f"ssconf_basic_name_{target}", actual)

    def test_failed_write_rolls_back_and_retry_retains_exact_legacy_json(self):
        custom = {"bandwidth": {"up": "17 mbps", "down": "29 mbps"},
                  "obfs": {"type": "salamander", "salamander": {"password": "saved-secret"}}}
        initial = {**old_settings(custom, "brutal", "0", "0"),
                   "ssconf_basic_type_1": "4", "ssconf_basic_trojan_binary_1": "Hysteria2"}
        body = '''
FAIL_KEY=ssconf_basic_hy2_json_1
if ss_hy2_migrate_legacy; then exit 1; fi
if ss_hy2_has_node_settings 1; then exit 2; fi
[ "$(dbus get ss_basic_hy2_global_json)" = "$EXPECTED" ] || exit 3
FAIL_KEY=
ss_hy2_migrate_legacy || exit 4
'''
        _, actual = self.run_script(initial, f"EXPECTED={shlex.quote(encoded(custom))}\n" + body)
        for key, value in node(1, custom, "brutal", "0", "0").items():
            self.assertEqual(actual[key], value)

    def test_bad_legacy_json_is_kept_and_bad_node_does_not_block_other_node(self):
        initial = {"ss_basic_hy2_global_json": "aW52YWxpZA==", **node(1, {}, "bbr", "0", "1"),
                   **node(2), "ssconf_basic_hy2_json_2": "bad"}
        output, actual = self.run_script(initial, '''
if ss_hy2_migrate_legacy; then exit 1; fi
ss_hy2_init_node 1 || exit 2
if ss_hy2_init_node 2; then exit 3; fi
''')
        self.assertEqual(output, "")
        self.assertEqual(actual, initial)

    def test_invalid_indices_do_not_mutate(self):
        initial = {**node(1), **node(10), "ssconf_basic_password_1": "keep", "ssconf_basic_hy2_json_1_extra": "keep"}
        _, actual = self.run_script(initial, '''
for bad in '' 01 -1 '1;bad' '1_2'; do
  if ss_hy2_init_node "$bad" || ss_hy2_load_profile "$bad"; then exit 2; fi
done
''')
        self.assertEqual(actual, initial)

    def test_pending_conflict_does_not_merge_legacy_into_user_partial_node(self):
        initial = {**node(1), "ssconf_basic_hy2_fast_open_1": "0",
                   "ssconf_basic_hy2_migrate_pending_1": "v1|" + encoded(DEFAULT) + "|brutal|1|1"}
        _, actual = self.run_script(initial, "if ss_hy2_init_node 1; then exit 1; fi")
        self.assertEqual(actual, initial)

    def generation_sources(self, directory):
        main = definitions(MAIN)
        web = definitions(WEB).replace("create_hy2_json(){", "web_create_hy2_json(){")
        # Keep only HY2 web functions and shared boolean helper, avoiding unrelated duplicate definitions.
        web = "\n".join(re.findall(r"(?ms)^(?:hy2_webtest_\w+|web_create_hy2_json|get_function_switch)\(\)\s*\{.*?^\}", web))
        return f"SS_WEBTEST_DIR={shlex.quote(str(directory))}\n" + main + "\n" + web.replace("/tmp/", str(directory) + "/")

    def test_runtime_and_webtest_switch_between_distinct_real_node_configs(self):
        a = {"bandwidth": {"up": "41 mbps", "down": "83 mbps"},
             "obfs": {"type": "salamander", "salamander": {"password": "only-node-a"}}}
        initial = {**node(1, a, "brutal", "1", "0"), **node(2, {}, "bbr", "0", "1"),
                   **node(3, {"congestion": {"type": "reno"}}, "reno", "0", "0"),
                   **endpoint(1), **endpoint(2), **endpoint(3)}
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            body = f'HY2_CONFIG_FILE={shlex.quote(str(folder / "runtime.json"))}\nHY2_GLOBAL_CONFIG_FILE={shlex.quote(str(folder / "options.json"))}\n'
            body += '''
ss_basic_type=4; ss_basic_trojan_binary=Hysteria2; ss_basic_port=443; ss_basic_allowinsecure=0
for nu in 1 2 3 1; do
  dbus set "ssconf_basic_node=$nu"
  dbus set "ss_basic_server=node-$nu.example"
  ss_basic_password="auth-$nu"; ss_basic_trojan_sni="sni-$nu.example"
  create_hy2_json || exit 1
  cp "$HY2_CONFIG_FILE" "runtime-$nu.json"
  array1="node-$nu.example"; array2=443; array3="auth-$nu"
  eval "ssconf_basic_trojan_sni_$nu=sni-$nu.example"
  web_create_hy2_json || exit 2
'''
            body += f'  cp {shlex.quote(str(folder / "tmp_hysteria.json"))} "web-$nu.json"\ndone\n'
            _, actual = self.run_script(initial, body, sources=self.generation_sources(folder), folder=folder)
            for index, options, fast, lazy in ((1, a, True, False), (2, {}, False, True),
                                                (3, {"congestion": {"type": "reno"}}, False, False)):
                for kind in ("runtime", "web"):
                    config = json.loads((folder / f"{kind}-{index}.json").read_text())
                    self.assertEqual(config["server"], f"node-{index}.example:443")
                    self.assertEqual(config["auth"], f"auth-{index}")
                    self.assertIs(config["fastOpen"], fast)
                    self.assertIs(config["lazy"], lazy)
                    subset = {key: value for key, value in config.items() if key in ("bandwidth", "congestion", "obfs")}
                    self.assertEqual(subset, options)
            for key, value in initial.items():
                self.assertEqual(actual[key], value)

    def test_wan_start_rebuilds_current_hy2_config(self):
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            config = folder / "current.json"
            config.write_text('{"server":"stale-node.example:443"}')
            inert = set(CLEANUP + STARTUP) - {"create_hy2_json", "hy2_prepare_current_profile"}
            helpers = "\n".join(f"{name}(){{ :; }}" for name in inert)
            body = helpers + COLD_FIREWALL + '''
ps(){ echo '/bin/sh /jffs/scripts/wan-start'; }
nvram(){ :; }
is_retired_haproxy_node(){ return 1; }
is_retired_xray_aggregate_node(){ return 1; }
close_in_five(){ exit 9; }
ss_basic_type=4; ss_basic_trojan_binary=Hysteria2; ss_basic_port=443; ss_basic_password=current-auth
'''
            body += f'SS_FIREWALL_HOLD_FILE={shlex.quote(str(folder / "hold.expected"))}\n'
            body += f'HY2_CONFIG_FILE={shlex.quote(str(config))}\nHY2_GLOBAL_CONFIG_FILE={shlex.quote(str(folder / "options.json"))}\napply_ss || exit 1\n'
            sources = definitions(MAIN) + f'\n. {shlex.quote(str(ROOT / "shadowsocks/scripts/ss_quic_guard.sh"))}\n'
            self.run_script({**node(2, {}, "bbr", "0", "0"), **endpoint(2, "current-node.example"), "ssconf_basic_node": "2", "ss_basic_server": "stale.example"},
                            body, sources=sources, folder=folder)
            current = json.loads(config.read_text())
            self.assertEqual(current["server"], "current-node.example:443")
            self.assertFalse(current["fastOpen"])
            self.assertNotIn("bandwidth", current)

    def test_direct_script_upgrade_migrates_before_runtime_or_webtest_generation(self):
        custom = {"obfs": {"type": "salamander", "salamander": {"password": "legacy-obfs"}}}
        initial = {**old_settings(custom, "", "0", "0"), "ssconf_basic_node": "1",
                   "ss_basic_type": "4", "ss_basic_trojan_binary": "Hysteria2", "ss_basic_server": "node.example",
                   **endpoint(1, "node.example", password="auth")}
        for entry in ("create_hy2_json", "web_create_hy2_json"):
            with self.subTest(entry=entry), tempfile.TemporaryDirectory() as temporary:
                folder = Path(temporary)
                body = f'HY2_CONFIG_FILE={shlex.quote(str(folder / "runtime.json"))}\nHY2_GLOBAL_CONFIG_FILE={shlex.quote(str(folder / "options.json"))}\n'
                body += '''
ss_basic_type=4; ss_basic_trojan_binary=Hysteria2; ss_basic_port=443; ss_basic_password=auth
nu=1; array1=node.example; array2=443; array3=auth
'''
                _, actual = self.run_script(initial, body + f"{entry} || exit 1\n",
                                            sources=self.generation_sources(folder), folder=folder)
                config = json.loads((folder / ("runtime.json" if entry == "create_hy2_json" else "tmp_hysteria.json")).read_text())
                self.assertEqual(config["obfs"], custom["obfs"])
                self.assertFalse(config["fastOpen"])
                self.assertFalse(config["lazy"])
                self.assertNotIn("bandwidth", config)
                self.assertEqual(actual["ssconf_basic_hy2_cc_mode_1"], "bbr")
                self.assertFalse(any("ss_basic_hy2_" + suffix in actual for suffix in LEGACY))

    def test_bad_shared_and_other_node_do_not_block_independent_runtime_and_webtest(self):
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            initial = {**node(1, {}, "bbr", "0", "1"), "ssconf_basic_node": "1",
                       "ss_basic_server": "independent.example", "ss_basic_hy2_global_json": "invalid",
                       **node(2), "ssconf_basic_hy2_json_2": "invalid", **endpoint(1, "independent.example")}
            body = f'HY2_CONFIG_FILE={shlex.quote(str(folder / "runtime.json"))}\nHY2_GLOBAL_CONFIG_FILE={shlex.quote(str(folder / "options.json"))}\n'
            body += '''
ss_basic_type=4; ss_basic_trojan_binary=Hysteria2; ss_basic_port=443; ss_basic_password=auth
nu=1; array1=independent.example; array2=443; array3=auth
create_hy2_json || exit 1
web_create_hy2_json || exit 2
'''
            _, actual = self.run_script(initial, body, sources=self.generation_sources(folder), folder=folder)
            self.assertEqual(actual, initial)
            for name in ("runtime.json", "tmp_hysteria.json"):
                config = json.loads((folder / name).read_text())
                self.assertNotIn("bandwidth", config)
                self.assertFalse(config["fastOpen"])

    def test_reused_id_uses_entire_new_node_for_runtime_and_webtest(self):
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            initial = {**node(1, {}, "bbr", "0", "1"), **endpoint(1, "b.example", "2443", "auth-B", "sni-b.example", "1"),
                       "ssconf_basic_node": "1", "ss_basic_server": "a.example"}
            body = f'HY2_CONFIG_FILE={shlex.quote(str(folder / "runtime.json"))}\nHY2_GLOBAL_CONFIG_FILE={shlex.quote(str(folder / "options.json"))}\n'
            body += '''
ss_basic_type=4; ss_basic_trojan_binary=Hysteria2; ss_basic_server=a.example
ss_basic_port=1443; ss_basic_password=auth-A; ss_basic_trojan_sni=sni-a.example; ss_basic_allowinsecure=0
nu=1; array1=a.example; array2=1443; array3=auth-A; ssconf_basic_trojan_sni_1=sni-a.example
create_hy2_json || exit 1
web_create_hy2_json || exit 2
'''
            self.run_script(initial, body, sources=self.generation_sources(folder), folder=folder)
            for name in ("runtime.json", "tmp_hysteria.json"):
                config = json.loads((folder / name).read_text())
                self.assertEqual(config["server"], "b.example:2443")
                self.assertEqual(config["auth"], "auth-B")
                self.assertEqual(config["tls"], {"sni": "sni-b.example", "insecure": True})
                self.assertFalse(config["fastOpen"])
                self.assertNotIn("bandwidth", config)

    def test_missing_or_other_protocol_node_never_falls_back_to_current(self):
        for extra in ({}, {"ssconf_basic_trojan_binary_1": "Trojan"},
                      {"ssconf_basic_trojan_binary_1": "Hysteria2", "ssconf_basic_type_1": "3"}):
            with self.subTest(extra=extra):
                initial = {**node(1), "ssconf_basic_node": "1", "ss_basic_type": "4", "ss_basic_trojan_binary": "Hysteria2",
                           "ss_basic_server": "old.example", "ss_basic_password": "YXV0aA==", "ss_basic_port": "443", **extra}
                self.run_script(initial, "if ss_hy2_load_profile 1 current; then exit 1; fi")

    def test_current_selection_changed_while_loading_profile_is_rejected(self):
        initial = {**node(1), **endpoint(1), "ssconf_basic_node": "2"}
        self.run_script(initial, "if ss_hy2_load_profile 1 current; then exit 1; fi")

    def test_zero_profile_uses_current_endpoint_and_only_zero_options(self):
        initial = {**node(0, {}, "bbr", "0", "0"), **node(1), **endpoint(1),
                   "ss_basic_type": "4", "ss_basic_trojan_binary": "Hysteria2", "ss_basic_server": "legacy.example",
                   "ss_basic_port": "3443", "ss_basic_password": "bGVnYWN5LWF1dGg=", "ss_basic_trojan_sni": "legacy-sni.example"}
        output, _ = self.run_script(initial, '''
ss_hy2_load_profile 0 current || exit 1
printf '%s|%s|%s|%s|%s' "$HY2_PROFILE_SERVER" "$HY2_PROFILE_PORT" "$HY2_PROFILE_PASSWORD" "$HY2_NODE_CC_MODE" "$HY2_NODE_FAST_OPEN"
''')
        self.assertEqual(output, "legacy.example|3443|legacy-auth|bbr|0")
        initial.pop("ss_basic_type")
        self.run_script(initial, "if ss_hy2_load_profile 0 current; then exit 1; fi")

    def test_apply_keeps_dns_and_generated_endpoint_on_one_snapshot(self):
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            inert = set(CLEANUP + STARTUP) - {"create_hy2_json", "hy2_prepare_current_profile", "resolv_server_ip"}
            helpers = "\n".join(f"{name}(){{ :; }}" for name in inert)
            body = helpers + COLD_FIREWALL + '''
ps(){ :; }; nvram(){ :; }
is_retired_haproxy_node(){ return 1; }; is_retired_xray_aggregate_node(){ return 1; }
close_in_five(){ exit 9; }
resolv_server_ip(){
  printf '%s' "$ss_basic_server" > dns-target
  dbus set ssconf_basic_node=2
  dbus set ssconf_basic_server_1=edited.example
  ss_basic_server=192.0.2.1
}
ss_basic_type=4; ss_basic_trojan_binary=Hysteria2; ss_basic_server=stale.example
'''
            body += f'SS_FIREWALL_HOLD_FILE={shlex.quote(str(folder / "hold.expected"))}\n'
            body += f'HY2_CONFIG_FILE={shlex.quote(str(folder / "runtime.json"))}\nHY2_GLOBAL_CONFIG_FILE={shlex.quote(str(folder / "options.json"))}\napply_ss || exit 1\n'
            sources = definitions(MAIN) + f'\n. {shlex.quote(str(ROOT / "shadowsocks/scripts/ss_quic_guard.sh"))}\n'
            self.run_script({**node(1), **endpoint(1), **node(2, {}, "bbr"), **endpoint(2), "ssconf_basic_node": "1"},
                            body, sources=sources, folder=folder)
            self.assertEqual((folder / "dns-target").read_text(), "node-1.example")
            config = json.loads((folder / "runtime.json").read_text())
            self.assertEqual(config["server"], "node-1.example:443")
            self.assertEqual(config["auth"], "auth-1")

    @unittest.skipUnless(shutil.which("qemu-arm"), "qemu-arm unavailable")
    def test_packaged_arm_jq_supports_helper_json_validation_and_inference(self):
        command = f'jq(){{ qemu-arm {shlex.quote(str(ROOT / "shadowsocks/bin/jq"))} "$@"; }}\n'
        _, actual = self.run_script({"ssconf_basic_hy2_json_1": "e30=", "ssconf_basic_hy2_fast_open_1": "0"},
                                    command + "ss_hy2_init_node 1 || exit 1\nss_hy2_init_node 2 || exit 2")
        self.assertEqual(actual["ssconf_basic_hy2_cc_mode_1"], "bbr")
        self.assertEqual(actual["ssconf_basic_hy2_fast_open_1"], "0")
        self.assertEqual(actual["ssconf_basic_hy2_cc_mode_2"], "brutal")


class Hy2CrashRecoveryTests(unittest.TestCase):
    def test_hard_kill_at_each_persisted_write_recovers_original_options(self):
        custom = {"bandwidth": {"up": "17 mbps", "down": "29 mbps"},
                  "obfs": {"type": "salamander", "salamander": {"password": "retained-secret"}}}
        for suffix in ("migrate_pending", "cc_mode", "fast_open", "lazy", "json"):
            with self.subTest(crash_after=suffix), tempfile.TemporaryDirectory() as temporary:
                folder = Path(temporary)
                database = folder / "db.json"
                initial = {**old_settings(custom, "brutal", "0", "0"), **endpoint(1),
                           "ssconf_basic_hy2_lazy_2": "0", **endpoint(2)}
                database.write_text(json.dumps(initial))
                tool = folder / "dbus"
                tool.write_text(r'''#!/usr/bin/env python3
import json, os, pathlib, signal, sys
p = pathlib.Path(os.environ['CRASH_TEST_DB'])
data = json.loads(p.read_text())
action, key = sys.argv[1:3]
if action == 'get': print(data.get(key, ''))
elif action == 'list':
    for name, value in data.items():
        if name.startswith(key): print(name + '=' + value)
elif action == 'set':
    key, value = key.split('=', 1); data[key] = value; p.write_text(json.dumps(data))
    if key == os.environ.get('CRASH_AFTER'): os.kill(os.getppid(), signal.SIGKILL)
elif action == 'remove': data.pop(key, None); p.write_text(json.dumps(data))
else: raise SystemExit(1)
''')
                tool.chmod(0o755)
                env = {**os.environ, "PATH": str(folder) + ":" + os.environ["PATH"],
                       "CRASH_TEST_DB": str(database), "CRASH_AFTER": f"ssconf_basic_hy2_{suffix}_1"}
                setup = f'base64_decode(){{ base64 -d; }}\n. {shlex.quote(str(HELPER))}\n'
                first = subprocess.run(["bash"], input=setup + "ss_hy2_migrate_legacy\n", env=env,
                                       text=True, capture_output=True, timeout=15)
                self.assertEqual(first.returncode, -9, first.stderr)
                self.assertIn("ssconf_basic_hy2_migrate_pending_1", json.loads(database.read_text()))
                env.pop("CRASH_AFTER")
                # Loading the interrupted node directly must recover before default filling.
                retry = subprocess.run(["bash"], input=setup + "ss_hy2_load_profile 1 || exit 1\nss_hy2_migrate_legacy || exit 2\n",
                                       env=env, text=True, capture_output=True, timeout=15)
                self.assertEqual(retry.returncode, 0, retry.stderr)
                actual = json.loads(database.read_text())
                for key, value in node(1, custom, "brutal", "0", "0").items():
                    self.assertEqual(actual[key], value)
                self.assertEqual(actual["ssconf_basic_hy2_lazy_2"], "0")
                self.assertNotIn("ssconf_basic_hy2_json_2", actual)
                self.assertNotIn("ssconf_basic_hy2_migrate_pending_1", actual)
                self.assertFalse(any("ss_basic_hy2_" + item in actual for item in LEGACY))


class Hy2RestoreTests(unittest.TestCase):
    def restore(self, backup):
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            scripts = folder / "koolshare/scripts"
            scripts.mkdir(parents=True)
            tools = folder / "tools"
            tools.mkdir()
            database = folder / "db.json"
            database.write_text("{}")
            executable = tools / "dbus"
            executable.write_text(r'''#!/usr/bin/env python3
import json, os, pathlib, sys
path = pathlib.Path(os.environ['HY2_TEST_DB'])
data = json.loads(path.read_text())
action, key = sys.argv[1:3]
if action == 'get': print(data.get(key, ''))
elif action == 'list':
    for name, value in data.items():
        if name.startswith(key): print(name + '=' + value)
elif action == 'set':
    key, value = key.split('=', 1); data[key] = value
elif action == 'remove': data.pop(key, None)
else: raise SystemExit(1)
if action in ('set', 'remove'): path.write_text(json.dumps(data))
''')
            executable.chmod(0o755)
            (tools / "sh").write_text('#!/bin/sh\nexec bash "$@"\n')
            (tools / "sh").chmod(0o755)
            (scripts / "base.sh").write_text('base64_decode(){ base64 -d; }\n')
            for name in ("ss_compat.sh", "ss_hy2.sh", "ss_migrate.sh"):
                (scripts / name).write_text((ROOT / "shadowsocks/scripts" / name).read_text())
            (folder / "koolshare/ss").mkdir()
            (folder / "koolshare/ss/version").write_text("test-version\n")
            (folder / "koolshare/ss/ssconfig.sh").write_text("exit 0\n")
            (scripts / "ss_lifecycle.sh").write_text("ss_lifecycle_lock(){ :; }\nss_lifecycle_unlock(){ :; }\n")
            (folder / "ss_conf_backup.txt").write_text("\n".join(f"{key}={value}" for key, value in backup.items()) + "\n")
            source = (ROOT / "shadowsocks/scripts/ss_conf_restore.sh").read_text()
            source = source.replace("/koolshare/", str(folder / "koolshare") + "/").replace("/tmp/ss_conf_", str(folder / "ss_conf_"))
            restore = scripts / "ss_conf_restore.sh"
            restore.write_text(source)
            env = {**os.environ, "PATH": str(tools) + ":" + os.environ["PATH"], "HY2_TEST_DB": str(database)}
            result = subprocess.run(["bash", "-O", "expand_aliases", str(restore)], env=env,
                                    capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertEqual(result.stderr, "")
            return json.loads(database.read_text())

    def test_real_restore_of_legacy_backup_migrates_two_nodes(self):
        custom = {"obfs": {"type": "salamander", "salamander": {"password": "legacy-secret"}}}
        backup = {**old_settings(custom, "", "0", "0"),
                  "ssconf_basic_trojan_binary_1": "Hysteria2", "ssconf_basic_type_1": "4",
                  "ssconf_basic_trojan_binary_2": "Hysteria2", "ssconf_basic_type_2": "4",
                  "ssconf_basic_password_1": "unchanged-password"}
        actual = self.restore(backup)
        for index in (1, 2):
            for key, value in node(index, custom, "bbr", "0", "0").items():
                self.assertEqual(actual[key], value)
        self.assertEqual(actual["ss_basic_enable"], "0")
        self.assertEqual(actual["ssconf_basic_password_1"], "unchanged-password")
        self.assertFalse(any("ss_basic_hy2_" + suffix in actual for suffix in LEGACY))

    def test_real_restore_of_new_backup_preserves_distinct_nodes(self):
        backup = {**node(1, {}, "bbr", "0", "1"), **node(2, DEFAULT, "brutal", "1", "0"),
                  "ssconf_basic_trojan_binary_1": "Hysteria2", "ssconf_basic_type_1": "4",
                  "ssconf_basic_trojan_binary_2": "Hysteria2", "ssconf_basic_type_2": "4"}
        actual = self.restore(backup)
        for key, value in backup.items():
            self.assertEqual(actual[key], value)
        self.assertFalse(any("ss_basic_hy2_" + suffix in actual for suffix in LEGACY))

    def test_real_restore_finishes_pending_migration_without_shared_source(self):
        custom = {"bandwidth": {"up": "19 mbps", "down": "31 mbps"}}
        backup = {**endpoint(1), "ssconf_basic_hy2_cc_mode_1": "brutal", "ssconf_basic_hy2_fast_open_1": "0",
                  "ssconf_basic_hy2_migrate_pending_1": "v1|" + encoded(custom) + "|brutal|0|0"}
        actual = self.restore(backup)
        for key, value in node(1, custom, "brutal", "0", "0").items():
            self.assertEqual(actual[key], value)
        self.assertNotIn("ssconf_basic_hy2_migrate_pending_1", actual)


if __name__ == "__main__":
    unittest.main(verbosity=2)
