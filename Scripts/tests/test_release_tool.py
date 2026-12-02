"""Tests for Scripts/release_tool.py. Run: python3 -m unittest discover -s Scripts/tests"""

import datetime
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

import release_tool  # noqa: E402

RELEASE_DAY = datetime.date(2026, 12, 1)


def item(version, build="2", signature="SIG"):
    return release_tool.appcast_item(version, build, RELEASE_DAY, f"https://example.com/GlassBar-{version}.zip",
                                     1234, signature, "15.0", "- Fixed a thing")


class VersionTests(unittest.TestCase):
    def test_versions_compare_by_number_not_text(self):
        self.assertLess(release_tool.parse_version("0.9.0"), release_tool.parse_version("0.10.0"))

    def test_a_version_needs_three_numbers(self):
        for text in ["1.2", "1.2.3.4", "v1.2.3", "1.2.x", ""]:
            with self.assertRaises(release_tool.ReleaseError):
                release_tool.parse_version(text)

    def test_a_first_release_may_keep_the_project_version(self):
        release_tool.check_version("0.1.0", "0.1.0")

    def test_a_release_must_follow_the_last_tag(self):
        release_tool.check_version("0.2.0", "0.1.0", "v0.1.0")
        for new in ["0.1.0", "0.0.9"]:
            with self.assertRaises(release_tool.ReleaseError):
                release_tool.check_version(new, "0.1.0", "v0.1.0")

    def test_a_release_cannot_go_below_the_project_version(self):
        with self.assertRaises(release_tool.ReleaseError):
            release_tool.check_version("0.1.0", "0.2.0")


class NotesTests(unittest.TestCase):
    def test_merges_and_release_commits_are_left_out(self):
        notes = release_tool.release_notes([
            "Show three dots in a ring", "Merge branch 'feature/x' into main", "Release 0.1.0", "", "Fix Escape",
        ])
        self.assertEqual(notes, "- Show three dots in a ring\n- Fix Escape")

    def test_no_commits_still_say_something(self):
        self.assertTrue(release_tool.release_notes([]).startswith("- "))

    def test_a_first_release_does_not_list_the_whole_history(self):
        self.assertEqual(release_tool.release_notes(["Add design spec"], is_first=True), release_tool.FIRST_RELEASE_NOTE)

    def test_the_catalogue_keeps_items_without_list_marks(self):
        self.assertEqual(release_tool.note_lines("- a\n\n- b"), ["a", "b"])

    def test_notes_become_an_escaped_html_list(self):
        self.assertEqual(release_tool.notes_html("- a < b\n- c"), "<ul><li>a &lt; b</li><li>c</li></ul>")


class AppcastTests(unittest.TestCase):
    def test_an_item_carries_what_sparkle_checks(self):
        text = item("0.2.0", build="7", signature="abc+/=")
        self.assertIn("<sparkle:version>7</sparkle:version>", text)
        self.assertIn("<sparkle:shortVersionString>0.2.0</sparkle:shortVersionString>", text)
        self.assertIn("<sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>", text)
        self.assertIn('length="1234"', text)
        self.assertIn('sparkle:edSignature="abc+/="', text)
        self.assertIn("Tue, 01 Dec 2026 12:00:00 +0000", text)

    def test_a_new_feed_holds_the_one_item(self):
        feed = release_tool.merged_appcast("", "GlassBar", item("0.1.0"), "0.1.0")
        self.assertTrue(feed.startswith('<?xml version="1.0"'))
        self.assertEqual(feed.count("<item>"), 1)

    def test_the_new_item_goes_first_and_older_ones_stay(self):
        old = release_tool.merged_appcast("", "GlassBar", item("0.1.0"), "0.1.0")
        feed = release_tool.merged_appcast(old, "GlassBar", item("0.2.0"), "0.2.0")
        self.assertEqual(feed.count("<item>"), 2)
        self.assertLess(feed.index("0.2.0"), feed.index("0.1.0"))

    def test_releasing_a_version_again_replaces_its_item(self):
        old = release_tool.merged_appcast("", "GlassBar", item("0.2.0", signature="OLD"), "0.2.0")
        feed = release_tool.merged_appcast(old, "GlassBar", item("0.2.0", signature="NEW"), "0.2.0")
        self.assertEqual(feed.count("<item>"), 1)
        self.assertIn("NEW", feed)
        self.assertNotIn("OLD", feed)


class AppsJsonTests(unittest.TestCase):
    @staticmethod
    def entry(version):
        return {"version": version, "date": "2026-12-01", "notes": ["x"], "file": f"downloads/glassbar/GlassBar-{version}.zip",
                "sha256": "00", "size": 1, "minimumOS": "15.0"}

    @staticmethod
    def catalogue(*versions):
        return {"apps": [{"id": "glassbar", "name": "GlassBar", "tagline": "kept", "versions": list(versions)}]}

    def test_the_release_is_added_and_the_page_is_left_alone(self):
        catalogue = release_tool.merged_apps(self.catalogue(), "glassbar", self.entry("0.1.0"))
        self.assertEqual(catalogue["apps"][0]["tagline"], "kept")
        self.assertEqual([v["version"] for v in catalogue["apps"][0]["versions"]], ["0.1.0"])

    def test_an_app_without_a_page_is_refused(self):
        with self.assertRaises(release_tool.ReleaseError):
            release_tool.merged_apps({"apps": []}, "glassbar", self.entry("0.1.0"))

    def test_versions_stay_newest_first_and_other_apps_are_untouched(self):
        other = {"id": "other", "name": "Other", "versions": []}
        catalogue = {"apps": [other] + self.catalogue(self.entry("0.9.0"))["apps"]}
        catalogue = release_tool.merged_apps(catalogue, "glassbar", self.entry("0.10.0"))
        self.assertEqual(catalogue["apps"][0], other)
        self.assertEqual([v["version"] for v in catalogue["apps"][1]["versions"]], ["0.10.0", "0.9.0"])

    def test_releasing_a_version_again_replaces_its_entry(self):
        replacement = dict(self.entry("0.1.0"), sha256="ff")
        catalogue = release_tool.merged_apps(self.catalogue(self.entry("0.1.0")), "glassbar", replacement)
        self.assertEqual(catalogue["apps"][0]["versions"], [replacement])


if __name__ == "__main__":
    unittest.main()
