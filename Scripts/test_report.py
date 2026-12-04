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
from typing import NamedTuple

REPOSITORY = Path(__file__).resolve().parent.parent
STARTED = re.compile(r"^\S+ Test (.+) started\.$")
ENDED = re.compile(r"^\S+ Test (.+?)(?: with \d+ test cases?)? (passed|failed) after ")
ISSUE = re.compile(r"^\S+ Test (.+?) recorded an issue (?:with .+? )?at ([^\s:]+):(\d+):\d+: (.*)$")
# A comment or a value under an issue. A value's own parts follow it further in, and are left out.
DETAIL = re.compile(r"^↳ ( {0,2}\S.*)$")
# What begins a line of the testing library or of an app's own log, and so ends an error written on several lines.
NEW_LINE = re.compile(r"^(?:[◇✔✘➜↳]|\d{4}-\d\d-\d\d |Test Suite |\s*$)")
BUILD_ERROR = re.compile(r"^(.+:\d+:\d+: error: .+|error: .+|xcodebuild: error: .+)$")
RUN_STARTED = re.compile(r"^\S+ Test run started\.$")
RUN_ENDED = re.compile(
    r"^\S+ Test run with \d+ tests? in \d+ suites? (?:passed|failed) after \S+ seconds(?: with (\d+) issues?)?"
)
RESTARTED = "Restarting after unexpected exit, crash, or test timeout"
# `swift test` passes on what the tests write piece by piece, and drops a piece that splits a character.
LOST = "a piece of what the tests wrote never reached the log"
MOST_DETAILS = 6


class Run(NamedTuple):
    """What a log holds of a test run."""
    issues: dict       # What each failed test recorded.
    unfinished: list   # The tests with a start and no end in the log.
    errors: list       # The errors that are no test's.
    restarted: bool    # xcodebuild started the app again in the middle of the tests.
    ended: bool        # The run ended by itself, so every test of it ended.
    counted: int       # The issues the run says it recorded.


def read(log):
    issues, started, ended, errors = {}, Counter(), Counter(), []
    restarted, run_ended, counted = False, False, 0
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
            if RUN_STARTED.match(line):
                run_ended = False
            elif summary := RUN_ENDED.match(line):
                run_ended = True
                counted += int(summary.group(1) or 0)
            elif (start := STARTED.match(line)) and not start.group(1).startswith("case "):
                started[start.group(1)] += 1
            elif end := ENDED.match(line):
                ended[end.group(1)] += 1
            elif BUILD_ERROR.match(line):
                errors.append(line)
            elif RESTARTED in line:
                restarted = True
    return Run(issues, sorted((started - ended).elements()), errors, restarted, run_ended, counted)


def path_of(file):
    """Where a test file is in the repository, for a mark on its line."""
    for folder in ("Packages/PeelCore/Tests", "PeelTests"):
        for found in (REPOSITORY / folder).rglob(file):
            return found.relative_to(REPOSITORY).as_posix()
    return None


def report(run, for_package):
    lines = []
    if run.issues:
        lines.append(f"{len(run.issues)} {'test' if len(run.issues) == 1 else 'tests'} failed:")
        for test, recorded in run.issues.items():
            lines.append("")
            lines.append(f"  {test}")
            for issue in recorded:
                lines.append(f"    {issue['file']}:{issue['line']}  {issue['message']}")
                lines.extend(f"      {detail}" for detail in issue["details"])
            if for_package:
                name = test.split("(")[0]
                lines.append(f"    Alone: swift test --package-path Packages/PeelCore --filter '/{name}\\('")
    found = sum(len(recorded) for recorded in run.issues.values())
    if run.ended and found < run.counted:
        issues = "issue" if run.counted == 1 else "issues"
        lines += ["", f"The run recorded {run.counted} {issues} and the log holds {found}: {LOST}."
                  " Run the tests again to see the rest."]
    if run.restarted:
        lines += ["", "The app that runs the tests ended in the middle of them and was started again: it crashed, or"
                  " a test ran past its time limit. The tests that were running then are not run again."]
    tests = "test" if len(run.unfinished) == 1 else "tests"
    if run.unfinished and run.ended and not run.restarted:
        lines += ["", f"The run ended, so every test of it ended, yet the log lacks the end of {len(run.unfinished)}"
                  f" {tests}: {LOST}."]
    elif run.unfinished:
        lines += ["", f"{len(run.unfinished)} {tests} started and never ended, since the run was cut short:"]
        lines.extend(f"  {test}" for test in run.unfinished[:40])
        if len(run.unfinished) > 40:
            lines.append(f"  and {len(run.unfinished) - 40} more")
    if run.errors and not run.issues:
        lines += ["", "The errors in the log:"]
        lines.extend(f"  {error}" for error in run.errors[:20])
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
    run = read(arguments[0])
    lines = report(run, for_package="--package" in sys.argv)
    print("\n".join(lines))
    if os.environ.get("GITHUB_ACTIONS") == "true":
        mark_on_github(run.issues)
        if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
            with open(summary, "a") as page:
                page.write("```\n" + "\n".join(lines) + "\n```\n")


if __name__ == "__main__":
    main()
