#!/usr/bin/env python3
"""Artifact check run by full-speckit-delivery after each agent step.

The workflow engine only sees the agent CLI's exit code, and an agent that was
denied a tool (no permission in non-interactive mode, a blocking hook) still
exits 0. This check fails the step when the expected artifact is missing, so the
run stops instead of reaching the next review gate with nothing to review.

Usage: check_artifacts.py spec|plan|tasks|implement
Run from the project root (shell steps do). Python 3.8+, standard library only.
"""
import json
import os
import re
import sys

TASK_LINE = re.compile(r"^\s*[-*]\s+\[( |x|X)\]\s+", re.MULTILINE)


def fail(message):
    print(f"full-speckit-delivery: {message}", file=sys.stderr)
    print("The agent step exited 0 but did not produce its artifact. Check the agent output above "
          "(permissions, hooks, errors), fix the cause, then resume the run.", file=sys.stderr)
    sys.exit(1)


def feature_directory():
    """Same resolution order as Spec Kit's scripts: env override, then .specify/feature.json."""
    directory = os.environ.get("SPECIFY_FEATURE_DIRECTORY")
    if not directory:
        pointer = os.path.join(".specify", "feature.json")
        if not os.path.isfile(pointer):
            fail("no current feature: .specify/feature.json is missing (speckit.specify did not run to the end).")
        try:
            with open(pointer, encoding="utf-8-sig") as handle:
                directory = json.load(handle).get("feature_directory")
        except (OSError, ValueError) as error:
            fail(f"cannot read .specify/feature.json: {error}")
        if not directory:
            fail(".specify/feature.json has no feature_directory.")
    if not os.path.isabs(directory):
        directory = os.path.join(os.getcwd(), directory)
    if not os.path.isdir(directory):
        fail(f"feature directory does not exist: {directory}")
    return directory


def read(directory, name):
    path = os.path.join(directory, name)
    if not os.path.isfile(path) or os.path.getsize(path) == 0:
        fail(f"{name} is missing or empty in {directory}")
    with open(path, encoding="utf-8-sig", errors="replace") as handle:
        return handle.read()


def main(argv):
    stage = argv[1] if len(argv) > 1 else ""
    if stage not in ("spec", "plan", "tasks", "implement"):
        print(__doc__, file=sys.stderr)
        return 2
    directory = feature_directory()
    if stage == "spec":
        text = read(directory, "spec.md")
        if "[FEATURE NAME]" in text:
            fail("spec.md still holds the unfilled template ([FEATURE NAME]).")
    elif stage == "plan":
        read(directory, "plan.md")
    else:
        marks = TASK_LINE.findall(read(directory, "tasks.md"))
        if not marks:
            fail("tasks.md has no checklist tasks (- [ ] ...).")
        if stage == "implement":
            done = sum(1 for mark in marks if mark in "xX")
            if done == 0:
                fail(f"no task in tasks.md is marked done (0/{len(marks)}).")
            if done < len(marks):
                print(f"full-speckit-delivery: {len(marks) - done} of {len(marks)} tasks are still open; "
                      "review them at the quality gate.")
    print(f"full-speckit-delivery: {stage} artifact OK ({os.path.relpath(directory)})")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
