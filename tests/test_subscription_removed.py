"""Retired subscription/import entry points must stay out of UI and packages."""
import contextlib
import importlib.util
import io
from pathlib import Path
import subprocess
import tarfile
import tempfile
import unittest
from unittest import mock


ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT / "shadowsocks"


class SubscriptionRemovalTests(unittest.TestCase):
    def test_upstream_package_update_cannot_restore_retired_features(self):
        # No firmware dependencies/network are needed to reject this old entry.
        result = subprocess.run(["/bin/sh", str(PACKAGE / "scripts/ss_update.sh")],
                                env={"PATH": "/nonexistent"}, text=True,
                                capture_output=True, timeout=5)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("离线安装包", result.stdout)
        self.assertEqual(result.stderr, "")

    def test_retired_dispatch_script_is_absent(self):
        self.assertFalse((PACKAGE / "scripts/ss_online_update.sh").exists())

    def test_active_ui_has_no_subscription_import_controls_or_callbacks(self):
        markers = ("ss_online_update", "ss_online_action", "ss_online_links",
                   "ss_base64_links", "ssr_subscribe_", "ssnodeupdate")
        paths = sorted((PACKAGE / "webs").glob("*.asp")) + sorted((PACKAGE / "res").glob("*.js"))
        self.assertTrue(paths)
        for path in paths:
            source = path.read_text()
            for marker in markers:
                with self.subTest(path=path.relative_to(PACKAGE), marker=marker):
                    self.assertNotIn(marker, source)

    def test_builder_rejects_restored_subscription_script_before_writing_archive(self):
        spec = importlib.util.spec_from_file_location("subscription_package_builder", ROOT / "tools/build_package.py")
        builder = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(builder)
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            package = folder / "shadowsocks"
            scripts = package / "scripts"
            scripts.mkdir(parents=True)
            (scripts / "ss_hy2.sh").write_text("#!/bin/sh\n# retained node settings helper\n")
            clean_output = folder / "clean.tar.gz"
            rejected_output = folder / "rejected.tar.gz"
            with mock.patch.multiple(builder, ROOT=folder, PACKAGE=package, SOURCE=folder / "Source"):
                with contextlib.redirect_stdout(io.StringIO()):
                    builder.build(clean_output, {})
                with tarfile.open(clean_output, "r:gz") as archive:
                    self.assertIn("shadowsocks/scripts/ss_hy2.sh", archive.getnames())
                (scripts / "ss_online_update.sh").write_text("#!/bin/sh\necho retired\n")
                with self.assertRaisesRegex(ValueError, "Retired feature file cannot be packaged"):
                    builder.build(rejected_output, {})
            self.assertFalse(rejected_output.exists())
            self.assertFalse(rejected_output.with_name(rejected_output.name + ".sha256").exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
