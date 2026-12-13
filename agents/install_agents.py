#!/usr/bin/env python3
"""Render Full Speckit flow and role agents, with the harness applied, into a project.

The bundle harness (harness/harness.json) is merged with the project's
.specify/harness/overrides.json, then each agent gets its tier (model/effort),
budget, access, MCP/tool rules and policy instructions for the chosen integration.
"""
import argparse
import copy
import fnmatch
import json
import os
import pathlib
import re
import sys

STARTER_ROOT = pathlib.Path(__file__).resolve().parent.parent
SETTINGS = {
    "claude": {"directory": ".claude/agents", "suffix": ".md", "invoke": "/", "skills": ".claude/skills"},
    "copilot": {"directory": ".github/agents", "suffix": ".agent.md", "invoke": "/", "skills": ".github/skills"},
    "codex": {"directory": ".codex/agents", "suffix": ".toml", "invoke": "$", "skills": ".agents/skills"},
}
# Files carrying this marker are owned by the installer and refreshed on every
# run; files without it belong to the project and are never touched.
MANAGED_MARKER = "Managed by Full Speckit"
POLICY_KEYS = {"id", "description", "enabled", "agents", "profiles", "integrations", "tier", "budget", "access", "mcp", "tools", "audit", "instructions"}
ACCESS_KEYS = {"writePaths", "denyReadPaths", "denyWritePaths", "outsideWritePaths"}
RUNTIME_KEYS = {"hookPython", "hookTimeout", "failClosed", "failClosedProfiles", "claudeSessionDeny"}
# Seconds Claude Code waits for a harness hook. The hook itself takes well under a second;
# the cap keeps a stuck interpreter from stalling every edit (Claude Code's default is far longer).
DEFAULT_HOOK_TIMEOUT = 30
MAX_HOOK_TIMEOUT = 600
WORKFLOW_RUN_KEYS = {"isolation", "worktreeDir", "branchPrefix", "allowNetwork", "denyCommands"}
WORKFLOW_RUN_DEFAULTS = {
    "isolation": "worktree",
    "worktreeDir": "../{project}-worktrees",
    "branchPrefix": "speckit/",
    "allowNetwork": True,
    "denyCommands": [],
}
# Pseudo-agent whose rules apply to the agent CLI that Spec Kit spawns for workflow steps.
WORKFLOW_AGENT = "speckit-workflow"
WORKFLOW_CLAUDE_SETTINGS = ".specify/harness/workflow-claude-settings.json"
WRITE_TOOLS = ["Edit", "MultiEdit", "Write", "NotebookEdit"]
READ_TOOLS = ["Read", "Grep", "Glob"]
SHELL_TOOLS = ["Bash", "PowerShell"]
# Tools the audit hook logs: changes, commands, delegation, web and MCP. Read/Grep/Glob
# are left out on purpose: each logged call starts a Python process (~0.3 s on Windows).
AUDIT_MATCHER = "Edit|MultiEdit|Write|NotebookEdit|Bash|PowerShell|Skill|Agent|Task|WebFetch|WebSearch|mcp__.*"
HOOK_LAUNCHER = ".specify/harness/hooks/run-hook.sh"
# A plain command such as "python3" or "py -3": it is pasted into a sh script.
SAFE_COMMAND = re.compile(r"^[A-Za-z0-9_./\\:+-]+( [A-Za-z0-9_./\\:+-]+)*$")
# Copilot custom agents restrict tools only through an allowlist of these aliases.
COPILOT_TOOLS = ["read", "edit", "search", "execute", "agent", "web", "todo"]
COPILOT_TOOL_ALIASES = {
    "read": "read", "notebookread": "read",
    "edit": "edit", "multiedit": "edit", "write": "edit", "notebookedit": "edit",
    "search": "search", "grep": "search", "glob": "search",
    "execute": "execute", "shell": "execute", "bash": "execute", "powershell": "execute",
    "agent": "agent", "task": "agent", "custom-agent": "agent",
    "web": "web", "webfetch": "web", "websearch": "web",
    "todo": "todo", "todowrite": "todo",
}
OVERRIDES_TEMPLATE = {
    "schemaVersion": 1,
    "tiers": {},
    "agents": {},
    "skillTiers": {},
    "runtime": {},
    "policies": [],
}


def read_text(path):
    return path.read_text(encoding="utf-8").replace("\r\n", "\n")


def fail(message):
    sys.exit(f"Harness error: {message}")


def merge_harness(base, override):
    """Overrides deep-merge tiers/agents/runtime, replace skillTiers/complexity lists, and replace or append policies by id."""
    merged = copy.deepcopy(base)
    for tier, spec in override.get("tiers", {}).items():
        target = merged["tiers"].setdefault(tier, {})
        for key, value in spec.items():
            if isinstance(value, dict):
                target.setdefault(key, {}).update(value)
            else:
                target[key] = value
    for key in ("tierOrder", "defaultTier"):
        if key in override:
            merged[key] = override[key]
    for agent_id, values in override.get("agents", {}).items():
        merged["agents"].setdefault(agent_id, {}).update(values)
    for key in ("skillTiers", "complexity"):
        merged.setdefault(key, {}).update(override.get(key, {}))
    merged.setdefault("runtime", {}).update(override.get("runtime", {}))
    merged.setdefault("workflowRuns", {}).update(override.get("workflowRuns", {}))
    policies = {policy["id"]: index for index, policy in enumerate(merged["policies"])}
    for policy in override.get("policies", []):
        if policy.get("id") in policies:
            merged["policies"][policies[policy["id"]]] = policy
        else:
            merged["policies"].append(policy)
    return merged


def is_string_list(value):
    return isinstance(value, list) and all(isinstance(item, str) and item for item in value)


def validate_harness(harness):
    order = harness.get("tierOrder") or []
    if not order:
        fail("tierOrder is empty")
    for tier in order:
        if tier not in harness.get("tiers", {}):
            fail(f"tier '{tier}' has no definition")
    if harness.get("defaultTier") not in order:
        fail(f"defaultTier '{harness.get('defaultTier')}' is not in tierOrder")
    for agent_id, values in harness.get("agents", {}).items():
        if values.get("tier") not in order:
            fail(f"agent '{agent_id}' uses unknown tier '{values.get('tier')}'")
    for tier in harness.get("skillTiers", {}):
        if tier not in order:
            fail(f"skillTiers uses unknown tier '{tier}'")
    runtime = harness.get("runtime", {})
    unknown = set(runtime) - RUNTIME_KEYS
    if unknown:
        fail(f"runtime has unknown keys: {', '.join(sorted(unknown))}")
    hook_python = runtime.get("hookPython")
    if hook_python is not None and (not isinstance(hook_python, str) or not SAFE_COMMAND.match(hook_python)):
        fail("runtime.hookPython must be a plain command such as 'python3' or 'py -3' (no quotes or spaces in paths)")
    hook_timeout = runtime.get("hookTimeout", DEFAULT_HOOK_TIMEOUT)
    if isinstance(hook_timeout, bool) or not isinstance(hook_timeout, int) or not 1 <= hook_timeout <= MAX_HOOK_TIMEOUT:
        fail(f"runtime.hookTimeout must be a whole number of seconds from 1 to {MAX_HOOK_TIMEOUT}")
    for key in ("failClosed", "claudeSessionDeny"):
        if key in runtime and not isinstance(runtime[key], bool):
            fail(f"runtime.{key} must be true or false")
    if "failClosedProfiles" in runtime and not (runtime["failClosedProfiles"] == [] or is_string_list(runtime["failClosedProfiles"])):
        fail("runtime.failClosedProfiles must be a list of profile names")
    runs = harness.get("workflowRuns", {})
    unknown = set(runs) - WORKFLOW_RUN_KEYS
    if unknown:
        fail(f"workflowRuns has unknown keys: {', '.join(sorted(unknown))}")
    if runs.get("isolation", "worktree") not in ("worktree", "in-place"):
        fail("workflowRuns.isolation must be 'worktree' or 'in-place'")
    for key in ("worktreeDir", "branchPrefix"):
        if key in runs and not (isinstance(runs[key], str) and runs[key]):
            fail(f"workflowRuns.{key} must be a non-empty string")
    if "allowNetwork" in runs and not isinstance(runs["allowNetwork"], bool):
        fail("workflowRuns.allowNetwork must be true or false")
    if "denyCommands" in runs and not (runs["denyCommands"] == [] or is_string_list(runs["denyCommands"])):
        fail("workflowRuns.denyCommands must be a list of command prefixes")
    seen = set()
    for policy in harness.get("policies", []):
        policy_id = policy.get("id")
        if not policy_id or policy_id in seen:
            fail(f"policy id missing or duplicated: {policy_id}")
        seen.add(policy_id)
        unknown = set(policy) - POLICY_KEYS
        if unknown:
            fail(f"policy '{policy_id}' has unknown keys: {', '.join(sorted(unknown))}")
        for tier in (policy.get("tier"), policy.get("budget", {}).get("maxTier")):
            if tier is not None and tier not in order:
                fail(f"policy '{policy_id}' uses unknown tier '{tier}'")
        # Wrong types would silently widen or drop a policy: "agents": "speckit-role-*" is read
        # character by character, and "enabled": "false" is truthy.
        if "enabled" in policy and not isinstance(policy["enabled"], bool):
            fail(f"policy '{policy_id}' enabled must be true or false")
        for key in ("agents", "profiles", "integrations"):
            if key in policy and not is_string_list(policy[key]):
                fail(f"policy '{policy_id}' {key} must be a list of names")
        for key in ("mcp", "tools"):
            if key in policy:
                if not isinstance(policy[key], dict) or set(policy[key]) - {"deny"}:
                    fail(f"policy '{policy_id}' {key} must be an object with a 'deny' list")
                if "deny" in policy[key] and not (policy[key]["deny"] == [] or is_string_list(policy[key]["deny"])):
                    fail(f"policy '{policy_id}' {key}.deny must be a list of names")
        if "audit" in policy and not isinstance(policy["audit"], bool):
            fail(f"policy '{policy_id}' audit must be true or false")
        access = policy.get("access", {})
        if not isinstance(access, dict):
            fail(f"policy '{policy_id}' access must be an object")
        unknown = set(access) - ACCESS_KEYS
        if unknown:
            fail(f"policy '{policy_id}' access has unknown keys: {', '.join(sorted(unknown))}")
        if "writePaths" in access and access["writePaths"] is not None and not (access["writePaths"] == [] or is_string_list(access["writePaths"])):
            fail(f"policy '{policy_id}' access.writePaths must be null or a list of globs")
        for key in ("denyReadPaths", "denyWritePaths", "outsideWritePaths"):
            if key in access and not (access[key] == [] or is_string_list(access[key])):
                fail(f"policy '{policy_id}' access.{key} must be a list of globs")


def policy_applies(policy, agent_id, profile, integration):
    if not policy.get("enabled", True):
        return False
    if not any(fnmatch.fnmatchcase(agent_id, pattern) for pattern in policy.get("agents", ["*"])):
        return False
    if "profiles" in policy and profile not in policy["profiles"]:
        return False
    if "integrations" in policy and integration not in policy["integrations"]:
        return False
    return True


def effective_rules(agent_id, profile, integration, harness):
    order = harness["tierOrder"]
    rules = {
        "tier": harness["agents"].get(agent_id, {}).get("tier", harness["defaultTier"]),
        "maxTier": None,
        "maxTurns": None,
        "writePaths": None,
        "outsideWritePaths": None,
        "denyWritePaths": [],
        "denyReadPaths": [],
        "mcpDeny": [],
        "toolsDeny": [],
        "audit": False,
        "instructions": [],
        "policies": [],
    }
    for policy in harness["policies"]:
        if not policy_applies(policy, agent_id, profile, integration):
            continue
        rules["policies"].append(policy["id"])
        if "tier" in policy:
            rules["tier"] = policy["tier"]
        budget = policy.get("budget", {})
        for key in ("maxTurns", "maxTier"):
            if key in budget:
                rules[key] = budget[key]
        access = policy.get("access", {})
        if "writePaths" in access:
            rules["writePaths"] = None if access["writePaths"] is None else list(access["writePaths"])
        if "outsideWritePaths" in access:
            rules["outsideWritePaths"] = rules["outsideWritePaths"] or []
            rules["outsideWritePaths"] += [item for item in access["outsideWritePaths"] if item not in rules["outsideWritePaths"]]
        for key, source in (("denyWritePaths", access.get("denyWritePaths", [])), ("denyReadPaths", access.get("denyReadPaths", [])), ("mcpDeny", policy.get("mcp", {}).get("deny", [])), ("toolsDeny", policy.get("tools", {}).get("deny", []))):
            rules[key] += [item for item in source if item not in rules[key]]
        if "audit" in policy:
            rules["audit"] = bool(policy["audit"])
        if policy.get("instructions"):
            rules["instructions"].append(policy["instructions"])
    if rules["maxTier"] and order.index(rules["tier"]) > order.index(rules["maxTier"]):
        rules["tier"] = rules["maxTier"]
    return rules


def session_read_deny(profile, harness):
    """Claude Code permission rules for read guards that apply to every agent.

    They live in .claude/settings.json, so Claude Code also enforces them on Bash
    file commands and search results, and in the main conversation.
    """
    if not harness.get("runtime", {}).get("claudeSessionDeny", True):
        return []
    rules = []
    for policy in harness["policies"]:
        if "*" not in policy.get("agents", ["*"]) or not policy_applies(policy, "*", profile, "claude"):
            continue
        for pattern in policy.get("access", {}).get("denyReadPaths", []):
            rule = f"Read({pattern})"
            if rule not in rules:
                rules.append(rule)
    return rules


def fail_closed(harness, profile):
    runtime = harness.get("runtime", {})
    return bool(runtime.get("failClosed")) or profile in (runtime.get("failClosedProfiles") or [])


def hook_timeout(harness):
    return harness.get("runtime", {}).get("hookTimeout", DEFAULT_HOOK_TIMEOUT)


def workflow_runs(harness):
    runs = dict(WORKFLOW_RUN_DEFAULTS)
    runs.update(harness.get("workflowRuns", {}))
    return runs


def needs_pre_hook(rules):
    return rules["writePaths"] is not None or bool(rules["denyWritePaths"]) or rules["outsideWritePaths"] is not None


def tier_runtime(harness, tier, integration):
    return harness["tiers"][tier].get(integration, {})


def describe_tier(harness, tier, integration):
    spec = tier_runtime(harness, tier, integration)
    model = spec.get("model") or "mặc định của phiên"
    effort = spec.get("effort") or spec.get("reasoning_effort") or "mặc định"
    return f"model `{model}`, effort `{effort}`"


def copilot_mcp_servers(target):
    """MCP servers configured for VS Code in the project, used to keep them in a tools allowlist."""
    path = target / ".vscode" / "mcp.json"
    if not path.is_file():
        return []
    text = read_text(path)
    try:
        config = json.loads(text)
    except json.JSONDecodeError:
        try:
            config = json.loads("\n".join(line for line in text.splitlines() if not line.lstrip().startswith("//")))
        except json.JSONDecodeError:
            print(f"WARNING: Cannot read {path}; MCP servers are left out of Copilot tool allowlists.", file=sys.stderr)
            return []
    servers = config.get("servers") if isinstance(config, dict) else None
    return sorted(servers) if isinstance(servers, dict) else []


def copilot_tools(rules, mcp_servers):
    """Allowlist for the Copilot 'tools' field, or None when the agent keeps every tool."""
    denied = {COPILOT_TOOL_ALIASES[tool.lower()] for tool in rules["toolsDeny"] if tool.lower() in COPILOT_TOOL_ALIASES}
    if rules["writePaths"] == []:
        denied.add("edit")
    if not denied and not rules["mcpDeny"]:
        return None
    return [tool for tool in COPILOT_TOOLS if tool not in denied] + [f"{server}/*" for server in mcp_servers if server not in rules["mcpDeny"]]


def codex_shell_disabled(rules):
    return any(COPILOT_TOOL_ALIASES.get(tool.lower()) == "execute" for tool in rules["toolsDeny"])


def code_list(items):
    return ", ".join(f"`{item}`" for item in items)


def missing_extension_skills(target):
    """Skills of lock extensions that are not installed in the project (e.g. online-only ones after --offline)."""
    lock = json.loads(read_text(STARTER_ROOT / "extensions.lock.json"))
    missing = {}
    for entry in lock.get("extensions", []):
        if entry.get("bundled"):
            continue
        if not (target / ".specify" / "extensions" / entry["id"] / "extension.yml").is_file():
            for skill in entry.get("skills", []):
                missing[skill] = entry["id"]
    return missing


def unavailable_section(body, missing):
    """A note telling the agent to skip steps whose skills are not installed; empty when none are referenced."""
    used = sorted({skill for skill in missing if re.search(r"\b" + re.escape(skill) + r"\b", body)})
    if not used:
        return ""
    extensions = sorted({missing[skill] for skill in used})
    return "\n".join([
        "## Extension chưa cài / Extensions not installed",
        "",
        f"Project này chưa cài extension: {', '.join(extensions)} (không thuộc profile này, hoặc là extension online-only bị bỏ qua khi cài offline). "
        f"Bỏ qua mọi bước dùng các skill sau, ghi \"skipped: extension not installed\" vào báo cáo và tiếp tục bước kế tiếp: {code_list(used)}.",
        "",
        f"This project does not have these extensions installed: {', '.join(extensions)} (not part of this profile, or online-only and skipped by an offline install). "
        "Skip every step that uses the skills above, record \"skipped: extension not installed\" in the report, and continue with the next step. "
        "Online-only extensions are added by re-running the installer online; others by choosing a profile that includes them.",
    ])


def harness_section(agent_id, rules, harness, integration, tools_allowlist, session_rules, closed):
    order = harness["tierOrder"]
    claude = integration == "claude"
    lines = ["## Harness", "", "### Cấu hình hiệu lực cho agent này", ""]
    lines.append(f"- Tier mặc định: `{rules['tier']}` ({describe_tier(harness, rules['tier'], integration)}).")
    max_tier = rules["maxTier"] or order[-1]
    lines.append(f"- Tier tối đa được phép: `{max_tier}`.")
    if rules["maxTurns"]:
        note = "bắt buộc bởi Claude Code" if claude else "chỉ dẫn"
        lines.append(f"- Giới hạn {rules['maxTurns']} lượt cho mỗi lần chạy ({note}); gần hết thì tóm tắt tiến độ và dừng.")
    if rules["writePaths"] is None:
        lines.append("- Ghi file: theo phạm vi role, không giới hạn đường dẫn.")
    elif not rules["writePaths"]:
        note = {"claude": "bắt buộc bởi Claude Code", "copilot": "bắt buộc bằng danh sách `tools`", "codex": "chỉ dẫn; Codex không cho agent tự đổi sandbox"}[integration]
        lines.append(f"- Chỉ đọc: không được ghi file ({note}).")
    else:
        note = "bắt buộc bằng hook" if claude else "chỉ dẫn"
        lines.append(f"- Chỉ được ghi vào: {code_list(rules['writePaths'])} ({note}). Mẫu bắt đầu bằng `/` tính từ thư mục gốc project. Cần ghi chỗ khác thì ủy quyền cho role phụ trách.")
    if rules["outsideWritePaths"] is not None:
        note = {"claude": "bắt buộc bằng hook", "copilot": "chỉ dẫn", "codex": "chỉ dẫn"}[integration]
        extra = code_list(rules["outsideWritePaths"]) or "không có"
        lines.append(f"- Không ghi ra ngoài thư mục project, trừ: {extra} ({note}).")
    if rules["denyWritePaths"]:
        note = "bắt buộc bằng hook, ưu tiên hơn phạm vi ghi" if claude else "chỉ dẫn"
        lines.append(f"- Không được sửa (vùng bảo vệ): {code_list(rules['denyWritePaths'])} ({note}). Cần thay đổi thì dừng và báo người dùng.")
    if rules["denyReadPaths"]:
        note = "chỉ dẫn"
        if claude:
            if not reads_need_hook(rules, session_rules):
                note = "bắt buộc bằng `permissions.deny` trong `.claude/settings.json`; lệnh shell kiểm tra bằng hook"
            else:
                note = "bắt buộc bằng hook" + (" và `permissions.deny` trong `.claude/settings.json`" if session_rules else "")
        lines.append(f"- Không đọc: {code_list(rules['denyReadPaths'])} ({note}).")
    if claude:
        lines.append("- Lệnh shell (Bash/PowerShell): hook kiểm tra theo kinh nghiệm chuyển hướng `>`/`>>`, `tee`, `cp`/`mv`/`rm`/`sed -i`, cmdlet ghi file của PowerShell và tham số trỏ tới file secret. Đây không phải sandbox: không dùng script, ngôn ngữ khác hay cách gián tiếp để vượt các quy tắc trên.")
    else:
        lines.append("- Không dùng shell, script hay cách gián tiếp để vượt các quy tắc trên.")
    if rules["mcpDeny"]:
        note = {"claude": "bắt buộc bởi Claude Code", "copilot": "bắt buộc bằng danh sách `tools`", "codex": "chỉ dẫn"}[integration]
        lines.append(f"- Không dùng MCP server: {code_list(rules['mcpDeny'])} ({note}).")
    if rules["toolsDeny"]:
        note = {"claude": "bắt buộc bởi Claude Code", "copilot": "bắt buộc bằng danh sách `tools`", "codex": "shell tắt bằng `features.shell_tool`, tool khác: chỉ dẫn" if codex_shell_disabled(rules) else "chỉ dẫn"}[integration]
        lines.append(f"- Không dùng tool: {code_list(rules['toolsDeny'])} ({note}).")
    if tools_allowlist is not None:
        lines.append(f"- Tool được phép trong Copilot: {code_list(tools_allowlist)}. MCP server mới thêm vào `.vscode/mcp.json` cần chạy lại installer.")
    if rules["audit"] and claude:
        lines.append("- Lần ghi/sửa file, lệnh shell, skill, subagent, web và MCP được ghi vào `.specify/harness/logs/tool-usage.jsonl` (không ghi Read/Grep/Glob).")
    if claude:
        mode = "chặn tool (failClosed)" if closed else "cho qua và in cảnh báo"
        lines.append(f"- Khi harness lỗi (thiếu Python, cấu hình hỏng): {mode}.")
    lines.append(f"- Policy áp dụng: {code_list(rules['policies']) or 'không có'}.")

    lines += ["", "### Chọn tier theo độ phức tạp", "", "| Tier | Dùng cho | Cấu hình |", "|---|---|---|"]
    for tier in order:
        lines.append(f"| `{tier}` | {harness['tiers'][tier].get('label', '')} | {describe_tier(harness, tier, integration)} |")
    complexity = harness.get("complexity", {})
    if complexity.get(order[-1]):
        lines += ["", f"Tiêu chí `{order[-1]}`:", ""] + [f"- {item}" for item in complexity[order[-1]]]
    if complexity.get(order[0]):
        lines += ["", f"Tiêu chí `{order[0]}`:", ""] + [f"- {item}" for item in complexity[order[0]]]
    lines += ["", "Không khớp tiêu chí nào: dùng tier mặc định của agent đích."]
    for tier in order:
        skills = harness.get("skillTiers", {}).get(tier)
        if skills:
            lines.append(f"Skill mặc định tier `{tier}`: {code_list(skills)}.")
    delegation = {
        "claude": "Khi ủy quyền bằng Agent tool, truyền `model` và `effort` của tier đã chọn; bỏ trống nếu tier trùng tier mặc định của agent đích.",
        "codex": "Khi spawn agent, truyền `agent_type`, `reasoning_effort` của tier đã chọn và `model` nếu tier có cấu hình model.",
        "copilot": "Copilot không đổi được model khi gọi subagent: nếu tier cần cao hơn tier mặc định của agent đích, báo người dùng chọn model mạnh hơn trong model picker trước khi tiếp tục.",
    }[integration]
    lines += [
        "",
        "Quy tắc:",
        "",
        "1. Trước mỗi bước hoặc mỗi lần ủy quyền, phân loại độ phức tạp; tier = mức cao hơn giữa tiêu chí trên và tier mặc định của skill.",
        f"2. Không vượt tier tối đa `{max_tier}`; bước cần tier cao hơn thì dừng và hỏi người dùng.",
        f"3. {delegation}",
        "4. Bản thân đang chạy ở tier thấp hơn mức bước đòi hỏi: không cố làm, báo lại để chạy ở tier phù hợp.",
        "5. Ghi tier đã dùng cho từng bước vào báo cáo.",
    ]
    if rules["instructions"]:
        lines += ["", "### Policy bổ sung", ""] + [f"- {text}" for text in rules["instructions"]]
    return "\n".join(lines)


def yaml_quote(value):
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def hook_command(agent_id, event, fail_closed):
    # ${CLAUDE_PROJECT_DIR} is substituted by Claude Code; the launcher picks a
    # Python interpreter at run time, so the agent file works on every OS.
    command = f'sh "${{CLAUDE_PROJECT_DIR}}/{HOOK_LAUNCHER}" {event} --agent {agent_id}'
    return command + (" --fail-closed" if fail_closed and event == "pre" else "")


def reads_need_hook(rules, session_rules):
    """True when a denyReadPaths pattern is not already enforced by permissions.deny.

    Claude Code applies Read(...) deny rules to Read, Grep and Glob itself, so the
    hook (one Python start per call) is only needed for patterns the session does not cover.
    """
    covered = set(session_rules or [])
    return any(f"Read({pattern})" not in covered for pattern in rules["denyReadPaths"])


def pre_tool_matchers(rules, session_rules=()):
    matchers = []
    if needs_pre_hook(rules):
        matchers += WRITE_TOOLS
    if reads_need_hook(rules, session_rules):
        matchers += READ_TOOLS
    if matchers or rules["denyReadPaths"]:
        # Shell commands can still name secret files, which permissions.deny does not see.
        matchers += SHELL_TOOLS
    if rules["mcpDeny"]:
        # permissions.deny only matches the exact server name; claude.ai connectors and plugin
        # servers carry a prefix (mcp__claude_ai_Atlassian__...), which the hook also checks.
        matchers.append("mcp__.*")
    return matchers


def workflow_claude_settings(rules, runs, session_rules, closed, timeout=DEFAULT_HOOK_TIMEOUT):
    """Settings that Claude Code loads (--settings) for every workflow step.

    Workflow steps run `claude -p` with nobody to approve tools, so edits and the shell
    are pre-approved here, while the harness hook and the deny rules still apply.
    """
    deny = list(session_rules)
    for command in runs["denyCommands"]:
        for tool in SHELL_TOOLS:
            for rule in (f"{tool}({command}:*)", f"{tool}({command} *)"):
                if rule not in deny:
                    deny.append(rule)
    if not runs["allowNetwork"]:
        deny += [tool for tool in ("WebFetch", "WebSearch") if tool not in deny]
    deny += [tool for tool in rules["toolsDeny"] if tool not in deny]
    deny += [f"mcp__{server}" for server in rules["mcpDeny"] if f"mcp__{server}" not in deny]
    # Defence in depth: Claude Code itself refuses edits of protected paths (Edit rules cover every
    # file-editing tool), even if the hook cannot run.
    for pattern in rules["denyWritePaths"]:
        if not pattern.startswith(("~/", "$TMP/")) and f"Edit({pattern})" not in deny:
            deny.append(f"Edit({pattern})")
    settings = {"permissions": {"defaultMode": "acceptEdits", "allow": list(SHELL_TOOLS), "deny": deny}}
    hooks = {}
    matchers = pre_tool_matchers(rules, session_rules)
    if matchers:
        hook = {"type": "command", "command": hook_command(WORKFLOW_AGENT, "pre", closed), "timeout": timeout}
        if closed:
            hook["onFailure"] = "block"
        hooks["PreToolUse"] = [{"matcher": "|".join(matchers), "hooks": [hook]}]
    if rules["audit"]:
        hooks["PostToolUse"] = [{"matcher": AUDIT_MATCHER, "hooks": [{"type": "command", "command": hook_command(WORKFLOW_AGENT, "post", closed), "timeout": timeout}]}]
    if hooks:
        settings["hooks"] = hooks
    return settings


def claude_frontmatter(agent_id, description, rules, harness, closed, session_rules=()):
    tier = tier_runtime(harness, rules["tier"], "claude")
    lines = ["---", f"name: {agent_id}", f"description: {yaml_quote(description)}"]
    if tier.get("model"):
        lines.append(f"model: {tier['model']}")
    if tier.get("effort"):
        lines.append(f"effort: {tier['effort']}")
    if rules["maxTurns"]:
        lines.append(f"maxTurns: {rules['maxTurns']}")
    disallowed = list(rules["toolsDeny"]) + [f"mcp__{server}" for server in rules["mcpDeny"]]
    if rules["writePaths"] == []:
        disallowed += [tool for tool in WRITE_TOOLS if tool not in disallowed]
    if disallowed:
        lines.append("disallowedTools: " + ", ".join(disallowed))
    pre_matchers = pre_tool_matchers(rules, session_rules)
    if pre_matchers or rules["audit"]:
        lines.append("hooks:")
        if pre_matchers:
            lines += [
                "  PreToolUse:",
                f"    - matcher: {yaml_quote('|'.join(pre_matchers))}",
                "      hooks:",
                "        - type: command",
                f"          command: {yaml_quote(hook_command(agent_id, 'pre', closed))}",
                f"          timeout: {hook_timeout(harness)}",
            ]
            if closed:
                # Claude Code v2.1.295+: a hook that cannot start or times out also blocks.
                lines.append("          onFailure: block")
        if rules["audit"]:
            lines += [
                "  PostToolUse:",
                f"    - matcher: {yaml_quote(AUDIT_MATCHER)}",
                "      hooks:",
                "        - type: command",
                f"          command: {yaml_quote(hook_command(agent_id, 'post', closed))}",
                f"          timeout: {hook_timeout(harness)}",
            ]
    lines.append("---")
    return "\n".join(lines)


def toml_string(value):
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def render(agent_id, description, body, rules, harness, integration, notice, tools_allowlist, closed, session_rules=()):
    if integration == "claude":
        return f"{claude_frontmatter(agent_id, description, rules, harness, closed, session_rules)}\n\n<!-- {notice} -->\n\n{body}"
    tier = tier_runtime(harness, rules["tier"], integration)
    if integration == "copilot":
        model_line = f"model: {yaml_quote(tier['model'])}\n" if tier.get("model") else ""
        tools_line = "tools: [" + ", ".join(yaml_quote(tool) for tool in tools_allowlist) + "]\n" if tools_allowlist is not None else ""
        return f"---\nname: {agent_id}\ndescription: {yaml_quote(description)}\n{model_line}{tools_line}---\n\n<!-- {notice} -->\n\n{body}"
    if "'''" in body:
        fail(f"agent '{agent_id}' cannot be rendered as a TOML literal string")
    # Custom Codex agents inherit the parent session's sandbox, approvals and MCP
    # servers; only capability reducers such as features.shell_tool are honoured.
    lines = [f"# {notice}", f"name = {toml_string(agent_id)}", f"description = {toml_string(description)}"]
    if tier.get("model"):
        lines.append(f"model = {toml_string(tier['model'])}")
    if tier.get("reasoning_effort"):
        lines.append(f"model_reasoning_effort = {toml_string(tier['reasoning_effort'])}")
    lines.append(f"developer_instructions = '''\n{body}'''")
    if codex_shell_disabled(rules):
        lines += ["", "[features]", "shell_tool = false"]
    return "\n".join(lines) + "\n"


def write_file(path, content, dry_run, label):
    if dry_run:
        print(f"DRY-RUN: write {label}")
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    # Atomic: a hook reading effective.json, or a crash, never sees a half-written file.
    temporary = path.with_name(f".{path.name}.{os.getpid()}.tmp")
    try:
        temporary.write_bytes(content.encode("utf-8"))
        os.replace(temporary, path)
    finally:
        if temporary.exists():
            temporary.unlink()


def read_json(path):
    try:
        return json.loads(read_text(path)) if path.is_file() else None
    except json.JSONDecodeError:
        return None


def update_claude_settings(target, rules, previous_rules, dry_run):
    """Merge managed permission rules into .claude/settings.json without touching others."""
    path = target / ".claude" / "settings.json"
    if not rules and not previous_rules:
        return
    settings = {}
    if path.exists():
        settings = read_json(path)
        if not isinstance(settings, dict):
            print(f"WARNING: {path} is not valid JSON; Full Speckit permission rules were not applied.", file=sys.stderr)
            return
    permissions = settings.setdefault("permissions", {})
    deny = permissions.get("deny", []) if isinstance(permissions, dict) else None
    if not isinstance(deny, list):
        print(f"WARNING: {path} has an unexpected 'permissions' shape; Full Speckit permission rules were not applied.", file=sys.stderr)
        return
    updated = [rule for rule in deny if rule not in previous_rules or rule in rules]
    updated += [rule for rule in rules if rule not in updated]
    if updated == deny and path.exists():
        return
    permissions["deny"] = updated
    write_file(path, json.dumps(settings, ensure_ascii=False, indent=2) + "\n", dry_run, ".claude/settings.json (permissions.deny)")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target", default=".")
    parser.add_argument("--profile", default="full-governed")
    parser.add_argument("--integration", default="codex", choices=sorted(SETTINGS))
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    settings = SETTINGS[args.integration]
    target = pathlib.Path(args.target).resolve()
    agent_list = STARTER_ROOT / "agents" / "profiles" / f"{args.profile}.txt"
    if not agent_list.is_file():
        sys.exit(f"Agent list for profile '{args.profile}' is missing. Re-extract the bundle and try again.")
    agent_ids = [line.strip() for line in read_text(agent_list).splitlines() if line.strip() and not line.strip().startswith("#")]

    harness = json.loads(read_text(STARTER_ROOT / "harness" / "harness.json"))
    overrides_path = target / ".specify" / "harness" / "overrides.json"
    if overrides_path.is_file():
        try:
            harness = merge_harness(harness, json.loads(read_text(overrides_path)))
        except (json.JSONDecodeError, KeyError, TypeError, AttributeError) as error:
            fail(f"invalid {overrides_path}: {error}")
        print(f"[Full Speckit] Applying harness overrides from .specify/harness/overrides.json")
    validate_harness(harness)
    runtime = harness.get("runtime", {})
    closed = fail_closed(harness, args.profile)
    runs = workflow_runs(harness)

    shared = "\n\n".join(
        read_text(STARTER_ROOT / "agents" / "shared" / name).strip()
        for name in ("common.md", f"runtime-{args.integration}.md")
    )
    version = read_text(STARTER_ROOT / "VERSION").strip()
    notice = f"{MANAGED_MARKER} {version}. Local edits are replaced on reinstall; copy under a new name to customize."
    destination_dir = target / settings["directory"]
    harness_dir = target / ".specify" / "harness"
    previous = read_json(harness_dir / "effective.json") or {}
    session_rules = session_read_deny(args.profile, harness) if args.integration == "claude" else []
    mcp_servers = copilot_mcp_servers(target) if args.integration == "copilot" else []
    effective_agents = {}
    missing_skills = missing_extension_skills(target)

    print(f"[Full Speckit] Installing {len(agent_ids)} agents for '{args.integration}' into {settings['directory']}")
    for agent_id in agent_ids:
        source = STARTER_ROOT / "agents" / "definitions" / f"{agent_id}.md"
        if not source.is_file():
            sys.exit(f"Agent definition '{agent_id}' is missing from the bundle.")
        match = re.match(r"^---\n(?P<front>[\s\S]*?)\n---\n(?P<body>[\s\S]*)$", read_text(source))
        if not match:
            sys.exit(f"Agent definition '{agent_id}' has no frontmatter.")
        description = re.search(r'(?m)^description:\s*"(?P<d>[^"]+)"\s*$', match.group("front"))
        if not description:
            sys.exit(f"Agent definition '{agent_id}' has no description.")
        rules = effective_rules(agent_id, args.profile, args.integration, harness)
        effective_agents[agent_id] = rules
        tools_allowlist = copilot_tools(rules, mcp_servers) if args.integration == "copilot" else None
        unavailable = unavailable_section(match.group("body"), missing_skills)
        if unavailable:
            print(f"[Full Speckit] {agent_id}: steps using extensions that are not installed are marked to be skipped")
        body = "\n\n".join([part for part in (match.group("body").strip(), unavailable) if part] + [shared, harness_section(agent_id, rules, harness, args.integration, tools_allowlist, session_rules, closed)]) + "\n"
        body = body.replace("{{INVOKE}}", settings["invoke"]).replace("{{SKILLS_DIR}}", settings["skills"])
        content = render(agent_id, description.group("d"), body, rules, harness, args.integration, notice, tools_allowlist, closed, session_rules)

        destination = destination_dir / f"{agent_id}{settings['suffix']}"
        if destination.exists() and MANAGED_MARKER not in destination.read_text(encoding="utf-8"):
            print(f"WARNING: Agent '{agent_id}' exists without the Full Speckit marker; it was left unchanged.", file=sys.stderr)
            continue
        write_file(destination, content, args.dry_run, f"{settings['directory']}/{agent_id}{settings['suffix']}")

    # Rules for the agent CLI that `specify workflow run` spawns (see run_workflow.py).
    workflow_rules = effective_rules(WORKFLOW_AGENT, args.profile, args.integration, harness)
    effective_agents[WORKFLOW_AGENT] = workflow_rules
    effective = {
        "generatedBy": f"{MANAGED_MARKER} {version}",
        "profile": args.profile,
        "integration": args.integration,
        "runtime": {
            "hookPython": runtime.get("hookPython"),
            "failClosed": closed,
            "claudeSessionDeny": session_rules,
        },
        "workflowRuns": runs,
        "tierOrder": harness["tierOrder"],
        "tiers": harness["tiers"],
        "skillTiers": harness.get("skillTiers", {}),
        "agents": effective_agents,
    }
    write_file(harness_dir / "effective.json", json.dumps(effective, ensure_ascii=False, indent=2) + "\n", args.dry_run, ".specify/harness/effective.json")
    launcher = read_text(STARTER_ROOT / "harness" / "hooks" / "run-hook.sh")
    configured = runtime.get("hookPython")
    # sh drops unquoted backslashes (C:\Python\python.exe -> C:Pythonpython.exe); Git Bash accepts '/'.
    launcher = launcher.replace("# @@CONFIGURED_PYTHON@@", f"run_now {configured.replace(chr(92), '/')}" if configured else "# runtime.hookPython: not set")
    write_file(target / HOOK_LAUNCHER, launcher, args.dry_run, HOOK_LAUNCHER)
    settings_json = workflow_claude_settings(workflow_rules, runs, session_read_deny(args.profile, harness), closed, hook_timeout(harness))
    write_file(target / WORKFLOW_CLAUDE_SETTINGS, json.dumps(settings_json, ensure_ascii=False, indent=2) + "\n", args.dry_run, WORKFLOW_CLAUDE_SETTINGS)
    if args.dry_run:
        print("DRY-RUN: write .specify/harness/hooks/harness_hook.py")
        print("DRY-RUN: write .specify/harness/run_workflow.py")
    else:
        # Through write_file (atomic): a running agent's hook never loads a half-copied file.
        write_file(harness_dir / "hooks" / "harness_hook.py", read_text(STARTER_ROOT / "harness" / "hooks" / "harness_hook.py"), False, "")
        write_file(harness_dir / "run_workflow.py", read_text(STARTER_ROOT / "harness" / "run_workflow.py"), False, "")
    # Keep LF line endings for the sh launcher when the project uses core.autocrlf.
    write_file(harness_dir / ".gitattributes", "*.sh text eol=lf\n*.py text eol=lf\n", args.dry_run, ".specify/harness/.gitattributes")
    if not overrides_path.exists():
        write_file(overrides_path, json.dumps(OVERRIDES_TEMPLATE, indent=2) + "\n", args.dry_run, ".specify/harness/overrides.json")
    write_file(harness_dir / "logs" / ".gitignore", "*\n!.gitignore\n", args.dry_run, ".specify/harness/logs/.gitignore")
    previous_rules = previous.get("runtime", {}).get("claudeSessionDeny") or [] if previous.get("integration") == "claude" else []
    if args.integration == "claude":
        update_claude_settings(target, session_rules, previous_rules, args.dry_run)

    tiers = {}
    for agent_id, rules in effective_agents.items():
        if agent_id == WORKFLOW_AGENT:
            continue
        tiers.setdefault(rules["tier"], []).append(agent_id)
    for tier in harness["tierOrder"]:
        if tier in tiers:
            print(f"[Full Speckit]   {tier}: {len(tiers[tier])} agents")
    entry_agent = "speckit-flow-orchestrator" if args.profile == "full-governed" else f"speckit-flow-{args.profile}"
    print(f"[Full Speckit] Entry agent for '{args.profile}': {entry_agent}")


if __name__ == "__main__":
    main()
