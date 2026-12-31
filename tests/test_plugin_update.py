"""Offline tests for the plugin online updater.

Fake curl/install commands stay inside a temporary directory. The production
ss_update.sh is executed with /bin/sh; no router, GitHub, or firmware is used.
"""
import hashlib
import os
import re
from pathlib import Path
import shutil
import stat
import subprocess
import tarfile
import tempfile
import textwrap
import unittest


ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "shadowsocks/scripts/ss_update.sh"
COMPAT = ROOT / "shadowsocks/scripts/ss_compat.sh"
FORBIDDEN = (
    "command -v", "which ", "mktemp", "xargs -i",
)


def write_exec(path, content):
    path.write_text(content, encoding="utf-8")
    path.chmod(path.stat().st_mode | stat.S_IEXEC)


class PluginUpdateTests(unittest.TestCase):
    def make_package(self, folder, version, marker):
        tree = folder / "pkg" / "shadowsocks"
        (tree / "ss").mkdir(parents=True)
        (tree / "ss/version").write_text(version + "\n", encoding="utf-8")
        write_exec(tree / "install.sh", textwrap.dedent(f"""\
            #!/bin/sh
            printf 'INSTALL %s\\n' "{version}" >> "{marker}"
            printf 'stopped-then-installed\\n' >> "{marker}"
            exit 0
        """))
        archive = folder / f"shadowsocks-{version}.tar.gz"
        with tarfile.open(archive, "w:gz") as tar:
            tar.add(tree, arcname="shadowsocks")
        digest = hashlib.sha256(archive.read_bytes()).hexdigest()
        (folder / f"shadowsocks-{version}.tar.gz.sha256").write_text(
            f"{digest}  shadowsocks-{version}.tar.gz\n", encoding="ascii")
        return archive, digest

    def run_update(self, scenario, local="5.4.6", remote="5.4.7", sha_mode="good",
                   free_kb=None, package_name=None):
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            ksroot = folder / "koolshare"
            extract = folder / "extract"
            logs = folder / "upload"
            www = folder / "www"
            tools = folder / "tools"
            for path in (ksroot / "bin", ksroot / "ss", ksroot / "scripts", extract, logs, www, tools):
                path.mkdir(parents=True)
            (ksroot / "ss/version").write_text(local + "\n", encoding="utf-8")
            shutil.copy(COMPAT, ksroot / "scripts/ss_compat.sh")
            marker = folder / "install.marker"
            archive, digest = self.make_package(folder, remote, marker)
            served_name = package_name or f"shadowsocks-{remote}.tar.gz"
            if served_name != archive.name:
                shutil.copy(archive, www / served_name)
            else:
                shutil.copy(archive, www / served_name)
            sha_name = served_name + ".sha256"
            if sha_mode == "good":
                (www / sha_name).write_text(f"{digest}  {served_name}\n", encoding="ascii")
            elif sha_mode == "bad":
                (www / sha_name).write_text(("0" * 64) + f"  {served_name}\n", encoding="ascii")
            elif sha_mode == "missing":
                pass
            (www / "version").write_text(remote + "\n", encoding="utf-8")
            (www / "release.json").write_text(
                '{"tag_name":"%s","draft":false,"prerelease":false,'
                '"assets":[{"name":"%s","state":"uploaded","size":%d}]}\n'
                % (remote, served_name, (www / served_name).stat().st_size),
                encoding="utf-8")

            curl = tools / "curl"
            write_exec(curl, textwrap.dedent(f"""\
                #!/bin/sh
                out=""
                url=""
                while [ $# -gt 0 ]; do
                  case "$1" in
                    -o) out="$2"; shift 2 ;;
                    -H|-A|--cacert|--connect-timeout|--max-time|--retry|--socks5-hostname)
                      shift 2 ;;
                    -f|-L|-sS|-s|-k) shift ;;
                    http*) url="$1"; shift ;;
                    *) shift ;;
                  esac
                done
                printf '%s\\n' "$url" >> "{folder / 'curl.log'}"
                case "$url" in
                  *cary-sas*) echo "refusing upstream url $url" >&2; exit 22 ;;
                esac
                case "{scenario}" in
                  download_fail)
                    case "$url" in
                      *.tar.gz) exit 22 ;;
                    esac
                    ;;
                esac
                case "$url" in
                  */shadowsocks/ss/version) src="{www / 'version'}" ;;
                  */releases/latest) src="{www / 'release.json'}" ;;
                  *.sha256) src="{www}/$(basename "$url")" ;;
                  *.tar.gz) src="{www}/$(basename "$url")" ;;
                  *) echo "unexpected url $url" >&2; exit 22 ;;
                esac
                [ -f "$src" ] || exit 22
                if [ -n "$out" ]; then
                  cp "$src" "$out"
                else
                  cat "$src"
                fi
            """))
            write_exec(tools / "dbus", "#!/bin/sh\nexit 0\n")
            env = {
                **os.environ,
                "PATH": f"{tools}:/usr/bin:/bin",
                "SS_UPDATE_KSROOT": str(ksroot),
                "SS_UPDATE_EXTRACT_ROOT": str(extract),
                "SS_UPDATE_LOG_DIR": str(logs),
                "SS_CURL_BIN": str(curl),
                "SS_UPDATE_VERSION_URL": "https://raw.githubusercontent.com/guijianchou/v2ray_bin_lite/main/shadowsocks/ss/version",
                "SS_UPDATE_RELEASE_API": "https://api.github.com/repos/guijianchou/v2ray_bin_lite/releases/latest",
                "SS_UPDATE_DOWNLOAD_PREFIX": "https://github.com/guijianchou/v2ray_bin_lite/releases/download",
            }
            if free_kb is not None:
                env["SS_UPDATE_MIN_FREE_KB"] = str(free_kb)
                write_exec(ksroot / "bin" / "df", textwrap.dedent("""\
                    #!/bin/sh
                    echo 'Filesystem 1K-blocks Used Available Use% Mounted on'
                    echo '/tmp 1000 900 100 90% /tmp'
                """))
            result = subprocess.run(
                ["/bin/sh", str(SCRIPT)], env=env, text=True,
                capture_output=True, timeout=20)
            log = (logs / "ss_log.txt").read_text(encoding="utf-8") if (logs / "ss_log.txt").exists() else ""
            curl_log = (folder / "curl.log").read_text(encoding="utf-8") if (folder / "curl.log").exists() else ""
            installed = marker.read_text(encoding="utf-8") if marker.exists() else ""
            leftovers = list(extract.glob("ss_plugin_update*")) + list(extract.glob("shadowsocks*"))
            return result, log, curl_log, installed, leftovers

    def test_script_avoids_unsupported_merlin380_commands(self):
        text = SCRIPT.read_text(encoding="utf-8")
        offenders = []
        for idx, line in enumerate(text.splitlines(), 1):
            stripped = line.lstrip()
            if stripped.startswith("#"):
                continue
            for token in FORBIDDEN:
                if token in line:
                    offenders.append(f"{idx}: {line}")
            if "[[" in line and "[[:" not in line:
                offenders.append(f"{idx}: {line}")
            if re.search(r'(^|[\s;|&])timeout([\s;|&]|$)', line):
                offenders.append(f"{idx}: {line}")
            if re.search(r'(^|[\s;|&])stat([\s;|&]|$)', line):
                offenders.append(f"{idx}: {line}")
        self.assertEqual(offenders, [])
        self.assertNotIn("cary-sas/v2ray_bin", text)
        self.assertIn("ss-curl", text)
        self.assertIn("KSROOT=${SS_UPDATE_KSROOT:-/koolshare}", text)

    def test_same_version_skips_download_and_install(self):
        result, log, curl_log, installed, leftovers = self.run_update("same", local="5.4.7", remote="5.4.7")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("已是最新版本", result.stdout)
        self.assertEqual(installed, "")
        self.assertNotIn(".tar.gz", curl_log)
        self.assertIn("XU6J03M6", result.stdout)
        self.assertEqual(leftovers, [])

    def test_numeric_version_order_treats_5_4_10_as_newer_than_5_4_9(self):
        result, log, curl_log, installed, leftovers = self.run_update(
            "newer", local="5.4.9", remote="5.4.10")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("INSTALL 5.4.10", installed)
        self.assertIn("shadowsocks-5.4.10.tar.gz", curl_log)

    def test_successful_update_verifies_sha256_then_runs_install(self):
        result, log, curl_log, installed, leftovers = self.run_update("ok")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr + log)
        self.assertIn("SHA-256 校验通过", result.stdout)
        self.assertIn("INSTALL 5.4.7", installed)
        self.assertIn("stopped-then-installed", installed)
        self.assertIn("guijianchou/v2ray_bin_lite", curl_log)
        self.assertNotIn("cary-sas", curl_log)
        self.assertIn("XU6J03M6", log)
        self.assertEqual(leftovers, [])

    def test_checksum_mismatch_never_extracts_or_runs_install(self):
        result, log, curl_log, installed, leftovers = self.run_update("badsha", sha_mode="bad")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("SHA-256 校验失败", result.stdout)
        self.assertEqual(installed, "")
        self.assertFalse(any(path.name == "shadowsocks" for path in leftovers))
        self.assertIn("XU6J03M6", result.stdout)

    def test_missing_checksum_fails_closed(self):
        result, log, curl_log, installed, leftovers = self.run_update("nosha", sha_mode="missing")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("SHA-256", result.stdout)
        self.assertEqual(installed, "")

    def test_download_failure_cleans_temps_and_skips_install(self):
        result, log, curl_log, installed, leftovers = self.run_update("download_fail")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("下载失败", result.stdout)
        self.assertEqual(installed, "")
        self.assertEqual(leftovers, [])

    def test_low_tmp_space_aborts_before_package_download(self):
        result, log, curl_log, installed, leftovers = self.run_update("space", free_kb=81920)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("剩余空间不足", result.stdout)
        self.assertEqual(installed, "")
        self.assertNotIn(".tar.gz", curl_log)

    def test_unversioned_fallback_package_is_accepted_after_sha256(self):
        result, log, curl_log, installed, leftovers = self.run_update(
            "fallback", package_name="shadowsocks.tar.gz")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("INSTALL 5.4.7", installed)
        self.assertIn("shadowsocks.tar.gz", curl_log)

    def test_shell_syntax(self):
        shells = [["/bin/sh", "-n"]]
        if shutil.which("busybox"):
            shells.append(["busybox", "ash", "-n"])
        for shell in shells:
            result = subprocess.run(shell + [str(SCRIPT)], capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
