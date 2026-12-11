"""Offline tests for keeping source and hash pins in sync."""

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
        self.pkg = self.root / "pkgs/jetbrains-maple-mono/default.nix"
        self.pkg.parent.mkdir(parents=True)

    def revision(self, dry):
        return updater.bump_revision(
            "example", str(self.pkg.relative_to(self.root)), "owner", "repo",
            hash_field="hash", dry=dry,
        )

    def test_revision_hash_failure_keeps_both_old_pins(self):
        old = 'rev = "old";\nhash = "old-hash";\n'
        self.pkg.write_text(old)
        with patch.object(updater, "github_head_sha", return_value="new"), patch.object(
            updater, "probe_hash", return_value=None
        ):
            self.assertEqual(self.revision(False), [])
        self.assertEqual(self.pkg.read_text(), old)

    def test_revision_dry_run_probes_new_rev_and_restores_file(self):
        old = 'rev = "old";\nhash = "old-hash";\n'
        self.pkg.write_text(old)

        def probe(*args):
            self.assertIn('rev = "new";', self.pkg.read_text())
            return "new-hash"

        with patch.object(updater, "github_head_sha", return_value="new"), patch.object(
            updater, "probe_hash", side_effect=probe
        ):
            self.assertEqual(len(self.revision(True)), 2)
            self.assertEqual(self.pkg.read_text(), old)
            self.assertEqual(len(self.revision(False)), 2)
        self.assertEqual(self.pkg.read_text(), 'rev = "new";\nhash = "new-hash";\n')

    def maple_fixture(self):
        text = 'version = "v1";\n' + "".join(
            f'{variant} = "old-{variant}";\n'
            for variant in updater.MAPLE_VARIANTS
        )
        self.pkg.write_text(text)
        return text

    def test_maple_hash_failure_rolls_back_every_variant(self):
        old = self.maple_fixture()

        def probe(package, path, variant):
            self.assertIn('version = "v2";', path.read_text())
            if variant == updater.MAPLE_VARIANTS[-1]:
                return None
            return f"new-{variant}"

        with patch.object(updater, "github_latest_tag", return_value="v2"), patch.object(
            updater, "probe_hash", side_effect=probe
        ) as mocked:
            with self.assertRaises(SystemExit):
                updater.update_maple(dry=False)
            self.assertEqual(mocked.call_count, 16)
        self.assertEqual(self.pkg.read_text(), old)

    def test_maple_updates_all_variants_including_existing_tag(self):
        self.maple_fixture()

        def probe(package, path, variant):
            self.assertIn(f'variants = "{variant}"', package)
            self.assertIn('version = "v1";', path.read_text())
            return f"new-{variant}"

        with patch.object(updater, "github_latest_tag", return_value="v1"), patch.object(
            updater, "probe_hash", side_effect=probe
        ):
            self.assertEqual(len(updater.update_maple(dry=False)), 16)

        for variant in updater.MAPLE_VARIANTS:
            self.assertIn(f'{variant} = "new-{variant}";', self.pkg.read_text())

    def test_maple_dry_run_restores_version_and_all_hashes(self):
        old = self.maple_fixture()
        with patch.object(updater, "github_latest_tag", return_value="v2"), patch.object(
            updater, "probe_hash", return_value="new-hash"
        ) as mocked:
            self.assertEqual(len(updater.update_maple(dry=True)), 17)
            self.assertEqual(mocked.call_count, 16)
        self.assertEqual(self.pkg.read_text(), old)

    def test_maple_refresh_only_keeps_version(self):
        self.maple_fixture()
        with patch.object(updater, "github_latest_tag") as latest, patch.object(
            updater, "probe_hash", return_value="new-hash"
        ):
            self.assertEqual(len(updater.update_maple(dry=False, refresh_only=True)), 16)
            latest.assert_not_called()
        self.assertIn('version = "v1";', self.pkg.read_text())

    def test_probe_builds_only_the_package_source(self):
        old = 'hash = "old-hash";\n'
        self.pkg.write_text(old)
        with patch.object(updater, "eval_expr", return_value="example"), patch.object(
            updater, "nix_hash", return_value="new-hash"
        ) as mocked:
            self.assertEqual(updater.probe_hash("package", self.pkg, "hash"), "new-hash")
            mocked.assert_called_once_with("(example).src", "package")
        self.assertEqual(self.pkg.read_text(), old)


if __name__ == "__main__":
    unittest.main()
