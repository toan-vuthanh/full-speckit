# Full Speckit Starter - Multi Agent

[English](README.md) | **Tiếng Việt**

![Full Speckit demo](docs/assets/demo.svg)

Ví dụ hoàn chỉnh một tính năng đi hết flow: [examples/room-booking](examples/room-booking/) (chạy lại bằng `bash examples/run-demo.sh`).

Bộ cài tái sử dụng cho dự án khách hàng dùng GitHub Spec Kit với **Claude Code, GitHub Copilot hoặc Codex**. Một bundle duy nhất cung cấp 5 profile và 22 extension cho greenfield, brownfield, maintenance, ticket support, Jira, QA, security và governance.

Bundle pin Spec Kit CLI `1.4.5`, pin version/tag của extension trong `extensions.lock.json` và tạo Agent Skills đúng thư mục của integration được chọn. Skill giữ nguyên namespace gốc `speckit-` của Spec Kit.

## Agent được hỗ trợ

| `-Integration` | Agent | Skills |
|---|---|---|
| `claude` | Claude Code | `.claude/skills/` |
| `copilot` | GitHub Copilot | `.github/skills/` |
| `codex` | Codex, mặc định | `.agents/skills/` |

## Namespace skill

Sau khi cài, gọi skill bằng tên gốc của Spec Kit:

| Agent | Ví dụ gọi lệnh |
|---|---|
| Claude Code | `/speckit-specify`, `/speckit-plan`, `/speckit-doctor-check` |
| GitHub Copilot | `/speckit-specify`, `/speckit-plan`, hoặc chọn skill `speckit-*` |
| Codex | `$speckit-specify`, `$speckit-plan`, `$speckit-doctor-check` |

Registry nội bộ `.specify` dùng tên `speckit.*`; Agent Skills dùng `speckit-*`.

## Profile

| Profile | Phù hợp |
|---|---|
| `lean-delivery` | PoC, thay đổi nhỏ |
| `new-project` | Dự án mới cần architecture và governance |
| `brownfield-maintenance` | Nhận code cũ, maintenance, bugfix, nâng cấp |
| `jira-support` | Công việc bắt đầu và kết thúc ở Jira |
| `full-governed` | Đầy đủ 22 extension; mặc định khuyến nghị |

## Agents

Installer cài thêm agent vào `.claude/agents/`, `.github/agents/` hoặc `.codex/agents/` theo integration:

- Mỗi profile một **flow agent** `speckit-flow-<profile>` thực hiện các bước trong flow của profile đó.
- `full-governed` có thêm **orchestrator** `speckit-flow-orchestrator`: phát hiện kiểu dự án rồi gọi flow agent hoặc role agent phù hợp.
- 9 **role agent** `speckit-role-{pm,po-ba,sa,be,fe,fs,qc,do,sp}`, mỗi role chỉ được dùng các skill theo workflow.

Agent chạy kèm **harness**: tier model/effort theo độ phức tạp (low/medium/high), giới hạn lượt, phạm vi ghi/đọc, chặn MCP/tool và nhật ký tool. Team dự án tùy biến qua `.specify/harness/overrides.json` ([chi tiết](docs/HARNESS.md)).

Bỏ qua bằng `-SkipAgents` / `--skip-agents` (cài agent cần Python 3.8+). Xem [danh mục agent và ma trận phân quyền](docs/AGENTS.md).

## Workflow có gate

Installer cài thêm bundle native của profile (`bundles/<profile>/`):

- workflow `full-speckit-delivery`: specify → plan → tasks → analyze → implement, có 4 gate duyệt bắt buộc và bước kiểm tra artifact sau mỗi bước agent;
- overlay chèn lệnh extension của profile (scope, security review, ci-guard, verify, QA, ripple, PR description);
- preset `full-speckit-governance` (trừ `lean-delivery`), cùng workflow `bugfix`/`assess` đi kèm Spec Kit CLI.

```powershell
py -3 .specify\harness\run_workflow.py run "Mô tả feature"
```

Launcher chạy mỗi run trong git worktree và branch riêng. Policy của harness được nạp vào CLI của từng agent: hook và quyền cho Claude Code, sandbox `workspace-write` cho Codex, bỏ `--yolo` cho Copilot. Bỏ qua bằng `-SkipWorkflows` / `--skip-workflows`. Chi tiết: [docs/WORKFLOW.md](docs/WORKFLOW.md).

## Truy vết, vận hành và fleet

Mỗi project có thêm `.specify/full-speckit/`:

- `trace.py`: truy vết requirement → task → test → commit, kiểm tra drift spec/code (có template CI), xuất evidence bundle cho audit.
- `ops.py intake`: biến alert/log/ticket thành bug report đã che secret, rồi chạy workflow `bugfix`.
- `ops.py retro`: retro tự động, kèm đề xuất bài học.

Bộ nhớ dự án nằm ở `.specify/memory/project-memory.md`; agent đọc trước khi làm và ghi thêm bài học khi người dùng đồng ý. Maintainer dùng `tools/fleet.py scan|upgrade` để biết project nào đang chạy bản cũ và nâng cấp hàng loạt. Chi tiết: [docs/LIFECYCLE.md](docs/LIFECYCLE.md).

## Cài một lệnh trên Windows

Bootstrap tự kiểm tra Git, uv và Spec Kit CLI; thành phần còn thiếu được cài qua WinGet. Agent CLI và việc đăng nhập không được tự động hóa.

Xem toàn bộ tham số trước khi cài đặt:

```powershell
.\bootstrap.ps1 -Help
.\install.ps1 -Help
```

Claude Code:

```powershell
.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration claude -Force
```

GitHub Copilot:

```powershell
.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration copilot -Force
```

Codex:

```powershell
.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration codex -Force
```

Với project đã có Spec Kit và muốn đổi agent, thêm `-SwitchIntegration`. Installer sẽ dừng nếu agent hiện tại khác agent được yêu cầu mà chưa có cờ này.

Kiểm tra trước mà không thay đổi máy hoặc project:

```powershell
.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration claude -Force -DryRun
```

Chỉ chuẩn bị Git, uv và Spec Kit:

```powershell
.\bootstrap.ps1 -PrerequisitesOnly
```

## Jira MCP

```powershell
$env:JIRA_PERSONAL_TOKEN = Read-Host "Jira PAT" -AsSecureString |
  ForEach-Object { $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($_); try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($p) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p) } }

.\bootstrap.ps1 `
  -TargetPath C:\working\customer-project `
  -Profile jira-support `
  -Integration claude `
  -Force `
  -ConfigureJira `
  -JiraUrl https://jira.customer.example `
  -JiraProjectKey PROJ

Remove-Item Env:JIRA_PERSONAL_TOKEN
```

Thay `claude` bằng `copilot` hoặc `codex` tùy agent. PAT nằm ngoài repository ở `~/.full-speckit/secrets/`; GitHub Copilot dùng `.vscode/mcp.json`, Claude Code và Codex dùng MCP registration của CLI. Registration có sẵn không bị ghi đè trừ khi truyền `-ReplaceMcpServer`.

## macOS

Cài offline (không cần Homebrew, PyPI hay GitHub) từ zip `full-speckit-offline-<version>-macos-all.zip`, chạy được trên Apple Silicon và Intel, macOS 11+:

```bash
bash bootstrap.sh --offline --target ~/work/customer-project --profile full-governed --integration claude --force
```

`bootstrap.sh` kiểm tra checksum payload, gỡ cờ quarantine của Gatekeeper, cài uv vào `~/.local/bin`, Python 3.12 vào `~/.local/share/full-speckit/`, Spec Kit CLI từ wheel có sẵn, rồi chạy `install.sh --offline`. Cần Git: cài Xcode Command Line Tools trước (`xcode-select --install`, hoặc file `.dmg` từ developer.apple.com nếu máy không có mạng). Xem trước bằng `--dry-run`, tham số đầy đủ bằng `bash bootstrap.sh --help`.

Máy đã có Git, uv, Spec Kit `1.4.5+` và `python3` thì gọi thẳng installer (thêm `--offline` để chỉ dùng mirror trong `vendor/`; khi offline, `doctor` và `orchestrator` bị bỏ qua vì không được phân phối lại, xem [vendor/README.md](vendor/README.md)):

```bash
bash install.sh --target ~/work/customer-project --profile full-governed --integration claude --force
```

Luôn gọi qua `bash` (chạy được với bash 3.2 mặc định của macOS), không cần `chmod`. Trên Linux chỉ cài online (không có payload offline cho Linux, installer cần truy cập github.com để lấy extension): cài Git, uv, Spec Kit, `python3` rồi dùng `install.sh`. Jira MCP (`-ConfigureJira`) chỉ có trong `bootstrap.ps1`.

Nếu cài bị dừng giữa chừng, sửa lỗi được báo rồi chạy lại đúng lệnh cũ: các bước đã xong sẽ được bỏ qua. Output được lưu ở `.specify/full-speckit/install.log`. Gỡ Full Speckit bằng `bash uninstall.sh [--project DIR]` hoặc `.\uninstall.ps1 [-ProjectPath DIR]` (`--help` liệt kê những gì bị gỡ và những gì được giữ lại).

## Kiểm tra

```powershell
.\checks\validate-bundle.ps1
.\checks\validate-install.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration claude
```

Bắt đầu với [hướng dẫn sử dụng](docs/GUIDE.md). Xem thêm [hướng dẫn multi-agent](docs/MULTI-AGENT.md), [agents theo profile và role](docs/AGENTS.md), [workflow có gate](docs/WORKFLOW.md), [truy vết và vận hành](docs/LIFECYCLE.md), [quy trình end-to-end](docs/USAGE.md), [customer adoption](docs/CUSTOMER-ADOPTION.md) và [maintainer guide](docs/MAINTAINER.md).

## Nâng cấp bundle (maintainer)

```powershell
.\upgrade-bundle.ps1                          # kiểm tra bản mới, không ghi gì
.\upgrade-bundle.ps1 -Apply                   # áp dụng bản an toàn (có sao lưu và tự khôi phục)
.\upgrade-bundle.ps1 -Only core -Apply -AllowMajor
```

Bản `major` cần `-AllowMajor`, bản `breaking` cần `-AllowBreaking`. Chi tiết trong [docs/MAINTAINER.md](docs/MAINTAINER.md).

## Bảo mật

- Không commit token, password, file `.env` hoặc thư mục secrets.
- Không đưa credential vào `CLAUDE.md`, `AGENTS.md`, Copilot instructions hoặc Agent Skills.
- Kiểm tra policy AI, MCP, license extension và data residency của từng khách hàng trước khi áp dụng.
- Báo lỗ hổng bảo mật một cách riêng tư theo [SECURITY.md](SECURITY.md), không mở issue công khai.

## Đóng góp

Issue và pull request bằng tiếng Việt hoặc tiếng Anh đều được. Xem [CONTRIBUTING.md](CONTRIBUTING.md) để biết các bước kiểm tra trước khi gửi PR.

## License

Mã nguồn của Full Speckit phát hành theo [MIT License](LICENSE). Các extension, Spec Kit CLI, uv, CPython và Python wheel đi kèm giữ license gốc của chúng: xem [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Full Speckit is released under the [MIT License](LICENSE). Bundled third-party components keep their own licenses; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). This project is not affiliated with GitHub, Anthropic or OpenAI.
