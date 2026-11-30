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

    def test_maple_hash_failure_keeps_version_and_default_hash(self):
        old = 'version = "v1";\nXX-XX-XX-XX = "old-hash";\n'
        self.pkg.write_text(old)
        with patch.object(updater, "github_latest_tag", return_value="v2"), patch.object(
            updater, "probe_hash", return_value=None
        ):
            self.assertEqual(updater.update_maple(dry=False), [])
        self.assertEqual(self.pkg.read_text(), old)


if __name__ == "__main__":
    unittest.main()
