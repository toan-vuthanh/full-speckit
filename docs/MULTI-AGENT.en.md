# Using Claude Code, GitHub Copilot and Codex

**English** | [Tiếng Việt](MULTI-AGENT.md)

The bundle supports three official Spec Kit `1.4.5` integrations. Choose one integration at install time; extensions are registered as Agent Skills in the agent's own folder.

| `-Integration` value | Agent | Skills folder | How to invoke |
|---|---|---|---|
| `claude` | Claude Code | `.claude/skills/speckit-*` | `/speckit-...` |
| `copilot` | GitHub Copilot | `.github/skills/speckit-*` | `/speckit-...` or pick the skill in Copilot Chat |
| `codex` | Codex | `.agents/skills/speckit-*` | `$speckit-...` |

## Namespace rules

Command names in the extension registry are `speckit.*`; Spec Kit generates the corresponding Agent Skills named `speckit-*` (`.` becomes `-`, for example `speckit.doctor.check` → `speckit-doctor-check`). The installer keeps Spec Kit's original skill names and does not change the namespace. Do not hand-edit files in `.specify/extensions`.

## New install

```powershell
.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration claude -Force
.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration copilot -Force
.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration codex -Force
```

Claude Code and Codex are CLI agents. Bootstrap only warns if the CLI is missing, so the repository can still be prepared; it does not install or log in to the agent itself. Copilot can run in VS Code or Copilot CLI.

## Switching the agent of an existing project

Do not rerun `specify init`. Use Spec Kit's integration manager:

You can let the installer perform a controlled switch:

```powershell
.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration claude -SwitchIntegration -Force
```

Or call the integration manager directly:

```powershell
cd C:\working\customer-project

specify integration switch claude --script ps --force
specify integration switch copilot --script ps --force --integration-options="--skills"
specify integration switch codex --script ps --force --integration-options="--skills"
```

After switching, check:

```powershell
specify integration status
.\path\to\starter\checks\validate-install.ps1 -TargetPath . -Profile full-governed -Integration claude
```

Only one integration is the default at any time. Spec Kit can manage several integrations in the same repository, but use `switch` when you need to change the default agent so that the shared templates and the way commands are invoked stay in sync.

## Jira MCP

`-ConfigureJira` works according to the chosen agent:

- Claude Code: registers a local MCP with `claude mcp add` in the project.
- GitHub Copilot/VS Code: merges the server into `.vscode/mcp.json`.
- Codex: registers with `codex mcp add`.

The Jira PAT is stored outside the repository at `~/.full-speckit/secrets/jira-<project>.env`. The Copilot configuration uses `${userHome}` so that each team member has their own secret file. Use `-ReplaceMcpServer` if you deliberately want to replace a registration with the same name.

```powershell
$env:JIRA_PERSONAL_TOKEN = Read-Host "Jira PAT" -AsSecureString |
  ForEach-Object { $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($_); try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($p) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p) } }

.\bootstrap.ps1 `
  -TargetPath C:\working\customer-project `
  -Profile jira-support `
  -Integration claude `
  -ConfigureJira `
  -JiraUrl https://jira.customer.example `
  -JiraProjectKey PROJ `
  -Force

Remove-Item Env:JIRA_PERSONAL_TOKEN
```

Do not commit `.env` files, PATs, `.claude.json` or the agent's user configuration.
