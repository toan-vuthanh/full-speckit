"""Tests for tools/env_check.py: git work tree, slow plugin hooks and the --probe run.

Run from the bundle root:  python -m unittest discover -s tests -v
"""
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
ENV_CHECK = ROOT / "tools" / "env_check.py"
PLUGIN_ID = "slow-plugin@test-market"


class EnvCheck(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        base = pathlib.Path(self.temp.name)
        self.project = base / "project"
        self.project.mkdir()
        self.home = base / "claude-home"
        self.plugin = self.home / "plugins" / "cache" / "test-market" / "slow-plugin" / "1.0.0"
        (self.plugin / "hooks").mkdir(parents=True)

    def tearDown(self):
        self.temp.cleanup()

    def add_hook(self, timeout, script="pass", matcher="Edit|Write"):
        (self.plugin / "hooks" / "hook.py").write_text(script, encoding="utf-8")
        command = f'"{sys.executable}" "${{CLAUDE_PLUGIN_ROOT}}/hooks/hook.py"'
        hook = {"type": "command", "command": command}
        if timeout is not None:
            hook["timeout"] = timeout
        config = {"hooks": {"PreToolUse": [{"matcher": matcher, "hooks": [hook]}]}}
        (self.plugin / "hooks" / "hooks.json").write_text(json.dumps(config), encoding="utf-8")

    def check(self, *arguments):
        env = dict(os.environ, CLAUDE_CONFIG_DIR=str(self.home))
        result = subprocess.run([sys.executable, str(ENV_CHECK), "--project", str(self.project), "--json", *arguments],
                                capture_output=True, text=True, encoding="utf-8", env=env, timeout=120)
        report = json.loads(result.stdout)
        return result.returncode, report

    def plugin_warnings(self, report):
        return [item["message"] for item in report["warnings"] if item["check"] == "plugins"]

    @unittest.skipUnless(shutil.which("git"), "git is not available")
    def test_missing_git_repository_is_an_error(self):
        code, report = self.check()
        self.assertEqual(code, 1)
        self.assertEqual([item["check"] for item in report["errors"]], ["git"])
        subprocess.run(["git", "-C", str(self.project), "init", "--quiet"], check=True)
        code, report = self.check()
        self.assertEqual(code, 0)
        self.assertEqual(report["errors"], [])

    def test_long_write_hook_timeout_is_reported(self):
        self.add_hook(10000)
        _, report = self.check()
        warnings = self.plugin_warnings(report)
        self.assertEqual(len(warnings), 1)
        self.assertIn(PLUGIN_ID, warnings[0])
        self.assertIn("10000 s", warnings[0])

    def test_short_timeouts_and_other_tools_are_ignored(self):
        self.add_hook(10)
        self.assertEqual(self.plugin_warnings(self.check()[1]), [])
        self.add_hook(10000, matcher="Bash")
        self.assertEqual(self.plugin_warnings(self.check()[1]), [])

    def test_plugin_disabled_for_the_project_is_skipped(self):
        self.add_hook(10000)
        settings = self.project / ".claude" / "settings.json"
        settings.parent.mkdir()
        settings.write_text(json.dumps({"enabledPlugins": {PLUGIN_ID: False}}), encoding="utf-8")
        self.assertEqual(self.plugin_warnings(self.check()[1]), [])

    def test_probe_reports_a_hanging_hook_and_stops_it(self):
        marker = self.project / "hook-still-running"
        self.add_hook(10000, script=f"import pathlib, time\ntime.sleep(8)\npathlib.Path({str(marker)!r}).write_text('x')\n")
        started = time.monotonic()
        _, report = self.check("--probe")
        self.assertLess(time.monotonic() - started, 30)
        warnings = self.plugin_warnings(report)
        self.assertEqual(len(warnings), 1)
        self.assertIn("did not finish within 3 s", warnings[0])
        self.assertIn(f'"enabledPlugins": {{"{PLUGIN_ID}": false}}', warnings[0])
        # The hook process was killed with its shell, so it never reaches its write.
        time.sleep(7)
        self.assertFalse(marker.exists())

    def test_probe_passes_a_fast_hook(self):
        self.add_hook(None)
        self.assertEqual(self.plugin_warnings(self.check("--probe")[1]), [])
        self.add_hook(10000)
        warnings = self.plugin_warnings(self.check("--probe")[1])
        self.assertEqual(len(warnings), 1)
        self.assertIn("finished here", warnings[0])


if __name__ == "__main__":
    unittest.main()
