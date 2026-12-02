"""Linux/WSL: scoped alias and DBus migrations in temporary filesystem trees."""

import json
import os
from pathlib import Path
import shlex
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / "shadowsocks/scripts/ss_migrate.sh"
ALIASES = {
    "bin/rss-tunnel": "bin/rss-local", "bin/base64": "bin/koolbox",
    "bin/shuf": "bin/koolbox", "bin/netstat": "bin/koolbox",
    "bin/base64_decode": "bin/base64_encode",
    "init.d/S89Socks5.sh": "scripts/ss_socks5.sh",
    "init.d/S99socks5.sh": "scripts/ss_socks5.sh",
}
NODE_OPTIONS = (
    "ss_kcp_support", "ss_udp_support", "ss_kcp_opts", "ss_sskcp_server", "ss_sskcp_port",
    "ss_ssudp_server", "ss_ssudp_port", "ss_ssudp_mtu", "ss_udp_opts", "use_kcp", "use_lb", "lbmode", "weight",
)


class MigrationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.folder = Path(self.temp.name)
        self.root = self.folder / "koolshare"
        for name in ("bin", "scripts", "init.d", "ss/postscripts"):
            (self.root / name).mkdir(parents=True)

    def run_helper(self, function, *, plugin_root=None):
        script = f'. {shlex.quote(str(HELPER))}\n{function} {shlex.quote(str(plugin_root or self.root))}\n'
        result = subprocess.run(["sh"], input=script, text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, "")

    def test_uninstall_removes_owned_absolute_and_relative_dangling_links(self):
        for index, (alias, target) in enumerate(ALIASES.items()):
            link = self.root / alias
            destination = str(self.root / target) if index % 2 else os.path.relpath(self.root / target, link.parent)
            link.symlink_to(destination)
        self.run_helper("ss_remove_owned_links")
        self.assertTrue(all(not (self.root / alias).is_symlink() for alias in ALIASES))

    def test_alias_cleanup_keeps_foreign_entries_and_does_not_touch_postscripts(self):
        # This tests alias cleanup only; full plugin uninstall retains its original data-removal behavior.
        snapshot = {}
        for index, alias in enumerate(ALIASES):
            path = self.root / alias
            if index % 3 == 0:
                path.write_text("user file")
                snapshot[path] = "file"
            elif index % 3 == 1:
                path.symlink_to(self.folder / "other-plugin" / path.name)
                snapshot[path] = "link"
            else:
                path.mkdir()
                snapshot[path] = "dir"
        trigger = self.root / "ss/postscripts/P-user.sh"
        trigger.write_text("#!/bin/sh\necho user\n")
        self.run_helper("ss_remove_owned_links")
        for path, kind in snapshot.items():
            self.assertTrue(path.is_symlink() if kind == "link" else path.is_dir() if kind == "dir" else path.is_file())
        self.assertEqual(trigger.read_text(), "#!/bin/sh\necho user\n")

    def test_ownership_handles_symlinked_koolshare_directory(self):
        alias_root = self.folder / "linked-koolshare"
        alias_root.symlink_to(self.root, target_is_directory=True)
        (self.root / "bin/base64_decode").symlink_to("../bin/base64_encode")
        (self.root / "bin/rss-tunnel").symlink_to(alias_root / "bin/rss-local")
        (self.root / "init.d/S99socks5.sh").symlink_to("../scripts/./ss_socks5.sh")
        self.run_helper("ss_remove_owned_links", plugin_root=alias_root)
        self.assertFalse((self.root / "bin/base64_decode").is_symlink())
        self.assertFalse((self.root / "bin/rss-tunnel").is_symlink())
        self.assertFalse((self.root / "init.d/S99socks5.sh").is_symlink())

    def test_installer_repairs_owned_old_target_and_preserves_foreign_collision(self):
        # The independent decoder replaces an older alias to this plugin's koolbox.
        (self.root / "bin/base64_decode").symlink_to("koolbox")
        foreign = self.folder / "other-plugin/netstat"
        (self.root / "bin/netstat").symlink_to(foreign)
        (self.root / "bin/shuf").write_text("user binary")
        (self.root / "init.d/S99socks5.sh").symlink_to(self.folder / "other-plugin/start.sh")
        self.run_helper("ss_install_owned_links")
        self.assertEqual(os.readlink(self.root / "bin/base64_decode"), str(self.root / "bin/base64_encode"))
        self.assertEqual(os.readlink(self.root / "bin/netstat"), str(foreign))
        self.assertEqual((self.root / "bin/shuf").read_text(), "user binary")
        self.assertEqual(os.readlink(self.root / "init.d/S99socks5.sh"), str(self.folder / "other-plugin/start.sh"))
        self.assertEqual(os.readlink(self.root / "bin/rss-tunnel"), str(self.root / "bin/rss-local"))

    def test_temp_pid_and_fifo_without_ownership_evidence_are_untouched(self):
        transient = self.folder / "tmp"
        transient.mkdir()
        for name in ("kcp.pid", "pdu.pid", "koolgame.pid", "haproxy.pid"):
            (transient / name).write_text("1234\n")
        os.mkfifo(transient / "fifo.file")
        self.run_helper("ss_remove_owned_links")
        self.assertEqual(len(list(transient.iterdir())), 5)

    def mock_dbus(self, initial):
        database = self.folder / "dbus.json"
        database.write_text(json.dumps(initial))
        tools = self.folder / "tools"
        tools.mkdir()
        executable = tools / "dbus"
        executable.write_text(r'''#!/usr/bin/env python3
import json, os, pathlib, sys
p = pathlib.Path(os.environ["MIGRATION_DB"])
data = json.loads(p.read_text())
action, key = sys.argv[1:3]
if action == "list":
    for name, value in sorted(data.items()):
        if name.startswith(key): print(name + "=" + value)
elif action == "get":
    print(data.get(key, ""))
elif action == "remove":
    data.pop(key, None)
elif action == "set":
    key, value = key.split("=", 1)
    data[key] = value
else:
    raise SystemExit("Unexpected dbus command")
if action in ("remove", "set"): p.write_text(json.dumps(data))
''')
        executable.chmod(0o755)
        return database, dict(os.environ, MIGRATION_DB=str(database), PATH=str(tools) + os.pathsep + os.environ["PATH"])

    def fixture_settings(self):
        retired = {
            "ss_online_action": "3", "ss_online_links": "encoded-provider-list",
            "ss_base64_links": "hy2://retired-import", "ss_online_group_1": "provider",
            "ss_online_group_100": "provider2", "ssr_subscribe_mode": "2",
            "ssr_subscribe_obfspara": "1", "ssr_subscribe_obfspara_val": "old-host",
            "ss_basic_node_update": "1", "ss_basic_node_update_day": "7", "ss_basic_node_update_hr": "3",
            "ss_basic_use_kcp": "1", "ss_basic_kcp_password": "old-secret",
            "ss_basic_udp_boost_enable": "1", "ss_basic_udpv1_password": "secret",
            "ss_basic_udpv2_fec": "20:10", "ss_basic_udp2raw_keeprule": "1",
            "ss_basic_udp_upstream_mtu": "1", "ss_basic_udp_upstream_mtu_value": "1400",
            "ss_lb_enable": "1", "ss_lb_passwd": "secret", "ss_lb_heartbeat": "1", "ss_kcp_node": "2",
        }
        for suffix in NODE_OPTIONS:
            retired[f"ss_basic_{suffix}"] = "old"
            for node in (1, 15, 1001):
                retired[f"ssconf_basic_{suffix}_{node}"] = "old"
        preserved = {
            "ssconf_basic_hy2_json_0": "e30=", "ssconf_basic_hy2_cc_mode_0": "bbr",
            "ssconf_basic_hy2_fast_open_0": "0", "ssconf_basic_hy2_lazy_0": "0",
            "ssconf_basic_hy2_json_1001": "e30=", "ssconf_basic_hy2_fast_open_1001": "0",
            "ss_online_group_01": "keep-unknown", "ss_online_group_backup": "keep-unknown",
            "ss_online_extension": "keep-unknown",
            "ss_lb_port": "1090", "ssconf_basic_koolgame_udp_1": "1", "ss_basic_koolgame_udp": "1",
            "ssconf_basic_group_1001": "subscription-group", "ssconf_basic_name_1": "saved-node",
            "ssconf_basic_server_1": "proxy.example", "ssconf_basic_password_1": "encoded-password",
            "ss_basic_udp_sync": "2", "ss_basic_udp_sync_game_port": "3074",
            "ss_basic_v2ray_headtype_kcp": "none", "ssconf_basic_v2ray_headtype_kcp_1": "none",
            "ss_basic_kcp_user_extension": "keep-unknown", "ss_lb_user_extension": "keep-unknown",
            "ssconf_basic_weight_0": "keep", "ssconf_basic_weight_01": "keep",
            "ssconf_basic_weight_1_extra": "keep", "ssconf_basic_weight_backup": "keep",
        }
        return retired, preserved

    def test_explicit_settings_migration_is_idempotent_and_preserves_node_identity(self):
        retired, preserved = self.fixture_settings()
        database, env = self.mock_dbus({**retired, **preserved})
        script = f'. {shlex.quote(str(HELPER))}\nss_remove_retired_settings\nss_remove_retired_settings\n'
        result = subprocess.run(["sh"], input=script, text=True, env=env, capture_output=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, "")
        self.assertEqual(json.loads(database.read_text()), preserved)

    def run_restore(self, backup, env):
        scratch = self.folder / "scratch"
        scratch.mkdir()
        if backup is not None:
            (scratch / "ss_conf_backup.txt").write_text(backup if isinstance(backup, str) else "\n".join(f"{k}={v}" for k, v in backup.items()) + "\n")
        (self.root / "ss/version").write_text("5.3.2\n")
        (self.root / "scripts/base.sh").write_text("")
        (self.root / "scripts/ss_lifecycle.sh").write_text("ss_lifecycle_lock(){ :; }\nss_lifecycle_unlock(){ :; }\n")
        (self.root / "ss/ssconfig.sh").write_text('printf "%s\\n" "$1" >> "$RESTORE_TRACE"\n[ "$RESTORE_STOP_FAIL" != 1 ] || [ "$1" != stop ]\n')
        env = {**env, "RESTORE_TRACE": str(self.folder / "restore.trace")}
        (self.root / "scripts/ss_compat.sh").write_text(HELPER.with_name("ss_compat.sh").read_text())
        (self.root / "scripts/ss_migrate.sh").write_text(HELPER.read_text())
        (self.root / "scripts/ss_hy2.sh").write_text((ROOT / "shadowsocks/scripts/ss_hy2.sh").read_text())
        source = (ROOT / "shadowsocks/scripts/ss_conf_restore.sh").read_text()
        source = source.replace("/koolshare/", str(self.root) + "/")
        source = source.replace("/tmp/ss_conf_", str(scratch / "ss_conf_"))
        restore = self.root / "scripts/ss_conf_restore.sh"
        restore.write_text(source)
        # The firmware /bin/sh supports source; use bash for this host-side adapter.
        wrapper = self.folder / "tools/sh"
        wrapper.write_text('#!/bin/sh\nexec bash "$@"\n')
        wrapper.chmod(0o755)
        return subprocess.run(["bash", "-O", "expand_aliases", str(restore)], env=env, text=True, capture_output=True, timeout=30)

    def test_real_restore_cleans_retired_settings_after_loading_backup(self):
        retired, preserved = self.fixture_settings()
        retired["ss_basic_online_links_goss"] = "1"
        database, env = self.mock_dbus({"ss_basic_enable": "1"})
        result = self.run_restore({**retired, **preserved}, env)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, "")
        actual = json.loads(database.read_text())
        self.assertFalse(set(retired).intersection(actual))
        for key, value in preserved.items():
            self.assertEqual(actual[key], value, key)
        self.assertEqual(actual["ss_basic_enable"], "0")
        self.assertEqual(actual["ss_basic_version_local"], "5.3.2")
        self.assertEqual(actual["ss_basic_update_proxy"], "1")

    def test_failed_restore_migration_restores_original_configuration(self):
        original = {"ss_basic_enable": "1", "ss_basic_server": "old.example.com"}
        database, env = self.mock_dbus(original)
        executable = self.folder / "tools/dbus"
        executable.write_text(executable.read_text().replace(
            'elif action == "set":',
            'elif action == "set":\n    if key.startswith("ss_basic_update_proxy="): raise SystemExit(1)'))
        result = self.run_restore({"ss_basic_enable": "1", "ss_basic_online_links_goss": "1"}, env)
        self.assertNotEqual(result.returncode, 0)
        actual = json.loads(database.read_text())
        self.assertEqual(actual, original)
        self.assertEqual((self.folder / "restore.trace").read_text().splitlines(), ["stop", "start"])

    def test_missing_backup_preserves_original_without_stopping(self):
        original = {"ss_basic_enable": "1", "ss_basic_server": "working.example.com"}
        database, env = self.mock_dbus(original)
        result = self.run_restore(None, env)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(json.loads(database.read_text()), original)
        self.assertFalse((self.folder / "restore.trace").exists())

    def test_invalid_backup_is_rejected_before_any_mutation(self):
        for backup in ("", "ss_basic_server=new\ninvalid line\n", "ss_basic_server=a\nss_basic_server=b\n", "ss_basic_server$(touch bad)=x\n", "unrelated=value\n"):
            with self.subTest(backup=backup), tempfile.TemporaryDirectory() as directory:
                case = MigrationTests(); case.setUp()
                try:
                    original = {"ss_basic_enable": "1", "ss_basic_server": "working.example.com"}
                    database, env = case.mock_dbus(original)
                    result = case.run_restore(backup, env)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertEqual(json.loads(database.read_text()), original)
                    self.assertFalse((case.folder / "restore.trace").exists())
                finally:
                    case.doCleanups()

    def test_backup_values_remain_literal_and_stale_apply_record_is_excluded(self):
        marker = self.folder / "injected"
        value = f'quote"; touch {marker}; echo "$(touch {marker})`touch {marker}`=tail'
        database, env = self.mock_dbus({"ss_config_apply": "stale"})
        result = self.run_restore({"ss_basic_custom": value, "ss_config_apply": "malicious-old-record", "ss_basic_enable": "1"}, env)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        actual = json.loads(database.read_text())
        self.assertEqual(actual["ss_basic_custom"], value)
        self.assertNotIn("ss_config_apply", actual)
        self.assertFalse(marker.exists())
        self.assertEqual(actual["ss_basic_enable"], "0")
        self.assertEqual((self.folder / "restore.trace").read_text().splitlines(), ["stop"])

    def test_restore_stop_failure_preserves_original_database(self):
        original = {"ss_basic_enable": "1", "ss_basic_server": "old.example.com"}
        database, env = self.mock_dbus(original)
        result = self.run_restore({"ss_basic_server": "new.example.com"}, {**env, "RESTORE_STOP_FAIL": "1"})
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(json.loads(database.read_text()), original)
        self.assertEqual((self.folder / "restore.trace").read_text().splitlines(), ["stop"])

    def test_restore_write_failure_removes_partial_import_and_restores_old_settings(self):
        original = {"ss_basic_enable": "1", "ss_basic_server": "old.example.com", "ssconf_basic_name_7": "old node"}
        database, env = self.mock_dbus(original)
        executable = self.folder / "tools/dbus"
        executable.write_text(executable.read_text().replace('elif action == "set":', 'elif action == "set":\n    if key == "ss_basic_server=new.example.com": raise SystemExit(1)'))
        result = self.run_restore({"ssconf_basic_name_99": "partial", "ss_basic_server": "new.example.com"}, env)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(json.loads(database.read_text()), original)
        self.assertEqual((self.folder / "restore.trace").read_text().splitlines(), ["stop", "start"])

    def test_update_proxy_preference_migrates_only_when_new_key_is_absent(self):
        database, env = self.mock_dbus({})
        cases = [({"ss_basic_online_links_goss": "1"}, {"ss_basic_update_proxy": "1"}),
                 ({"ss_basic_online_links_goss": "0"}, {"ss_basic_update_proxy": "0"}),
                 ({"ss_basic_online_links_goss": "1", "ss_basic_update_proxy": "0"}, {"ss_basic_update_proxy": "0"}),
                 ({"ss_basic_online_links_goss": "1", "ss_basic_update_proxy": ""}, {"ss_basic_update_proxy": ""}),
                 ({"ss_basic_online_links_goss": "invalid"}, {})]
        script = f'. {shlex.quote(str(HELPER))}\nss_remove_retired_subscription_settings\n'
        for original, expected in cases:
            with self.subTest(original=original):
                database.write_text(json.dumps(original))
                result = subprocess.run(["sh"], input=script, text=True, env=env, capture_output=True, timeout=20)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(json.loads(database.read_text()), expected)

    def test_update_proxy_write_failure_keeps_legacy_preference(self):
        database, env = self.mock_dbus({"ss_basic_online_links_goss": "1"})
        executable = self.folder / "tools/dbus"
        executable.write_text(executable.read_text().replace('elif action == "set":', 'elif action == "set":\n    raise SystemExit(1)'))
        script = f'. {shlex.quote(str(HELPER))}\nss_remove_retired_subscription_settings\n'
        result = subprocess.run(["sh"], input=script, text=True, env=env, capture_output=True, timeout=20)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(json.loads(database.read_text()), {"ss_basic_online_links_goss": "1"})

    def test_only_retired_subscription_cron_job_is_removed(self):
        database = self.folder / "cron.json"
        database.write_text(json.dumps({"ssnodeupdate": "old subscription", "ssupdate": "rules", "other": "user job"}))
        tools = self.folder / "tools"
        tools.mkdir()
        executable = tools / "cru"
        executable.write_text('''#!/usr/bin/env python3
import json, os, pathlib, sys
assert sys.argv[1:] == ['d', 'ssnodeupdate']
p = pathlib.Path(os.environ['CRON_DB'])
data = json.loads(p.read_text()); data.pop(sys.argv[2], None); p.write_text(json.dumps(data))
''')
        executable.chmod(0o755)
        env = {**os.environ, "CRON_DB": str(database), "PATH": str(tools) + os.pathsep + os.environ["PATH"]}
        script = f'. {shlex.quote(str(HELPER))}\nss_remove_retired_subscription_jobs\nss_remove_retired_subscription_jobs\n'
        result = subprocess.run(["sh"], input=script, text=True, env=env, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(database.read_text()), {"ssupdate": "rules", "other": "user job"})


if __name__ == "__main__":
    unittest.main()
