"""Tests for the lifecycle tools: trace (requirements -> tasks -> tests -> commits), ops
(intake, retro) and fleet.

Run from the bundle root:  python -m unittest discover -s tests -v
"""
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
TRACE = ROOT / "tools" / "trace.py"
OPS = ROOT / "tools" / "ops.py"
FLEET = ROOT / "tools" / "fleet.py"

SPEC = """# Feature Specification: Greet CLI

## Requirements

- **FR-001**: The tool MUST greet by name.
- **FR-002**: The tool MUST reject an empty name.
- **FR-003**: The tool MUST print help.

## Success Criteria

- **SC-001**: Greeting appears in under a second.
"""
TASKS = """# Tasks

- [x] T001 [US1] Implement greeting in greet.py (FR-001)
- [x] T002 [US2] Validate the name (FR-002, FR-009)
- [ ] T003 Write README
"""
TEST = '''def test_greets():  # 001:FR-001
    assert True
'''


def git(project, *arguments):
    subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid", *arguments],
                   cwd=project, check=True, capture_output=True)


def run(script, project, *arguments, stdin=None):
    return subprocess.run([sys.executable, str(script), "--project", str(project), *arguments], capture_output=True,
                          text=True, encoding="utf-8", input=stdin)


@unittest.skipUnless(shutil.which("git"), "git is not available")
class Trace(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.project = pathlib.Path(self.temp.name).resolve()
        feature = self.project / "specs" / "001-greet"
        feature.mkdir(parents=True)
        (feature / "spec.md").write_text(SPEC, encoding="utf-8")
        (feature / "tasks.md").write_text(TASKS, encoding="utf-8")
        (self.project / "specs" / "002-report").mkdir()
        (self.project / "specs" / "002-report" / "spec.md").write_text("# Report\n\n- **FR-001**: Report.\n", encoding="utf-8")
        (self.project / "tests").mkdir()
        (self.project / "tests" / "test_greet.py").write_text(TEST, encoding="utf-8")
        (self.project / "greet.py").write_text("print('hi')\n", encoding="utf-8")
        git(self.project, "init", "-q", "-b", "main")
        git(self.project, "add", "-A")
        git(self.project, "commit", "-q", "-m", "001 T001: add greeting")

    def tearDown(self):
        self.temp.cleanup()

    def findings(self, *extra):
        result = run(TRACE, self.project, "check", "--json", *extra)
        return result.returncode, json.loads(result.stdout)

    def rules(self, findings, level=None):
        return {(f["rule"], f["feature"]) for f in findings if level is None or f["level"] == level}

    def test_coverage_errors_and_warnings(self):
        code, findings = self.findings()
        self.assertEqual(code, 1)
        errors = [f["message"] for f in findings if f["level"] == "error"]
        self.assertTrue(any("FR-003 is not referenced" in m for m in errors), errors)
        self.assertTrue(any("FR-009" in m for m in errors), errors)
        warnings = [f["message"] for f in findings if f["level"] == "warning"]
        self.assertTrue(any(m.startswith("FR-002 has no test") for m in warnings), warnings)
        self.assertFalse(any(m.startswith("FR-001 has no test") for m in warnings), warnings)
        self.assertIn(("no-tasks", "002-report"), self.rules(findings, "info"))
        # T001 is in a commit message; T002 is not.
        info = [f["message"] for f in findings if f["rule"] == "task-without-commit"]
        self.assertEqual(info, ["T002 is done but no commit message mentions it"])

    def test_strict_makes_untested_requirements_errors(self):
        _, findings = self.findings("--strict")
        self.assertIn(("requirement-untested", "001-greet"), self.rules(findings, "error"))

    def test_clean_feature_passes(self):
        feature = self.project / "specs" / "001-greet"
        (feature / "tasks.md").write_text("- [x] T001 Greeting (FR-001, FR-002)\n- [x] T002 Help (FR-003)\n", encoding="utf-8")
        (self.project / "tests" / "test_greet.py").write_text("# 001:FR-001 001:FR-002 001/FR-003\n", encoding="utf-8")
        code, findings = self.findings("--feature", "001")
        self.assertEqual(code, 0, findings)
        self.assertEqual(self.rules(findings, "error") | self.rules(findings, "warning"), set())

    def test_base_diff_flags_code_without_spec(self):
        git(self.project, "switch", "-q", "-c", "feature")
        (self.project / "greet.py").write_text("print('hello')\n", encoding="utf-8")
        git(self.project, "commit", "-q", "-am", "change code only")
        _, findings = self.findings("--base", "main")
        self.assertIn(("code-without-spec", None), self.rules(findings, "warning"))
        _, strict = self.findings("--base", "main", "--strict")
        self.assertIn(("code-without-spec", None), self.rules(strict, "error"))

    def test_build_and_evidence(self):
        runs = self.project / ".specify" / "workflows" / "runs" / "abc12345"
        runs.mkdir(parents=True)
        (runs / "state.json").write_text(json.dumps({
            "run_id": "abc12345", "workflow_id": "full-speckit-delivery", "status": "paused",
            "inputs": {"spec": "x", "review_spec_verdict": "approve"},
            "step_results": {"specify": {"output": "specs/001-greet/spec.md"}}}), encoding="utf-8")
        (runs / "log.jsonl").write_text(json.dumps({"event": "step_completed", "step_id": "review-spec", "status": "completed",
                                                    "timestamp": "2026-12-01T07:00:00+00:00"}) + "\n", encoding="utf-8")
        self.assertEqual(run(TRACE, self.project, "build").returncode, 0)
        data = json.loads((self.project / ".specify" / "trace" / "trace.json").read_text(encoding="utf-8"))
        greet = next(f for f in data["features"] if f["name"] == "001-greet")
        fr1 = next(r for r in greet["requirements"] if r["id"] == "FR-001")
        self.assertEqual(fr1["tasks"], ["T001"])
        self.assertEqual(fr1["tests"], ["tests/test_greet.py"])
        self.assertIn("| FR-003 | **none** |", (self.project / ".specify" / "trace" / "001-greet.md").read_text(encoding="utf-8"))
        self.assertEqual(run(TRACE, self.project, "evidence", "001-greet").returncode, 0)
        evidence = (self.project / ".specify" / "trace" / "evidence" / "001-greet.md").read_text(encoding="utf-8")
        self.assertIn("Gate `review-spec`: approve", evidence)
        self.assertIn("requirement-uncovered", evidence)
        self.assertIn("`specs/001-greet/tasks.md`", evidence)


@unittest.skipUnless(shutil.which("git"), "git is not available")
class Ops(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.project = pathlib.Path(self.temp.name).resolve()
        feature = self.project / "specs" / "001-greet"
        feature.mkdir(parents=True)
        (feature / "spec.md").write_text(SPEC, encoding="utf-8")
        (feature / "tasks.md").write_text(TASKS, encoding="utf-8")
        git(self.project, "init", "-q")

    def tearDown(self):
        self.temp.cleanup()

    def test_intake_redacts_and_points_to_bugfix(self):
        secret_word = "pass" + "word"
        log = (f"ERROR login failed for alice@example.com {secret_word}=hunter2 api_key: sk-abcdefghijklmnopqrstuvwx\n"
               "Authorization: Bearer abcdefghijklmnop12345\npostgres://admin:s3cr3t@db/prod\n")
        result = run(OPS, self.project, "intake", "-", "--title", "Đăng nhập lỗi 500", "--source", "alert", stdin=log)
        self.assertEqual(result.returncode, 0, result.stderr)
        report = next((self.project / ".specify" / "intake").glob("*-dang-nhap-loi-500.md"))
        text = report.read_text(encoding="utf-8")
        for leaked in ("alice@example.com", "hunter2", "abcdefghijklmnop12345", "s3cr3t", "sk-abcdefghijklmnopqrstuvwx"):
            self.assertNotIn(leaked, text)
        self.assertIn("[EMAIL]", text)
        self.assertIn("Source: alert", text)
        self.assertIn("not installed", result.stdout)
        workflow = self.project / ".specify" / "workflows" / "bugfix" / "workflow.yml"
        workflow.parent.mkdir(parents=True)
        workflow.write_text("workflow: {}\n", encoding="utf-8")
        launcher = self.project / ".specify" / "harness" / "run_workflow.py"
        launcher.parent.mkdir(parents=True)
        launcher.write_text("", encoding="utf-8")
        again = run(OPS, self.project, "intake", "-", "--title", "Timeout", stdin="boom\n")
        self.assertIn("--workflow bugfix --name bug-timeout -i slug=timeout", again.stdout)

    def test_intake_redacts_before_truncating_and_keeps_secrets_out_of_names(self):
        key_block = "-----BEGIN RSA PRIVATE " + "KEY-----\n" + "MIIEowIBAAKCAQEA\n" * 400 + "-----END RSA PRIVATE " + "KEY-----\n"
        log = ("DB_PASSWORD=hunter2\n"
               '{"client_secret": "two words here"}\n'
               "AccountKey=Zm9vYmFyYmF6;EndpointSuffix=core\n"
               "glpat-abcdefghijklmnopqrst1\n" + key_block + "tail line\n")
        title = "Crash token=SUPERSECRET1"
        result = run(OPS, self.project, "intake", "-", "--title", title, stdin=log)
        self.assertEqual(result.returncode, 0, result.stderr)
        report = next((self.project / ".specify" / "intake").glob("*.md"))
        text = report.read_text(encoding="utf-8")
        for leaked in ("hunter2", "two words here", "Zm9vYmFyYmF6", "glpat-abc", "MIIEow", "SUPERSECRET1"):
            self.assertNotIn(leaked, text)
        self.assertNotIn("supersecret1", report.name)
        self.assertIn("tail line", text)

    def test_retro_reports_metrics_and_saves_lessons(self):
        memory = self.project / ".specify" / "memory" / "project-memory.md"
        memory.parent.mkdir(parents=True)
        shutil.copyfile(ROOT / "tools" / "templates" / "project-memory.md", memory)
        runs = self.project / ".specify" / "workflows" / "runs" / "r1"
        runs.mkdir(parents=True)
        (runs / "state.json").write_text(json.dumps({"run_id": "r1", "workflow_id": "full-speckit-delivery", "status": "aborted",
                                                     "inputs": {"review_plan_verdict": "reject"}, "note": "specs/001-greet"}), encoding="utf-8")
        events = [
            {"event": "step_started", "step_id": "plan", "type": "command", "timestamp": "2026-12-01T07:00:00+00:00"},
            {"event": "step_completed", "step_id": "plan", "status": "completed", "timestamp": "2026-12-01T07:20:00+00:00"},
            {"event": "step_completed", "step_id": "review-plan", "status": "aborted", "timestamp": "2026-12-01T07:21:00+00:00"},
        ]
        (runs / "log.jsonl").write_text("\n".join(json.dumps(e) for e in events) + "\n", encoding="utf-8")
        result = run(OPS, self.project, "retro", "001", "--save-lessons")
        self.assertEqual(result.returncode, 0, result.stderr)
        retro = (self.project / ".specify" / "retro" / "001-greet.md").read_text(encoding="utf-8")
        self.assertIn("| Gate reject | 1 |", retro)
        self.assertIn("| plan | completed | 20m00s |", retro)
        self.assertIn("chưa có task", retro)
        self.assertIn("Bước `plan` mất 20m00s", retro)
        lessons = memory.read_text(encoding="utf-8").split("## Bài học", 1)[1]
        self.assertIn("[001-greet]", lessons)
        self.assertIn("## Lỗi agent hay mắc", memory.read_text(encoding="utf-8"))


class Fleet(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.temp.name).resolve()
        self.current = (ROOT / "VERSION").read_text(encoding="utf-8").strip()
        for name, version in (("old-app", "3.9.0"), ("new-app", self.current)):
            stamp = self.root / "customers" / name / ".specify" / "full-speckit" / "install.json"
            stamp.parent.mkdir(parents=True)
            stamp.write_text(json.dumps({"version": version, "profile": "lean-delivery", "integration": "codex",
                                         "skipAgents": False, "skipWorkflows": True}), encoding="utf-8")

    def tearDown(self):
        self.temp.cleanup()

    def fleet(self, *arguments):
        return subprocess.run([sys.executable, str(FLEET), *arguments], capture_output=True, text=True, encoding="utf-8")

    def test_scan_flags_outdated_projects(self):
        result = self.fleet("scan", str(self.root), "--json")
        self.assertEqual(result.returncode, 1)
        rows = {pathlib.Path(row["project"]).name: row for row in json.loads(result.stdout)["projects"]}
        self.assertTrue(rows["old-app"]["outdated"])
        self.assertFalse(rows["new-app"]["outdated"])
        self.assertEqual(rows["old-app"]["profile"], "lean-delivery")

    def test_upgrade_reuses_the_recorded_profile(self):
        result = self.fleet("upgrade", str(self.root / "customers" / "old-app"), "--dry-run", "--offline")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("lean-delivery", result.stdout)
        self.assertIn("codex", result.stdout)
        self.assertIn("-SkipWorkflows" if os.name == "nt" else "--skip-workflows", result.stdout)
        self.assertIn("-Offline" if os.name == "nt" else "--offline", result.stdout)
        missing = self.fleet("upgrade", str(self.root), "--dry-run")
        self.assertEqual(missing.returncode, 1)


if __name__ == "__main__":
    unittest.main()
