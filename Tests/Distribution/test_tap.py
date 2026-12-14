import unittest

from Scripts.update_tap import bump


OLD = "a" * 64
NEW = "0" * 64
CASK = f'''cask "disksee" do
  version "1.9.9"
  sha256 "{OLD}"

  app "DiskSee.app"
end
'''


class TapUpdateTests(unittest.TestCase):
    def test_update_only_changes_the_version_and_checksum(self):
        result = bump(CASK, "1.10.0", NEW)
        self.assertEqual(result, CASK.replace("1.9.9", "1.10.0").replace(OLD, NEW))

    def test_repeat_is_a_no_op(self):
        self.assertEqual(bump(CASK, "1.9.9", OLD), CASK)

    def test_rejects_a_changed_release_and_downgrades(self):
        for version in ("1.9.9", "1.2.10", "1.10.0-beta"):
            with self.subTest(version=version), self.assertRaises(ValueError):
                bump(CASK, version, NEW)

    def test_rejects_missing_or_invalid_checksums(self):
        with self.assertRaises(ValueError):
            bump(CASK, "2.0.0", "not-a-checksum")
        with self.assertRaises(ValueError):
            bump(CASK.replace(OLD, ""), "2.0.0", NEW)
