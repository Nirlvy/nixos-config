"""Offline tests for native updates and transactional package pins."""
import importlib.util
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location(
    "update_pkgs", Path(__file__).with_name("update-pkgs.py")
)
updater = importlib.util.module_from_spec(spec)
spec.loader.exec_module(updater)


class UpdatePins(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.enterContext(patch.object(updater, "REPO", self.root))
        self.pkg = self.root / "pkgs" / updater.MAPLE / "default.nix"
        self.pkg.parent.mkdir(parents=True)
        self.pkg.write_text("old pins\n")

    def test_native_maple_refresh_includes_all_other_variants(self):
        with patch.object(updater, "run") as run:
            updater.native_update(updater.MAPLE, "skip", build=True, variants=True)
        args = run.call_args.args[0]
        self.assertEqual(args.count("--subpackage"), 15)
        self.assertEqual(len(set(updater.VARIANTS)), 16)
        self.assertNotIn("variantPackages." + updater.DEFAULT_VARIANT, args)
        for variant in updater.VARIANTS:
            if variant != updater.DEFAULT_VARIANT:
                self.assertIn("variantPackages." + variant, args)
        self.assertIn("--version=skip", args)
        self.assertIn("--build", args)

    def test_update_rolls_back_after_hash_failure(self):
        def native(name, mode, **kwargs):
            self.pkg.write_text("partially updated\n")
            if mode == "skip":
                raise RuntimeError("fetch failed")
        with patch.object(updater, "native_update", side_effect=native):
            with self.assertRaises(RuntimeError):
                updater.update_package(updater.MAPLE)
        self.assertEqual(self.pkg.read_text(), "old pins\n")

    def test_dry_run_restores_original(self):
        with patch.object(updater, "native_update", side_effect=lambda *a, **k: self.pkg.write_text("new pins\n")):
            self.assertTrue(updater.update_package(updater.MAPLE, dry=True))
        self.assertEqual(self.pkg.read_text(), "old pins\n")

    def test_refresh_keeps_version_check_disabled(self):
        with patch.object(updater, "native_update") as native:
            updater.update_package(updater.MAPLE, refresh_only=True)
        native.assert_called_once_with(updater.MAPLE, "skip", build=True, variants=True)


if __name__ == "__main__":
    unittest.main()
