# Sử dụng Claude Code, GitHub Copilot và Codex

Bundle hỗ trợ ba integration chính thức của Spec Kit `1.4.5`. Chọn một integration khi cài; extension được đăng ký thành Agent Skills trong thư mục riêng của agent.

| Giá trị `-Integration` | Agent | Thư mục skills | Cách gọi |
|---|---|---|---|
| `claude` | Claude Code | `.claude/skills/speckit-*` | `/speckit-...` |
| `copilot` | GitHub Copilot | `.github/skills/speckit-*` | `/speckit-...` hoặc chọn skill trong Copilot Chat |
| `codex` | Codex | `.agents/skills/speckit-*` | `$speckit-...` |

## Quy tắc namespace

Tên command trong extension registry là `speckit.*`; Spec Kit sinh Agent Skills tương ứng với tên `speckit-*` (dấu `.` đổi thành `-`, ví dụ `speckit.doctor.check` → `speckit-doctor-check`). Installer giữ nguyên tên skill gốc của Spec Kit, không đổi namespace. Không đổi tay file trong `.specify/extensions`.

## Cài mới

```powershell
.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration claude -Force
.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration copilot -Force
.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration codex -Force
```

Claude Code và Codex là CLI agent. Bootstrap chỉ cảnh báo nếu CLI chưa có để vẫn có thể chuẩn bị repository; nó không tự cài hoặc đăng nhập agent. Copilot có thể chạy trong VS Code hoặc Copilot CLI.

## Đổi agent cho dự án đã có

Không chạy lại `specify init`. Dùng integration manager của Spec Kit:

Có thể để installer thực hiện chuyển đổi có kiểm soát:

```powershell
.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration claude -SwitchIntegration -Force
```

Hoặc gọi integration manager trực tiếp:

```powershell
cd C:\working\customer-project

specify integration switch claude --script ps --force
specify integration switch copilot --script ps --force --integration-options="--skills"
specify integration switch codex --script ps --force --integration-options="--skills"
```

Sau khi đổi, kiểm tra:

```powershell
specify integration status
.\path\to\starter\checks\validate-install.ps1 -TargetPath . -Profile full-governed -Integration claude
```

Chỉ một integration là mặc định tại một thời điểm. Spec Kit có thể quản lý nhiều integration trong cùng repository, nhưng nên dùng `switch` khi cần thay agent mặc định để shared templates và cách gọi command luôn đồng bộ.

## Jira MCP

`-ConfigureJira` xử lý theo agent đã chọn:

- Claude Code: đăng ký local MCP bằng `claude mcp add` trong project.
- GitHub Copilot/VS Code: merge server vào `.vscode/mcp.json`.
- Codex: đăng ký bằng `codex mcp add`.

Jira PAT được lưu ngoài repository tại `~/.full-speckit/secrets/jira-<project>.env`. Cấu hình Copilot dùng `${userHome}` để mỗi thành viên có file secret riêng. Dùng `-ReplaceMcpServer` nếu chủ động muốn thay registration có cùng tên.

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

Không commit file `.env`, PAT, `.claude.json` hay cấu hình người dùng của agent.
