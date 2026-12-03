#!/usr/bin/env python3
"""Says what went wrong in a log of `swift test` or of `xcodebuild test`: each test that failed with what it
recorded, the tests that started and never ended when the run was cut short, and the errors when no test failed.

    python3 Scripts/test_report.py <log> [--package]

With --package it adds the command that runs a failed test of PeelCore alone. On GitHub it also marks each issue on
its line of the test file and writes the report into the summary of the run.
"""
import os
import re
import sys
from collections import Counter
from pathlib import Path

REPOSITORY = Path(__file__).resolve().parent.parent
STARTED = re.compile(r"^\S+ Test (.+) started\.$")
ENDED = re.compile(r"^\S+ Test (.+?)(?: with \d+ test cases?)? (passed|failed) after ")
ISSUE = re.compile(r"^\S+ Test (.+?) recorded an issue (?:with .+? )?at ([^\s:]+):(\d+):\d+: (.*)$")
# A comment or a value under an issue. A value's own parts follow it further in, and are left out.
DETAIL = re.compile(r"^↳ ( {0,2}\S.*)$")
# What begins a line of the testing library or of an app's own log, and so ends an error written on several lines.
NEW_LINE = re.compile(r"^(?:[◇✔✘➜↳]|\d{4}-\d\d-\d\d |Test Suite |\s*$)")
BUILD_ERROR = re.compile(r"^(.+:\d+:\d+: error: .+|error: .+|xcodebuild: error: .+)$")
RESTARTED = "Restarting after unexpected exit, crash, or test timeout"
MOST_DETAILS = 6


def read(log):
    """The issues each test recorded, the tests that never ended, and the errors, as the log has them."""
    issues, started, ended, errors, restarted = {}, Counter(), Counter(), [], False
    latest, in_its_message = None, False
    for line in Path(log).read_text(errors="replace").splitlines():
        if issue := ISSUE.match(line):
            test, file, number, message = issue.groups()
            latest = {"file": file, "line": int(number), "message": message, "details": []}
            in_its_message = True
            issues.setdefault(test, []).append(latest)
        elif latest is not None and line.startswith("↳"):
            in_its_message = False
            if (detail := DETAIL.match(line)) and len(latest["details"]) < MOST_DETAILS:
                latest["details"].append(detail.group(1))
        elif in_its_message and not NEW_LINE.match(line):
            if len(latest["details"]) < MOST_DETAILS:
                latest["details"].append(line)
        else:
            latest, in_its_message = None, False
            if (start := STARTED.match(line)) and start.group(1) != "run" and not start.group(1).startswith("case "):
                started[start.group(1)] += 1
            elif end := ENDED.match(line):
                ended[end.group(1)] += 1
            elif BUILD_ERROR.match(line):
                errors.append(line)
            elif RESTARTED in line:
                restarted = True
    return issues, sorted((started - ended).elements()), errors, restarted


def path_of(file):
    """Where a test file is in the repository, for a mark on its line."""
    for folder in ("Packages/PeelCore/Tests", "PeelTests"):
        for found in (REPOSITORY / folder).rglob(file):
            return found.relative_to(REPOSITORY).as_posix()
    return None


def report(issues, unfinished, errors, restarted, for_package):
    lines = []
    if issues:
        lines.append(f"{len(issues)} {'test' if len(issues) == 1 else 'tests'} failed:")
        for test, recorded in issues.items():
            lines.append("")
            lines.append(f"  {test}")
            for issue in recorded:
                lines.append(f"    {issue['file']}:{issue['line']}  {issue['message']}")
                lines.extend(f"      {detail}" for detail in issue["details"])
            if for_package:
                name = test.split("(")[0]
                lines.append(f"    Alone: swift test --package-path Packages/PeelCore --filter '/{name}\\('")
    if restarted:
        lines += ["", "The app that runs the tests ended in the middle of them and was started again: it crashed, or"
                  " a test ran past its time limit. The tests that were running then are not run again."]
    if unfinished:
        tests = "test" if len(unfinished) == 1 else "tests"
        lines += ["", f"{len(unfinished)} {tests} started and never ended, since the run was cut short:"]
        lines.extend(f"  {test}" for test in unfinished[:40])
        if len(unfinished) > 40:
            lines.append(f"  and {len(unfinished) - 40} more")
    if errors and not issues:
        lines += ["", "The errors in the log:"]
        lines.extend(f"  {error}" for error in errors[:20])
    return lines[lines[:1] == [""]:] or ["The log names no test that failed and no error: read it whole, below."]


def escaped(text, in_a_property=False):
    text = text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
    return text.replace(":", "%3A").replace(",", "%2C") if in_a_property else text


def mark_on_github(issues):
    """GitHub shows at most ten marks of a step, so each failed test gets its first issue."""
    for test, recorded in list(issues.items())[:10]:
        issue = recorded[0]
        place = path_of(issue["file"])
        where = f"file={escaped(place, True)},line={issue['line']}," if place else ""
        print(f"::error {where}title={escaped(test, True)}::{escaped(issue['message'])}")


def main():
    arguments = [argument for argument in sys.argv[1:] if argument != "--package"]
    if len(arguments) != 1:
        sys.exit(__doc__)
    issues, unfinished, errors, restarted = read(arguments[0])
    lines = report(issues, unfinished, errors, restarted, for_package="--package" in sys.argv)
    print("\n".join(lines))
    if os.environ.get("GITHUB_ACTIONS") == "true":
        mark_on_github(issues)
        if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
            with open(summary, "a") as page:
                page.write("```\n" + "\n".join(lines) + "\n```\n")


if __name__ == "__main__":
    main()
