#!/usr/bin/env python3
"""The rules of a GlassBar release that need no Xcode, keychain or network, for Scripts/release.sh.

Each subcommand reads its inputs from arguments and files and writes one result, so that the shell script stays a
plain sequence of steps and every rule here is covered by Scripts/tests/test_release_tool.py.

  check-version NEW --current VERSION [--last-tag TAG]
  notes --subjects FILE --output FILE [--first]
  appcast --existing FILE --output FILE --title T --version V --build B --date YYYY-MM-DD --url URL
          --length N --signature SIG --minimum-os V --notes FILE
  apps-json --existing FILE --output FILE --id ID --version V --date YYYY-MM-DD --notes FILE
            --file PATH --sha256 HEX --size N --minimum-os V
"""

import argparse
import datetime
import email.utils
import html
import json
import re
import sys

VERSION_PATTERN = re.compile(r"^(\d+)\.(\d+)\.(\d+)$")
TAG_PREFIX = "v"
RELEASE_COMMIT_PATTERN = re.compile(r"^Release \d+\.\d+\.\d+$")
MERGE_COMMIT_PATTERN = re.compile(r"^Merge (branch|pull request|remote-tracking branch) ")
ITEM_PATTERN = re.compile(r"[ \t]*<item>.*?</item>\n?", re.DOTALL)
SHORT_VERSION_PATTERN = re.compile(r"<sparkle:shortVersionString>(.*?)</sparkle:shortVersionString>")
APPCAST_HEAD = """<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>{title}</title>
"""
APPCAST_TAIL = """  </channel>
</rss>
"""


class ReleaseError(Exception):
    pass


def parse_version(text):
    """A release version is three whole numbers, such as 1.4.0."""
    match = VERSION_PATTERN.match(text.strip())
    if not match:
        raise ReleaseError(f"'{text}' is not a version like 1.4.0")
    return tuple(int(part) for part in match.groups())


def check_version(new, current, last_tag=None):
    """The new version must be later than the last release and no earlier than the one the project already says.

    The project's version is the last release's, or, before the first release, the one it started with; so a first
    release may use it as it is.
    """
    new_version = parse_version(new)
    if new_version < parse_version(current):
        raise ReleaseError(f"{new} is earlier than the project's version {current}")
    if last_tag:
        released = parse_version(last_tag[len(TAG_PREFIX):] if last_tag.startswith(TAG_PREFIX) else last_tag)
        if new_version <= released:
            raise ReleaseError(f"{new} is not later than the last release {last_tag}")
    return new_version


FIRST_RELEASE_NOTE = "- 首个版本。"
NO_CHANGES_NOTE = "- 小幅改进与修复。"


def release_notes(subjects, is_first=False):
    """Release notes from commit subjects, newest first: one line each, without merges or earlier release commits.

    The first release has no earlier one to compare with, and the whole history would say nothing to a user.
    """
    if is_first:
        return FIRST_RELEASE_NOTE
    lines = []
    for subject in subjects:
        subject = subject.strip()
        if not subject or RELEASE_COMMIT_PATTERN.match(subject) or MERGE_COMMIT_PATTERN.match(subject):
            continue
        lines.append(f"- {subject}")
    return "\n".join(lines) if lines else NO_CHANGES_NOTE


def note_lines(notes):
    """The notes' items without their list marks, as the site's catalogue keeps them."""
    return [line[2:] if line.startswith("- ") else line for line in notes.splitlines() if line.strip()]


def notes_html(notes):
    """The notes' list as HTML for Sparkle's update window."""
    return "<ul>" + "".join(f"<li>{html.escape(item)}</li>" for item in note_lines(notes)) + "</ul>"


def rfc822(date):
    """Noon UTC on the release day, as RSS writes dates."""
    moment = datetime.datetime.combine(date, datetime.time(12, 0), tzinfo=datetime.timezone.utc)
    return email.utils.format_datetime(moment)


def appcast_item(version, build, date, url, length, signature, minimum_os, notes):
    return (
        "    <item>\n"
        f"      <title>{html.escape(version)}</title>\n"
        f"      <pubDate>{rfc822(date)}</pubDate>\n"
        f"      <sparkle:version>{html.escape(str(build))}</sparkle:version>\n"
        f"      <sparkle:shortVersionString>{html.escape(version)}</sparkle:shortVersionString>\n"
        f"      <sparkle:minimumSystemVersion>{html.escape(minimum_os)}</sparkle:minimumSystemVersion>\n"
        f"      <description><![CDATA[{notes_html(notes)}]]></description>\n"
        f'      <enclosure url="{html.escape(url, quote=True)}" length="{int(length)}" type="application/octet-stream"'
        f' sparkle:edSignature="{html.escape(signature, quote=True)}"/>\n'
        "    </item>\n"
    )


def merged_appcast(existing, title, item, version):
    """The whole feed with the new item first. An earlier item for the same version is replaced; others stay."""
    kept = []
    for match in ITEM_PATTERN.finditer(existing or ""):
        block = match.group(0)
        short_version = SHORT_VERSION_PATTERN.search(block)
        if short_version and short_version.group(1).strip() == version:
            continue
        kept.append(block if block.endswith("\n") else block + "\n")
    return APPCAST_HEAD.format(title=html.escape(title)) + item + "".join(kept) + APPCAST_TAIL


def merged_apps(catalogue, app_id, entry):
    """The site's catalogue, {"apps": [{"id", ..., "versions": [...]}, ...]}, with this release recorded for the app
    and its versions newest first. The app's page (name, texts, icon) is the site's to write, so it must be listed.
    """
    apps = catalogue.get("apps", []) if isinstance(catalogue, dict) else []
    app = next((candidate for candidate in apps if candidate.get("id") == app_id), None)
    if app is None:
        raise ReleaseError(f"the site's data/apps.json lists no app with id '{app_id}'; add its page there first")
    versions = [version for version in app.get("versions", []) if version.get("version") != entry["version"]]
    versions.append(entry)
    versions.sort(key=lambda version: parse_version(version["version"]), reverse=True)
    app["versions"] = versions
    return catalogue


def read_text(path):
    if not path:
        return ""
    try:
        with open(path, encoding="utf-8") as handle:
            return handle.read()
    except FileNotFoundError:
        return ""


def write_text(path, text):
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)


def main(arguments):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)

    version_command = commands.add_parser("check-version")
    version_command.add_argument("new")
    version_command.add_argument("--current", required=True)
    version_command.add_argument("--last-tag", default="")

    notes_command = commands.add_parser("notes")
    notes_command.add_argument("--subjects", required=True)
    notes_command.add_argument("--output", required=True)
    notes_command.add_argument("--first", action="store_true")

    appcast_command = commands.add_parser("appcast")
    apps_command = commands.add_parser("apps-json")
    for command in (appcast_command, apps_command):
        command.add_argument("--existing", default="")
        command.add_argument("--output", required=True)
        command.add_argument("--version", required=True)
        command.add_argument("--date", required=True, type=datetime.date.fromisoformat)
        command.add_argument("--minimum-os", required=True)
        command.add_argument("--notes", required=True)
    appcast_command.add_argument("--title", required=True)
    appcast_command.add_argument("--build", required=True)
    appcast_command.add_argument("--url", required=True)
    appcast_command.add_argument("--length", required=True, type=int)
    appcast_command.add_argument("--signature", required=True)
    apps_command.add_argument("--id", required=True)
    apps_command.add_argument("--file", required=True)
    apps_command.add_argument("--sha256", required=True)
    apps_command.add_argument("--size", required=True, type=int)

    options = parser.parse_args(arguments)
    if options.command == "check-version":
        check_version(options.new, options.current, options.last_tag or None)
    elif options.command == "notes":
        write_text(options.output, release_notes(read_text(options.subjects).splitlines(), options.first) + "\n")
    elif options.command == "appcast":
        item = appcast_item(options.version, options.build, options.date, options.url, options.length,
                            options.signature, options.minimum_os, read_text(options.notes))
        write_text(options.output, merged_appcast(read_text(options.existing), options.title, item, options.version))
    elif options.command == "apps-json":
        existing_text = read_text(options.existing)
        existing = json.loads(existing_text) if existing_text.strip() else {}
        entry = {
            "version": options.version,
            "date": options.date.isoformat(),
            "notes": note_lines(read_text(options.notes)),
            "file": options.file,
            "sha256": options.sha256,
            "size": options.size,
            "minimumOS": options.minimum_os,
        }
        catalogue = merged_apps(existing, options.id, entry)
        write_text(options.output, json.dumps(catalogue, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except ReleaseError as error:
        print(f"error: {error}", file=sys.stderr)
        sys.exit(1)
