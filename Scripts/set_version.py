#!/usr/bin/env python3
"""Sets Peel's version and build everywhere the repository names them, or checks that every place names the ones
the project's targets carry.

    python3 Scripts/set_version.py <version> <build>     such as 1.5.0 261215
    python3 Scripts/set_version.py --check

Besides the targets (MARKETING_VERSION and CURRENT_PROJECT_VERSION), ARCHITECTURE.md's example, the version the bug
form shows as an example, a test of the helper, the site's header, and the way the site gives to check a download
name them. When the site's page changes, its dateModified and the sitemap's lastmod take the day. DocumentationTests
runs the check.
"""
import datetime
import re
import sys
from pathlib import Path

REPOSITORY = Path(__file__).resolve().parent.parent
VERSION = r"\d+\.\d+\.\d+"
BUILD = r"\d{6}"
SITE = "docs/index.html"
# Each place: its file, a pattern whose groups hold the version or the build, what each group holds, and how many
# times the pattern is in the file.
PLACES = [
    ("Peel.xcodeproj/project.pbxproj", rf"MARKETING_VERSION = ({VERSION});", ["version"], 12),
    ("Peel.xcodeproj/project.pbxproj", rf"CURRENT_PROJECT_VERSION = ({BUILD});", ["build"], 12),
    ("ARCHITECTURE.md", rf"such as\s+({BUILD})\s+for\s+({VERSION})", ["build", "version"], 1),
    (".github/ISSUE_TEMPLATE/bug_report.yml", rf"placeholder: ({VERSION}) \(({BUILD})\)", ["version", "build"], 1),
    ("Packages/PeelCore/Tests/PeelCoreTests/HelperPolicyTests.swift", rf'minimumBuild: "({BUILD})"', ["build"], 1),
    ("Packages/PeelCore/Tests/PeelCoreTests/HelperPolicyTests.swift", rf'>= \\"({BUILD})\\"', ["build"], 1),
    (SITE, rf"data-build>({VERSION}) \(({BUILD})\)<", ["version", "build"], 1),
    (SITE, rf"verify-asset v({VERSION}) ~/Downloads/Peel-({VERSION})\.dmg", ["version", "version"], 2),
    (SITE, rf"Peel-({VERSION})\.dmg is present in release(?: |&nbsp;)v({VERSION})", ["version", "version"], 2),
]
DATES = [
    (SITE, r'("dateModified": ")\d{4}-\d{2}-\d{2}(")'),
    ("docs/sitemap.xml", r"(<lastmod>)\d{4}-\d{2}-\d{2}(</lastmod>)"),
]


def read(name):
    with open(REPOSITORY / name, encoding="utf-8", newline="") as file:
        return file.read()


def write(name, text):
    with open(REPOSITORY / name, "w", encoding="utf-8", newline="") as file:
        file.write(text)


def projects():
    """The version and build the project's targets carry, which have to be the same in every target."""
    text = read("Peel.xcodeproj/project.pbxproj")
    versions = set(re.findall(rf"MARKETING_VERSION = ({VERSION});", text))
    builds = set(re.findall(rf"CURRENT_PROJECT_VERSION = ({BUILD});", text))
    if len(versions) != 1 or len(builds) != 1:
        sys.exit(f"The targets don't agree: versions {sorted(versions)}, builds {sorted(builds)}")
    return {"version": versions.pop(), "build": builds.pop()}


def replaced(text, pattern, kinds, values):
    """`text` with every group of `pattern` holding the value of its kind, and how many times the pattern matched."""
    def replace(match):
        whole = match.group(0)
        for group in reversed(range(1, len(kinds) + 1)):
            start, end = match.start(group) - match.start(), match.end(group) - match.start()
            whole = whole[:start] + values[kinds[group - 1]] + whole[end:]
        return whole

    return re.subn(pattern, replace, text)


def main():
    arguments = sys.argv[1:]
    if arguments == ["--check"]:
        values, checking = projects(), True
    elif len(arguments) == 2 and re.fullmatch(VERSION, arguments[0]) and re.fullmatch(BUILD, arguments[1]):
        values, checking = {"version": arguments[0], "build": arguments[1]}, False
    else:
        sys.exit(__doc__)

    texts, changed, problems = {}, set(), []
    for name, pattern, kinds, count in PLACES:
        text = texts.setdefault(name, read(name))
        new, found = replaced(text, pattern, kinds, values)
        if found != count:
            problems.append(f"{name}: {found} of {pattern!r}, where there should be {count}")
        elif new != text:
            texts[name] = new
            changed.add(name)
    if problems:
        sys.exit("\n".join(problems))
    if checking:
        if changed:
            sys.exit(f"Not {values['version']} ({values['build']}), as the targets say: {', '.join(sorted(changed))}")
        print(f"Every place names {values['version']} ({values['build']})")
        return

    if SITE in changed:
        today = datetime.date.today().isoformat()
        for name, pattern in DATES:
            new, found = re.subn(pattern, rf"\g<1>{today}\g<2>", texts.setdefault(name, read(name)))
            if found != 1:
                sys.exit(f"{name}: {found} dates of {pattern!r}, where there should be one")
            texts[name] = new
            changed.add(name)
    for name in sorted(changed):
        write(name, texts[name])
        print(f"Set in {name}")
    if not changed:
        print(f"Every place already names {values['version']} ({values['build']})")


if __name__ == "__main__":
    main()
