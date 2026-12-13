# Harness cho agent

[English](HARNESS.en.md) | **Tiếng Việt**

Harness quyết định mỗi flow/role agent chạy với **model và effort nào**, được **ghi/đọc ở đâu**, **không được sửa gì**, được dùng **MCP/tool nào**, **giới hạn chi phí** ra sao, và ghi **nhật ký tool**. Harness được render vào file agent lúc cài, nên mỗi agent CLI nhận cấu hình ở dạng native của nó.

## 1. Thành phần

| File | Vị trí | Chủ sở hữu |
|---|---|---|
| `harness/harness.json` | Bundle | Mặc định của Full Speckit |
| `harness/hooks/harness_hook.py` | Bundle → `.specify/harness/hooks/` | Hook Claude Code: chặn ghi/đọc (kể cả lệnh shell), ghi nhật ký |
| `harness/hooks/run-hook.sh` | Bundle → `.specify/harness/hooks/` | Launcher của hook: tự chọn Python trên Windows (Git Bash), macOS, Linux |
| `.specify/harness/overrides.json` | Project | Team dự án: ghi đè và thêm policy (installer chỉ tạo file rỗng, không bao giờ ghi đè) |
| `.specify/harness/effective.json` | Project | Sinh ra: cấu hình hiệu lực từng agent, hook đọc file này |
| `harness/run_workflow.py` | Bundle → `.specify/harness/` | Chạy `specify workflow` trong worktree riêng, nạp policy vào CLI của agent ([mục 6](#6-workflow-chạy-dưới-harness)) |
| `.specify/harness/workflow-claude-settings.json` | Project | Sinh ra: settings Claude Code cho bước workflow (hook, quyền, deny) |
| `.specify/harness/.gitattributes` | Project | Giữ `run-hook.sh` ở dạng LF khi repo dùng `core.autocrlf` |
| `.claude/settings.json` → `permissions.deny` | Project | Rule `Read(...)` cho policy áp dụng mọi agent (chỉ integration `claude`) |
| `.specify/harness/logs/tool-usage.jsonl`, `workflow-runs.jsonl` | Project | Nhật ký tool/MCP và các lần chạy workflow (đã gitignore) |

Áp dụng thay đổi: sửa `overrides.json` rồi chạy lại

```powershell
.\agents\install-agents.ps1 -TargetPath <project> -Profile <profile> -Integration <agent>
```

```bash
python3 agents/install_agents.py --target <project> --profile <profile> --integration <agent>
```

Renderer cần Python 3.8+ (`py -3`, `python3`, `python`, hoặc `uv run` mà bootstrap đã cài). Hook của Claude Code không ghi cứng lệnh Python của máy cài: `run-hook.sh` chọn lúc chạy theo thứ tự `FULL_SPECKIT_HOOK_PYTHON` → `runtime.hookPython` → `py -3` (Windows) hoặc `python3` → `python`/`python3` (bỏ qua alias Microsoft Store). Trên Windows, Claude Code chạy hook bằng Git Bash, nên cần Git for Windows (bootstrap đã cài).

Mỗi lần hook chạy là một lần khởi động Python, khoảng 0,25–0,3 giây trên Windows; phần kiểm tra luật chỉ mất vài mili giây. Để giảm số lần chạy, hook chạy trước tool chỉ bắt ghi/sửa file và lệnh shell (Read/Grep/Glob đã được `permissions.deny` chặn), hook audit không ghi Read/Grep/Glob. Trên Windows có thể bớt thêm khoảng 50 ms mỗi lần bằng cách đặt `runtime.hookPython` (hoặc biến `FULL_SPECKIT_HOOK_PYTHON`) là đường dẫn tuyệt đối tới `python.exe`, ví dụ `C:\Users\<user>\AppData\Local\Programs\Python\Python313\python.exe`, để bỏ qua bước `py -3` tìm Python.

## 2. Tier: model và effort theo độ phức tạp

| Tier | Dùng cho | Claude Code | Codex | Copilot |
|---|---|---|---|---|
| `low` | Báo cáo, đồng bộ, PR description, phân loại | `haiku`, effort `low` | reasoning `low` | model của phiên |
| `medium` | Spec, implement task rõ ràng, QA | `sonnet`, effort `medium` | reasoning `medium` | model của phiên |
| `high` | Kiến trúc, plan, bảo mật, brownfield, lỗi khó | `opus`, effort `high` | reasoning `high` | model của phiên |

Codex và Copilot mặc định giữ model của phiên vì tên model khác nhau theo tài khoản; đặt `model` trong overrides nếu muốn cố định.

Tier được chọn ở hai tầng:

1. **Mặc định theo agent** (render vào file agent): SA, orchestrator, flow full-governed/new-project/brownfield dùng `high`; PM dùng `low`; các agent còn lại dùng `medium`.
2. **Theo từng task** (lúc chạy): trước mỗi bước hoặc lần ủy quyền, agent phân loại độ phức tạp theo `complexity` và `skillTiers`, lấy mức cao hơn, rồi:
   - Claude Code: truyền `model` + `effort` vào Agent tool;
   - Codex: `spawn_agent` với `agent_type`, `reasoning_effort` (và `model` nếu có);
   - Copilot: không đổi được model khi gọi subagent, agent báo người dùng chọn model mạnh hơn.

Agent không bao giờ vượt `maxTier`. Ví dụ policy `lean-economy` giới hạn profile `lean-delivery` ở `medium`.

## 3. Mức độ bắt buộc theo agent CLI

| Cơ chế | Claude Code | Codex | Copilot |
|---|---|---|---|
| Model/effort mặc định | Bắt buộc (`model`, `effort`) | Bắt buộc (`model_reasoning_effort`, `model`) | `model` nếu cấu hình |
| Chọn tier theo task | Override khi ủy quyền | Override khi spawn | Chỉ dẫn |
| Giới hạn lượt (`maxTurns`) | Bắt buộc khi chạy như subagent; với `claude --agent` chưa được tài liệu Claude Code xác nhận | Chỉ dẫn | Chỉ dẫn |
| Phạm vi ghi (`writePaths`) | Bắt buộc bằng hook | Chỉ dẫn | Chỉ dẫn; `[]` → bỏ `edit` khỏi `tools` |
| Vùng bảo vệ (`denyWritePaths`) | Bắt buộc bằng hook, ưu tiên hơn `writePaths` | Chỉ dẫn | Chỉ dẫn |
| Không ghi ra ngoài project (`outsideWritePaths`) | Bắt buộc bằng hook | Chỉ dẫn; bước workflow: sandbox `workspace-write` | Chỉ dẫn; bước workflow: Copilot CLI giới hạn đường dẫn khi không `--yolo` |
| Chặn đọc secret (`denyReadPaths`) | `permissions.deny` (Read/Grep/Glob) + hook (lệnh shell); hook bắt cả Read/Grep/Glob khi mẫu không có trong `permissions.deny` | Chỉ dẫn | Chỉ dẫn |
| Lệnh shell (Bash/PowerShell) | Hook kiểm tra theo kinh nghiệm | Chỉ dẫn | Chỉ dẫn |
| Chặn MCP server (`mcp.deny`) | Bắt buộc (`disallowedTools`) | Chỉ dẫn | Bắt buộc bằng `tools` |
| Chặn tool (`tools.deny`) | Bắt buộc (`disallowedTools`) | Shell: `features.shell_tool = false`; tool khác: chỉ dẫn | Bắt buộc bằng `tools` |
| Nhật ký tool/MCP (`audit`) | Hook PostToolUse (ghi/sửa file, shell, skill, subagent, web, MCP; không ghi Read/Grep/Glob) | Không | Không |
| Khi harness lỗi (`failClosed`, `failClosedProfiles`) | Chặn với `full-governed`, cho qua với profile khác (mặc định) | Không áp dụng | Không áp dụng |

"Chỉ dẫn" nghĩa là quy tắc nằm trong phần **Harness** của agent; agent được yêu cầu tuân thủ nhưng CLI không chặn.

### Khi nào harness có hiệu lực (Claude Code)

Hook harness nằm trong frontmatter của file agent, nên chỉ chạy khi một agent Full Speckit đang chạy và thư mục project đã được trust.

| Cách chạy | Hook (phạm vi ghi, vùng bảo vệ, shell, audit) | `permissions.deny` (đọc secret) |
|---|---|---|
| Cửa sổ chat gọi agent (`@speckit-...`, "dùng agent ...") → chạy như subagent | Có | Có |
| `claude --agent speckit-...` (agent là phiên chính) | Có, chạy cùng hook trong `settings.json` | Có |
| Cửa sổ chat, không gọi agent nào | **Không** | Có |
| `claude -p ...` hoặc `claude -p --agent ...` (script, CI) | **Không**: phiên `-p` không tính là đã trust nên Claude Code bỏ qua hook trong frontmatter, `failClosed` cũng không có tác dụng | Có |
| `.specify/harness/run_workflow.py` (hoặc `specify workflow` sau `run_workflow.py env`) | Có, hook được truyền qua `--settings` nên vẫn chạy ở `-p` | Có |
| `specify workflow run` khi chưa đặt biến của `run_workflow.py env` | **Không** | Có |

Vì vậy:

- Mở project ở chế độ tương tác một lần và chấp nhận hộp thoại trust trước khi dùng agent.
- Không tự động hóa bằng `claude -p --agent speckit-...`. Chạy workflow qua `run_workflow.py`; gọi `specify workflow` trực tiếp thì đặt biến bằng `run_workflow.py env` trước.
- Việc làm trực tiếp trong cửa sổ chat (không gọi agent) không có rào chặn ghi; giao việc cho agent khi cần harness.

Giới hạn cần biết:

- **Claude Code – lệnh shell**: hook phân tích lệnh `Bash`/`PowerShell` để tìm đích ghi (`>`, `>>`, `tee`, `cp`/`mv`/`ln`/`install`/`rsync`/`scp` kể cả `-t`, `rm`, `mkdir`, `touch`, `sed -i`, `perl -i`, `dd of=`, `curl -o`, `wget -O`, `tar -C`, `unzip -d`, `find -delete`, `git checkout/restore/rm/mv/clean`, `Set-Content`, `Out-File`, `New-Item`, `Remove-Item`, `Copy-Item`, `Move-Item`...) và tham số trỏ tới file secret. Hook theo dõi `cd`, `sh -c`/`bash -c`/`pwsh -Command`, `eval` và các lệnh bọc như `sudo`, `env`, `xargs`. Xóa hoặc di chuyển thư mục cha của vùng bảo vệ (ví dụ `rm -rf .claude`) cũng bị chặn. Với agent có phạm vi ghi, đích mà hook không xác định được (`$(...)`, backtick, biến không rõ giá trị, đầu vào của `xargs`) bị chặn; với agent khác thì cho qua. Code truyền thẳng cho trình thông dịch (`python -c`, `node -e`, `awk`) chỉ được kiểm tra xem có nhắc tới đường dẫn được bảo vệ hay không. Đây là kiểm tra heuristic, không phải sandbox: một file script do agent tự viết rồi chạy vẫn có thể lọt qua. Cần cô lập hoàn toàn thì bật sandbox/permissions của Claude Code.
- **Claude Code – workflow**: `run_workflow.py` còn thêm luật `Edit(...)` từ chối ghi vào vùng bảo vệ trong `workflow-claude-settings.json`, để chính Claude Code chặn, bên cạnh hook.
- **Cô lập bằng worktree**: worktree của một lần chạy có file riêng nhưng dùng chung `.git` với project (branch, tag, hook, config). Agent trong worktree vẫn có thể đổi ref; vì vậy `.git/**` là vùng bảo vệ.
- **Claude Code – `permissions.deny`**: policy có `agents: ["*"]` (như `secret-read-guard`) được thêm thành rule `Read(...)` trong `.claude/settings.json`. Rule này áp dụng cho mọi phiên Claude Code trong project, kể cả hội thoại chính, và Claude Code tự áp dụng cho lệnh shell đọc file và kết quả tìm kiếm. Installer chỉ quản lý các rule do nó thêm (ghi trong `effective.json`) và giữ nguyên rule của team. Tắt bằng `runtime.claudeSessionDeny: false`.
- **Codex**: custom agent kế thừa sandbox, chế độ duyệt và MCP server của phiên cha; file agent không đổi được các thiết lập này (bản trước ghi `sandbox_mode = "read-only"`, Codex bỏ qua nên đã gỡ). Việc chỉ đọc thì chạy phiên cha với `codex --sandbox read-only`. Sandbox `workspace-write` của Codex vốn giữ `.codex/` và `.agents/` ở chế độ chỉ đọc.
- **Copilot**: chỉ giới hạn được bằng danh sách `tools` (`read`, `edit`, `search`, `execute`, `agent`, `web`, `todo`, `<mcp-server>/*`). Danh sách chỉ sinh ra khi agent bị chặn tool/MCP hoặc chỉ đọc; khi có danh sách, MCP server lấy từ `.vscode/mcp.json` lúc cài, nên thêm server mới thì chạy lại installer.

## 4. Policy

Policy là một mục trong mảng `policies`, áp dụng theo thứ tự; giá trị sau ghi đè giá trị trước (danh sách deny được cộng dồn).

| Trường | Ý nghĩa |
|---|---|
| `id` | Bắt buộc, duy nhất. Override cùng `id` thay thế policy mặc định |
| `description` | Mô tả |
| `enabled` | `false` để tắt (mặc định `true`) |
| `agents` | Danh sách glob tên agent, ví dụ `["speckit-role-*"]` |
| `profiles` | Chỉ áp dụng cho các profile này |
| `integrations` | Chỉ áp dụng cho `claude`/`copilot`/`codex` |
| `tier` | Ép tier mặc định |
| `budget.maxTurns` | Giới hạn lượt mỗi lần chạy |
| `budget.maxTier` | Tier cao nhất được phép |
| `access.writePaths` | Glob được phép ghi; `null` = không giới hạn; `[]` = chỉ đọc |
| `access.denyWritePaths` | Glob không được sửa, ưu tiên hơn `writePaths` (vùng bảo vệ) |
| `access.denyReadPaths` | Glob không được đọc |
| `access.outsideWritePaths` | Ngoài project chỉ được ghi vào các glob này (đường dẫn tuyệt đối, `~/`, `$TMP/`); không khai báo = không giới hạn ngoài project, trừ agent có `writePaths` |
| `mcp.deny` | Tên MCP server không được dùng |
| `tools.deny` | Tên tool không được dùng (tên Claude Code như `WebFetch`, `Bash`, hoặc alias Copilot như `web`, `execute`) |
| `audit` | Ghi nhật ký tool/MCP |
| `instructions` | Chỉ dẫn tự do thêm vào agent; dùng cho mọi cơ chế chưa có trường riêng |

Glob theo kiểu gitignore: `**` đi qua nhiều thư mục, `*` trong một thư mục; mẫu không có `/` khớp tên file ở mọi nơi; mẫu bắt đầu bằng `/` tính từ thư mục gốc project (`/*.md` chỉ là file markdown ở gốc); `~/` là thư mục home; `$TMP/` là thư mục tạm của hệ thống. Trên Windows và macOS so khớp không phân biệt hoa thường.

### Runtime

| Khóa `runtime` | Mặc định | Ý nghĩa |
|---|---|---|
| `hookPython` | `null` | Lệnh Python thử đầu tiên cho hook, ví dụ `"python3"`, `"py -3"` hoặc đường dẫn tuyệt đối tới `python.exe` (nhanh nhất trên Windows). Chỉ nhận lệnh đơn giản (không dấu nháy, không đường dẫn có khoảng trắng) |
| `hookTimeout` | `30` | Số giây Claude Code chờ hook harness (1-600), ghi vào `timeout` của mọi hook PreToolUse/PostToolUse trong agent và `workflow-claude-settings.json`. Hook chạy dưới 1 giây; giới hạn này ngăn Python bị treo làm treo mọi lần ghi file. Quá hạn: profile failClosed chặn tool, profile khác cho qua |
| `failClosed` | `false` | `true`: khi hook không đọc được payload/cấu hình, không tìm thấy Python hoặc thoát mà không đưa ra phán quyết (bị lỗi) thì chặn tool thay vì cho qua, với mọi profile. Kèm `onFailure: block` (Claude Code v2.1.295+) để chặn cả khi hook không khởi động được. Bất kể cài đặt này, nếu `.specify/harness/effective.json` bị thiếu hoặc hỏng thì tool của agent Full Speckit luôn bị chặn; chạy lại installer để khôi phục |
| `failClosedProfiles` | `["full-governed"]` | Các profile luôn chạy failClosed. Đặt `[]` để quay về cho qua |
| `claudeSessionDeny` | `true` | Thêm rule `Read(...)` của policy áp dụng mọi agent vào `.claude/settings.json` |

### Policy mặc định

| Policy | Bật | Áp dụng | Nội dung |
|---|:-:|---|---|
| `budget-role-turns` | ● | Role agent | `maxTurns` 60 |
| `budget-flow-turns` | ● | Flow agent, orchestrator | `maxTurns` 150 |
| `lean-economy` | ● | Profile lean-delivery | `maxTier` medium |
| `cost-awareness` | ● | Flow agent | Báo cáo token và tier đã dùng |
| `secret-read-guard` | ● | Mọi agent | Không đọc `.env`, `secrets/` và `secrets.*`, khóa và keystore (`*.pem`, `*.key`, `*.p12`, `*.jks`, `id_rsa*`...), `*.tfvars`, `.npmrc`, `.pypirc`, `.netrc`, `.git-credentials`, kubeconfig, `~/.ssh/`, credential của cloud CLI (`~/.aws`, `~/.azure`, `~/.config/gcloud`, `~/.kube/config`, `~/.docker/config.json`), `~/.full-speckit/secrets/` |
| `project-boundary` | ● | Mọi agent | Không ghi ra ngoài project, trừ `$TMP/**` |
| `protect-agent-config` | ● | Mọi agent | Không sửa `.specify/harness/`, `.specify/full-speckit/`, định nghĩa agent, skill, command và hook của Claude, cấu hình Claude/Codex/MCP/VS Code, script/lệnh của extension, trạng thái Spec Kit, `.git/`, git hook (`.husky/`, `.pre-commit-config.yaml`) và `.envrc` |
| `protect-ci-pipelines` | ● | BE, FE, FS, SP | Không sửa pipeline CI (`.github/workflows/`, `.gitlab-ci.yml`, `azure-pipelines.yml`, `Jenkinsfile`, `.circleci/`); DevOps vẫn được ghi |
| `write-scope-orchestrator` | ● | Orchestrator | Chỉ ghi `.specify/memory/**`, `specs/status.json` |
| `write-scope-management` | ● | PM, PO/BA | Chỉ ghi `specs/`, `.specify/`, `docs/`, `/*.md` |
| `write-scope-architect` | ● | SA | Như trên + `poc/**` |
| `write-scope-qc` | ● | QC | Như trên + `qa/**`, `test-results/**`, `playwright-report/**` |
| `tool-usage-audit` | ● | Mọi agent | Ghi nhật ký tool/MCP (trừ Read/Grep/Glob) |
| `jira-mcp-restricted` | | Role trừ PM, SP | Chặn MCP `atlassian` (kể cả dưới tên có tiền tố như `claude_ai_atlassian` hoặc server của plugin) |
| `no-web-for-builders` | | BE, FE, FS | Chặn `WebFetch`, `WebSearch` |

`protect-agent-config` không khóa `CLAUDE.md`, `AGENTS.md`, `.github/copilot-instructions.md` và `.specify/templates/` vì extension `agent-context` của Spec Kit và `speckit-brownfield-bootstrap` cập nhật các file này. Team muốn khóa thì thêm vào `denyWritePaths` qua overrides.

## 5. Tùy biến bằng `overrides.json`

Override được gộp vào mặc định: `tiers`, `agents`, `runtime`, `workflowRuns` gộp sâu; `skillTiers`, `complexity` thay theo từng khóa; `policies` thay theo `id` hoặc thêm mới.

Đổi model, cố định model cho Copilot và Codex:

```json
{
  "tiers": {
    "high": {
      "claude": { "effort": "xhigh" },
      "copilot": { "model": "Claude Opus 4.5 (copilot)" },
      "codex": { "model": "gpt-5.5", "reasoning_effort": "high" }
    }
  }
}
```

Nâng tier mặc định của một role:

```json
{ "agents": { "speckit-role-be": { "tier": "high" } } }
```

Bật policy mẫu và thêm policy riêng của khách hàng:

```json
{
  "policies": [
    {
      "id": "jira-mcp-restricted",
      "enabled": true,
      "agents": ["speckit-role-po-ba", "speckit-role-sa", "speckit-role-be", "speckit-role-fe", "speckit-role-fs", "speckit-role-qc", "speckit-role-do"],
      "mcp": { "deny": ["atlassian"] }
    },
    {
      "id": "customer-review",
      "agents": ["speckit-role-be", "speckit-role-fe", "speckit-role-fs"],
      "instructions": "Mọi PR phải gắn reviewer của khách hàng và link test evidence."
    }
  ]
}
```

Nới phạm vi ghi cho QC để viết test tự động:

```json
{
  "policies": [
    {
      "id": "write-scope-qc",
      "agents": ["speckit-role-qc"],
      "access": { "writePaths": ["specs/**", ".specify/**", "docs/**", "/*.md", "qa/**", "tests/**", "e2e/**", "test-results/**"] }
    }
  ]
}
```

Khóa thêm file hướng dẫn agent (thay cả danh sách của policy mặc định, nên chép lại các mục cũ):

```json
{
  "policies": [
    {
      "id": "protect-agent-config",
      "agents": ["*"],
      "access": { "denyWritePaths": [".specify/harness/**", ".claude/agents/**", ".claude/skills/**", ".claude/settings.json", "CLAUDE.md", "AGENTS.md"] }
    }
  ]
}
```

Chặn khi harness lỗi và chỉ định lệnh Python cho hook:

```json
{ "runtime": { "failClosed": true, "hookPython": "python3" } }
```

Cho phép profile `full-governed` cho qua khi harness lỗi (ví dụ máy chưa có Git Bash):

```json
{ "runtime": { "failClosedProfiles": [] } }
```

Mỗi máy cũng có thể đặt biến môi trường `FULL_SPECKIT_HOOK_PYTHON` (ưu tiên cao nhất, không cần cài lại).

## 6. Workflow chạy dưới harness

Bước của `specify workflow run` không phải flow/role agent: engine của Spec Kit gọi thẳng `claude -p`, `codex exec` hoặc `copilot -p`, không có ai duyệt quyền. `.specify/harness/run_workflow.py` đưa các bước này vào cùng policy:

1. **Cách ly bằng git worktree**: mỗi run có branch `speckit/<tên>-<thời gian>` và worktree riêng ở `../<project>-worktrees/`. Checkout đang làm việc không bị đụng tới; bỏ kết quả chỉ cần xóa worktree.
2. **Policy cho agent ảo `speckit-workflow`**: mọi policy có `agents: ["*"]` (`secret-read-guard`, `protect-agent-config`, `project-boundary`, `tool-usage-audit`) áp cho bước workflow. Muốn policy riêng cho workflow, khai báo `agents: ["speckit-workflow"]`.
3. **Nạp vào CLI của agent** qua biến `SPECKIT_INTEGRATION_*_EXTRA_ARGS` mà Spec Kit hỗ trợ:

| Agent | Cách áp dụng | Mức bắt buộc |
|---|---|---|
| Claude Code | `--settings .specify/harness/workflow-claude-settings.json --setting-sources project,local`: hook harness (failClosed theo profile), `acceptEdits`, cho phép shell, deny secret và `denyCommands`; không nạp hook/plugin cấp user | Hook bắt buộc như với role agent |
| Codex | `--sandbox workspace-write`, `network_access` theo `allowNetwork` | Sandbox của Codex chặn ghi ngoài workspace ở mức hệ điều hành |
| Copilot | Tắt `--yolo` (`SPECKIT_COPILOT_ALLOW_ALL_TOOLS=0`), `--allow-tool=write`, `--allow-tool=shell`, `--deny-tool=shell(<lệnh>)`, `--allow-all-urls` khi `allowNetwork` | Copilot CLI giới hạn file trong thư mục làm việc và thư mục tạm |

Cấu hình trong khóa `workflowRuns` của `harness.json` (ghi đè qua `overrides.json`):

| Khóa | Mặc định | Ý nghĩa |
|---|---|---|
| `isolation` | `"worktree"` | `"in-place"`: chạy ngay trong checkout hiện tại |
| `worktreeDir` | `"../{project}-worktrees"` | Thư mục chứa worktree, tính từ gốc repo; `{project}` là tên thư mục repo |
| `branchPrefix` | `"speckit/"` | Tiền tố branch của mỗi run |
| `allowNetwork` | `true` | `false`: Codex không có mạng, Claude bị chặn `WebFetch`/`WebSearch`, Copilot không được duyệt URL. Lệnh như `npm install` trong bước implement sẽ lỗi |
| `denyCommands` | `git push`, `git reset --hard`, `git clean -f`, `git checkout --` | Tiền tố lệnh shell bị chặn: Claude bằng `permissions.deny`, Copilot bằng `--deny-tool`; Codex không có cơ chế tương đương |

Ví dụ dự án có dữ liệu nhạy cảm:

```json
{ "workflowRuns": { "allowNetwork": false, "denyCommands": ["git push", "git reset --hard", "git clean -f", "git checkout --", "curl", "Invoke-WebRequest"] } }
```

Giới hạn: hook với lệnh shell vẫn là kiểm tra theo kinh nghiệm, và Claude Code/Copilot không có sandbox hệ điều hành. Cần cách ly tuyệt đối (mạng, credential) thì chạy workflow trong container hoặc máy dev riêng. Cách dùng chi tiết: [WORKFLOW.md](WORKFLOW.md).

## 7. Nhật ký tool và chi phí

Nhật ký ghi các lần ghi/sửa file, lệnh shell, skill, subagent, web và MCP; Read/Grep/Glob không được ghi để tránh thêm một lần khởi động Python cho mỗi lần đọc. Mỗi dòng trong `.specify/harness/logs/tool-usage.jsonl` gồm thời gian, agent, tool, MCP server (nếu có), đường dẫn file, tên chương trình với `Bash`/`PowerShell` (không lưu tham số để tránh lộ secret), skill/subagent được gọi. Dùng để thống kê MCP/tool theo role, kết hợp `speckit-token-analyzer-report` để theo dõi chi phí.

## 8. Thêm cơ chế mới

- Cơ chế chỉ cần chỉ dẫn: thêm policy có `instructions`, áp dụng ngay cho cả ba CLI.
- Cơ chế cần thực thi native: thêm trường vào policy, xử lý trong `effective_rules`/`render` của `agents/install_agents.py` (và hook nếu cần), thêm tên trường vào `POLICY_KEYS`/`ACCESS_KEYS`/`RUNTIME_KEYS`/`WORKFLOW_RUN_KEYS` của renderer và danh sách tương ứng trong `checks/validate-bundle.ps1`, rồi cập nhật bảng ở mục 3 và 4.

Sau khi sửa harness, chạy:

```powershell
.\checks\validate-bundle.ps1
python -m unittest discover -s tests -v
```
