# Hướng dẫn sử dụng Full Speckit 4.0.0

[English](GUIDE.en.md) | **Tiếng Việt**

Tài liệu dành cho team delivery (PM, PO/BA, SA, developer, QC, DevOps, support) áp dụng Full Speckit trên repository dự án khách hàng. Đọc phần 1-5 để cài đặt; phần 6-8 khi làm việc hằng ngày.

## 1. Full Speckit là gì

Full Speckit là bộ cài tái sử dụng quanh [GitHub Spec Kit](https://github.com/github/spec-kit) cho quy trình Spec-Driven Development (SDD): mọi thay đổi đi từ spec → plan → tasks → code → kiểm chứng, có truy vết hai chiều với ticket và PR.

| Thành phần | Nội dung |
|---|---|
| Spec Kit CLI | Pin `1.4.5` (`prerequisites.lock.json`) |
| Extension | 22 extension pin theo Git tag (`extensions.lock.json`) |
| Profile | 5 profile chọn tập extension theo loại dự án (`profiles/`) |
| Agent | 6 flow agent + 9 role agent (`agents/`) |
| Harness | Tier model/effort, budget, phạm vi ghi/đọc, MCP/tool, nhật ký (`harness/`) |
| Workflow | `full-speckit-delivery` có gate bắt buộc, overlay theo profile, preset governance (`workflows/`, `bundles/`, `presets/`) |
| Vòng đời | Truy vết và drift, bug report từ sự cố, retro, bộ nhớ dự án, fleet (`tools/`) |
| Agent CLI | Claude Code, GitHub Copilot, Codex |

Bên trong project, bạn làm việc qua hai lớp:

- **Skill** `speckit-*`: từng bước nhỏ (ví dụ `speckit-specify`, `speckit-plan`, `speckit-qa-run`).
- **Agent**: biết thứ tự các skill và ai được làm bước nào. Flow agent chạy cả quy trình; role agent đóng vai một thành viên team; orchestrator chọn agent phù hợp.

## 2. Chuẩn bị

| Yêu cầu | Ghi chú |
|---|---|
| Windows 10/11 + PowerShell 5.1+ | `bootstrap.ps1` tự cài Git, uv, Spec Kit qua WinGet nếu thiếu |
| macOS 11+ | `bash bootstrap.sh --offline` cài uv, Python, Spec Kit từ bundle offline; chỉ cần Xcode Command Line Tools (Git) |
| Linux | Tự cài Git, uv, Spec Kit `1.4.5+`, `python3` trước rồi dùng `install.sh` |
| Python 3.8+ | Cần để cài agent/harness và chạy hook Claude Code; Windows dùng `py -3`/`python` hoặc tự rơi về `uv run` |
| Agent CLI | Claude Code, Copilot (VS Code/CLI) hoặc Codex, đã đăng nhập. Bootstrap không cài và không đăng nhập hộ |
| Jira (tùy chọn) | URL Jira, project key, Personal Access Token; `uvx` để chạy `mcp-atlassian` |
| Mạng | Truy cập GitHub để tải extension theo tag |

Trước khi áp dụng cho khách hàng, xác nhận policy AI, MCP, license extension và data residency ([CUSTOMER-ADOPTION.md](CUSTOMER-ADOPTION.md)).

## 3. Chọn profile

| Tình huống | Profile | Agent điểm vào |
|---|---|---|
| PoC, spike, thay đổi nhỏ, team rất nhỏ | `lean-delivery` | `speckit-flow-lean-delivery` |
| Dự án mới, không dùng Jira | `new-project` | `speckit-flow-new-project` |
| Nhận code cũ, maintenance, bugfix, nâng cấp, không dùng Jira | `brownfield-maintenance` | `speckit-flow-brownfield-maintenance` |
| Công việc bắt đầu và kết thúc ở Jira | `jira-support` | `speckit-flow-jira-support` |
| Chưa chắc, nhiều loại việc, cần governance đầy đủ | `full-governed` (khuyến nghị) | `speckit-flow-orchestrator` |

Extension theo profile:

| Extension | lean | new-project | brownfield | jira-support | full |
|---|:-:|:-:|:-:|:-:|:-:|
| doctor, discovery, tinyspec, verify, qa, pr-bridge, bug | ● | ● | ● | ● | ● |
| security-review, ci-guard, token-analyzer, roadmap, scope, orchestrator, refine | | ● | ● | ● | ● |
| arch, assess | | ● | ● | | ● |
| github-issues, github | | ● | | | ● |
| brownfield, bugfix, ripple | | | ● | ● | ● |
| jira | | | | ● | ● |

Hệ thống regulated hoặc internet-facing: không dùng `lean-delivery` vì profile này không có security-review và ci-guard.

## 4. Cài đặt

Chạy từ thư mục bundle. Xem toàn bộ tham số bằng `.\bootstrap.ps1 -Help` hoặc `.\install.ps1 -Help`.

### 4.1 Windows

```powershell
# Xem trước, không thay đổi máy hay project
.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration claude -Force -DryRun

# Cài thật
.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration claude -Force
```

Thay `claude` bằng `copilot` hoặc `codex`. `-Force` cần khi thư mục project đã có nội dung.

Bootstrap thực hiện: kiểm tra/cài Git, uv, Spec Kit → `specify init` → cài extension của profile → cài agent → validate.

### 4.2 macOS/Linux

```bash
bash install.sh --target /work/customer-project --profile full-governed --integration claude --force
```

Gọi qua `bash` nên không cần `chmod`, kể cả khi giải nén bundle zip (zip tạo trên Windows không giữ quyền thực thi).

### 4.3 Kết nối Jira

```powershell
$env:JIRA_PERSONAL_TOKEN = Read-Host "Jira PAT" -AsSecureString |
  ForEach-Object { $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($_); try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($p) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p) } }

.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile jira-support -Integration claude -Force `
  -ConfigureJira -JiraUrl https://jira.customer.example -JiraProjectKey PROJ

Remove-Item Env:JIRA_PERSONAL_TOKEN
```

PAT được lưu ngoài repository tại `~/.full-speckit/secrets/jira-<project>.env`. Claude Code và Codex đăng ký MCP qua CLI; Copilot ghi vào `.vscode/mcp.json`. Registration có sẵn chỉ bị thay khi thêm `-ReplaceMcpServer`.

### 4.4 Tham số thường dùng

| Tham số | Tác dụng |
|---|---|
| `-DryRun` | In kế hoạch, không thay đổi gì |
| `-SkipInit` | Bỏ qua `specify init` (project đã có `.specify/`) |
| `-ReinstallExtensions` | Cài lại extension dù đã có đúng version |
| `-SwitchIntegration` | Đổi agent CLI cho project đã cài |
| `-SkipAgents` / `--skip-agents` | Không cài flow/role agent |
| `-SkipWorkflows` / `--skip-workflows` | Không cài bundle của profile (preset governance, workflow, overlay) |
| `-PrerequisitesOnly` | Chỉ chuẩn bị Git, uv, Spec Kit |

## 5. Kiểm tra sau khi cài

```powershell
.\checks\validate-install.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration claude
```

Sau đó, trong project, chạy skill `speckit-doctor-check` (Claude/Copilot: `/speckit-doctor-check`; Codex: `$speckit-doctor-check`).

Project sau khi cài:

```text
customer-project/
  .specify/
    extensions/              # 22 extension (không sửa tay)
    presets/                 # preset governance (trừ lean-delivery)
    workflows/               # full-speckit-delivery, bugfix, assess + overlay của profile
    memory/constitution.md   # nguyên tắc dự án - cần điền
    integration.json
  .claude/skills/  | .github/skills/  | .agents/skills/    # skill speckit-*
  .claude/agents/  | .github/agents/  | .codex/agents/     # flow + role agent
  specs/                     # sinh ra khi bắt đầu viết spec
```

## 6. Làm việc với agent

### 6.1 Khởi động

| Agent CLI | Cách bắt đầu |
|---|---|
| Claude Code | `claude --agent speckit-flow-orchestrator` (full-governed) hoặc `claude --agent speckit-flow-<profile>` |
| GitHub Copilot | Mở Copilot Chat, chọn agent `speckit-flow-...` trong agent picker |
| Codex | Trust project, mở `codex`, yêu cầu "spawn agent speckit-flow-orchestrator ..." |

Với Claude Code, luôn chạy orchestrator/flow agent ở main thread bằng `--agent`: Claude Code không cho subagent gọi tiếp subagent, nên chỉ agent ở main thread mới giao việc được cho role agent.

Lần đầu mở project bằng Claude Code, chấp nhận hộp thoại trust thư mục: chưa trust thì Claude Code bỏ qua hook harness của agent (phạm vi ghi, vùng bảo vệ, audit). Không chạy agent bằng `claude -p --agent ...`, vì phiên `-p` không tính là đã trust ([HARNESS.md](HARNESS.md#khi-nào-harness-có-hiệu-lực-claude-code)).

### 6.2 Ba loại agent

| Loại | Agent | Dùng khi |
|---|---|---|
| Orchestrator | `speckit-flow-orchestrator` | Không chắc nên chạy quy trình nào; nhiều loại việc cùng lúc |
| Flow | `speckit-flow-<profile>` | Biết rõ loại việc, muốn chạy trọn quy trình |
| Role | `speckit-role-pm`, `-po-ba`, `-sa`, `-be`, `-fe`, `-fs`, `-qc`, `-do`, `-sp` | Chỉ cần một vai làm một việc |

Mỗi role chỉ được dùng một tập skill. Yêu cầu ngoài quyền sẽ bị từ chối kèm gợi ý role phụ trách. Ma trận đầy đủ: [AGENTS.md](AGENTS.md).

### 6.3 Cổng phê duyệt

Agent luôn dừng và hỏi bạn trước khi:

- chốt spec, acceptance criteria, scope hoặc estimate gửi khách;
- tạo/sửa issue, chuyển trạng thái hoặc comment trên Jira/GitHub;
- push, mở PR, deploy, migration trên dữ liệu thật;
- chấp nhận ngoại lệ cho finding security chặn merge.

Trả lời rõ "duyệt", "sửa ...", hoặc "dừng". Agent không tự vượt gate.

### 6.4 Harness: model, effort, quyền và chi phí

Mỗi agent có tier mặc định (`low`/`medium`/`high` → model và effort) và tự nâng/hạ tier theo độ phức tạp của từng bước: kiến trúc, plan, bảo mật, brownfield, lỗi khó dùng `high`; báo cáo, đồng bộ, PR description dùng `low`. Harness cũng giới hạn số lượt, phạm vi ghi file (PM/PO/BA/SA/QC không sửa code sản phẩm), chặn đọc file secret và ghi nhật ký tool/MCP.

Khi agent báo "Harness: ... không được ghi ...", đó là quy tắc chủ ý: giao bước đó cho role phụ trách, hoặc nới policy trong `.specify/harness/overrides.json` rồi chạy lại `agents/install-agents.ps1`. Chi tiết và ví dụ: [HARNESS.md](HARNESS.md).

### 6.5 Ví dụ yêu cầu

| Mục tiêu | Gửi cho | Ví dụ |
|---|---|---|
| Không chắc bắt đầu từ đâu | Orchestrator | "Khách muốn thêm thanh toán QR vào app. Bắt đầu thế nào?" |
| Xử lý ticket | Orchestrator hoặc `speckit-flow-jira-support` | "Xử lý PROJ-1234" |
| Nhận code cũ | `speckit-flow-brownfield-maintenance` | "Onboard repository này, lấy baseline và tái dựng kiến trúc" |
| Viết spec | `speckit-role-po-ba` | "Viết spec cho tính năng đặt lịch khám từ biên bản họp sau: ..." |
| Review kiến trúc/plan | `speckit-role-sa` | "Review plan của specs/004-booking, tập trung bảo mật" |
| Implement | `speckit-role-be` / `-fe` / `-fs` | "Implement các task backend còn lại của specs/004-booking" |
| Kiểm thử | `speckit-role-qc` | "Chạy verify và QA cho specs/004-booking, lưu evidence" |
| Trạng thái dự án | `speckit-role-pm` | "Báo cáo trạng thái mọi feature và xung đột file" |

### 6.6 Chạy bằng workflow có gate

Với feature theo chuẩn, có thể để engine của Spec Kit chạy chuỗi specify → plan → tasks → analyze → implement → verify/QA thay vì agent điều phối. Gate là bước của engine nên không thể bỏ qua; mỗi bước agent có kiểm tra artifact đi kèm.

```powershell
# Lần đầu: commit .specify/ và thư mục agent/skill, vì worktree chỉ chứa file đã commit
py -3 .specify\harness\run_workflow.py run "Mô tả feature"
py -3 .specify\harness\run_workflow.py resume <run_id> --approve review-spec
```

Launcher tạo worktree và branch riêng cho mỗi run, rồi áp harness cho các bước workflow. Với Claude Code là hook và quyền đã duyệt trước; Codex chạy sandbox `workspace-write`; Copilot bỏ `--yolo`. Agent không được ghi ra ngoài project hay `git push`. Duyệt artifact trong worktree, sau đó tự mở PR từ branch đó. Chi tiết gate, resume, chính sách và tùy biến: [WORKFLOW.md](WORKFLOW.md).

### 6.7 Truy vết, sự cố và retro

```powershell
python .specify/full-speckit/trace.py check --feature 001                 # requirement thiếu task/test, drift
python .specify/full-speckit/trace.py evidence 001-login                  # bằng chứng cho nghiệm thu/audit
python .specify/full-speckit/ops.py intake .\alert.log --title "Lỗi 500 khi đăng nhập" --source alert
python .specify/full-speckit/ops.py retro 001 --save-lessons
```

Ghi ID requirement trong task (`(FR-001)`), test (`001:FR-001`) và commit (`001 T012: ...`) để công cụ nối được các mắt xích. Bài học và quy ước của dự án nằm ở `.specify/memory/project-memory.md`; agent đọc file này trước khi làm. Chi tiết và template CI: [LIFECYCLE.md](LIFECYCLE.md).

## 7. Kịch bản thường gặp

Mỗi kịch bản liệt kê skill chính; agent tương ứng tự chạy đúng thứ tự và gate. Chi tiết từng bước: [USAGE.md](USAGE.md).

### 7.1 Dự án mới

Agent: `speckit-flow-new-project` hoặc `speckit-flow-full-governed`.

1. **Nền tảng (một lần)**: `doctor-check` → `constitution` → `security-review-init` → `roadmap-write` → discovery khi cần → `arch-full-generate` → `ci-guard-gate`.
2. **Mỗi feature**: `specify` → `clarify` (chốt acceptance criteria) → `scope-estimate` (chốt scope) → `plan` + `security-review-plan` → `tasks` + `security-review-tasks` → tạo issue → `analyze` + `ci-guard-check` → `implement` → `verify-run`, `qa-run`, `security-review-branch` → `pr-bridge-generate`.
3. **Close-out**: `roadmap-debrief`, `ci-guard-drift`, `orchestrator-sync`, `token-analyzer-report`.

### 7.2 Nhận dự án cũ

Agent: `speckit-flow-brownfield-maintenance`.

1. Checkout đúng branch bàn giao, chạy build/test hiện có, ghi baseline.
2. `brownfield-scan` → `discovery-codebase` → `arch-full-reverse` → `brownfield-bootstrap` → `brownfield-validate` → review constitution.
3. Không viết lại toàn bộ tài liệu: mỗi module chỉ được reverse-spec (`brownfield-migrate`) khi có việc chạm tới.

### 7.3 Bug

`bugfix-report` → `discovery-codebase-api-imp` (khoanh vùng file:line) → `bugfix-patch` → implement + test tái hiện → `bugfix-verify` → `verify-run` → `ripple-scan` → `qa-run` → `security-review-branch` → PR.

### 7.4 Ticket Jira

Agent: `speckit-flow-jira-support`.

Đọc ticket qua MCP → `tinyspec-classify` → branch chứa Jira key → (duyệt) In Progress → xử lý theo loại (câu hỏi / bug / thay đổi nhỏ / feature) → verify, QA, ripple, security → PR → `jira-sync-status` → (duyệt) comment gồm tóm tắt, phạm vi, test evidence, PR link, giới hạn, deployment note → chỉ đóng khi acceptance criteria đạt và deploy đúng workflow khách.

### 7.5 Thay đổi nhỏ hoặc PoC

`tinyspec-classify` → `tinyspec-tinyspec` (duyệt) → `tinyspec-implement` → `verify-run` → `qa-run` → `pr-bridge-generate`. Nếu classify trả về full SDD, agent chuyển sang luồng spec đầy đủ.

### 7.6 Change request giữa chừng

`refine-update` (PO/BA) → `refine-diff` → `scope-creep` (PM, xác nhận với khách) → `refine-propagate` (SA) → `refine-status` → chạy lại `analyze` trước khi implement tiếp.

### 7.7 Nhiều feature song song

`orchestrator-status` (dashboard) → `orchestrator-next` (ưu tiên task) → `orchestrator-conflicts` trước khi cho nhiều người/agent implement cùng lúc. Feature đụng cùng file phải làm tuần tự.

### 7.8 Tổ chức thư mục spec

Mỗi outcome có thể release độc lập là một thư mục trong `specs/`; roadmap giữ quan hệ giữa chúng:

```text
.specify/memory/roadmap.md
specs/
  001-destination-platform/   # capability lớn
  002-attraction-detail/      # vertical slice
  003-theme-refresh/          # change độc lập
```

## 8. Quality gate trước merge

- Requirement và acceptance criteria trace tới task và test.
- `analyze` không còn finding nghiêm trọng.
- `verify-run` và test suite đạt.
- QA evidence được lưu theo quy định dự án.
- Finding security chặn merge đã xử lý hoặc có phê duyệt ngoại lệ.
- Jira/GitHub Issue, spec, code và PR liên kết hai chiều.
- `ci-guard-drift` không báo drift chưa giải thích.

## 9. Cập nhật và tùy biến

| Việc | Cách làm |
|---|---|
| Cập nhật bundle cho project | Chạy lại bootstrap/install với cùng profile và integration (thêm `-SkipInit`) |
| Chỉ cập nhật agent | `.\agents\install-agents.ps1 -TargetPath <project> -Profile <profile> -Integration <agent>` hoặc `python3 agents/install_agents.py --target ... --profile ... --integration ...` |
| Đổi agent CLI | Thêm `-SwitchIntegration`; xem [MULTI-AGENT.md](MULTI-AGENT.md) |
| Đổi model/effort, quyền, policy | Sửa `.specify/harness/overrides.json`, chạy lại `agents/install-agents.ps1`; xem [HARNESS.md](HARNESS.md) |
| Tùy biến một agent | Sao chép file agent sang tên mới rồi sửa. File có dòng `Managed by Full Speckit` bị ghi đè khi cài lại; file không có dòng này được giữ nguyên |
| Đổi profile/extension cho tổ chức | Fork bundle, sửa `profiles/` và `agents/profiles/`, chạy `.\checks\validate-bundle.ps1`; quy trình phát hành: [MAINTAINER.md](MAINTAINER.md) |

Đổi profile hoặc integration không tự xóa agent cũ; xóa tay nếu không dùng nữa.

## 10. Xử lý sự cố

| Triệu chứng | Nguyên nhân / cách xử lý |
|---|---|
| `Target is not empty` | Thêm `-Force` khi cài vào project đã có code |
| `Target uses integration 'x', but 'y' was requested` | Thêm `-SwitchIntegration` nếu thật sự muốn đổi agent CLI |
| Extension báo thiếu command file | Installer tự cài lại; nếu vẫn lỗi, chạy với `-ReinstallExtensions` |
| `Agent '...' exists without the Full Speckit marker` | Project có file agent trùng tên do người dùng tạo; đổi tên file đó hoặc xóa để nhận bản của bundle |
| Agent báo `SKIPPED - skill chưa cài` | Profile hiện tại không có extension đó; dùng profile lớn hơn hoặc bỏ bước |
| Claude: flow agent không giao việc cho role agent | Agent đang chạy như subagent; khởi động bằng `claude --agent <tên>` |
| Claude: agent ghi được vào vùng bảo vệ, `tool-usage.jsonl` không có dòng mới | Project chưa được trust hoặc đang chạy `claude -p`; mở tương tác và chấp nhận hộp thoại trust |
| Claude: agent chạy chậm trên Windows | Mỗi lần hook chạy khởi động Python (~0,3 giây); đặt `runtime.hookPython` là đường dẫn tuyệt đối tới `python.exe` rồi chạy lại installer |
| Claude: mỗi lần Write/Edit treo rất lâu (vài phút đến vài giờ) | Hook PreToolUse của một plugin Claude Code bị treo (ví dụ `impact-analysis` lặp vô hạn trên Windows khi project không có `.git`/`package.json`). Chạy `python .specify/full-speckit/env_check.py --probe` để tìm plugin. Sửa bằng `git init` trong project, hoặc tắt plugin đó cho project: `"enabledPlugins": {"<plugin>@<marketplace>": false}` trong `.claude/settings.json` |
| `WARN [pyyaml]` hoặc `resolve-template` báo thiếu PyYAML | Cài cho đúng Python mà Spec Kit dùng (`python3` → `python` → `py -3`): lệnh in trong cảnh báo, ví dụ `python3 -m pip install pyyaml`; hoặc đặt `SPECKIT_PYTHON_EXECUTABLE` tới `python.exe` đã có PyYAML |
| `Validation failed: project is not a git repository` | Chạy `git init` trong project (installer tự làm khi có git) |
| Codex không thấy agent | Trust project; yêu cầu rõ "spawn agent <tên>" |
| Jira MCP không hoạt động | Kiểm tra `uvx`, file `~/.full-speckit/secrets/jira-<project>.env`, chạy lại với `-ConfigureJira -ReplaceMcpServer` |
| Lỗi cấu trúc project | Chạy `speckit-doctor-check` và làm theo khuyến nghị |
| `Python 3.8+ is required to install agents` | Cài Python hoặc uv; hoặc chạy với `-SkipAgents` |
| `Harness: agent ... không được ghi/đọc ...` | Quy tắc harness; giao cho role phụ trách hoặc nới policy trong `overrides.json` |
| `Harness: agent ... không được ghi ra ngoài project` | Policy `project-boundary`: chỉ ghi trong project hoặc thư mục tạm. Nới bằng `outsideWritePaths` trong `overrides.json` |
| Mọi tool bị chặn với lỗi harness (profile `full-governed`) | Hook không khởi động được (thiếu Git Bash/Python) trong khi profile này chạy failClosed; cài bổ sung, hoặc đặt `runtime.failClosedProfiles: []` |
| `Harness error: ...` khi cài agent | `overrides.json` sai: tier/khóa policy không hợp lệ hoặc JSON hỏng |
| Workflow dừng ở `check-spec`/`check-plan`... | Agent không tạo được artifact (thường do thiếu quyền ở chế độ không tương tác); xem [WORKFLOW.md](WORKFLOW.md#xử-lý-sự-cố) |
| `Validation failed: preset/workflow/overlay ...` | Bundle của profile chưa cài đủ; chạy lại installer (không dùng `-SkipWorkflows`) |

## 11. Bảo mật

- Không commit token, password, `.env`, thư mục secrets hoặc cấu hình người dùng của agent (`.claude.json`...).
- Không đưa credential vào `CLAUDE.md`, `AGENTS.md`, Copilot instructions, skill hoặc agent.
- Chỉ bật hook tự động cho toàn team sau khi pilot một feature nhỏ và review cùng khách hàng.

## 12. Tài liệu liên quan

| Tài liệu | Nội dung |
|---|---|
| [README.md](../README.md) | Tổng quan và lệnh cài nhanh |
| [USAGE.md](USAGE.md) | Workflow end-to-end chi tiết từng bước |
| [AGENTS.md](AGENTS.md) | Danh mục agent, luật định tuyến, ma trận quyền role × skill |
| [HARNESS.md](HARNESS.md) | Tier model/effort, policy chi phí, ghi/đọc, MCP/tool, override |
| [WORKFLOW.md](WORKFLOW.md) | Workflow `full-speckit-delivery`: bước, gate, quyền agent, resume, overlay |
| [MULTI-AGENT.md](MULTI-AGENT.md) | Claude Code, Copilot, Codex và đổi integration |
| [CUSTOMER-ADOPTION.md](CUSTOMER-ADOPTION.md) | Checklist onboarding dự án khách hàng |
| [MAINTAINER.md](MAINTAINER.md) | Nâng cấp extension, phát hành bundle |
## Cài đặt offline (không có Internet)

1. Nhận file `full-speckit-offline-<version>-win_amd64.zip` từ maintainer và giải nén.
2. Chạy:
   ```powershell
   .\bootstrap.ps1 -Offline -TargetPath C:\du-an -Profile full-governed -Integration claude
   ```
   Bootstrap dùng uv, Python 3.12 và wheel `specify-cli` có sẵn trong `vendor/offline`, không gọi WinGet, PyPI hay GitHub.
   Python được chép vào `%LOCALAPPDATA%\FullSpeckit`, nên có thể xoá thư mục giải nén sau khi cài.
3. Nếu máy đã có `specify` thì chỉ cần chạy `.\install.ps1 -Offline ...` (hoặc `bash install.sh --offline` trên Linux/macOS, dùng mirror extension).

### macOS

1. Nhận file `full-speckit-offline-<version>-macos-all.zip` (Apple Silicon + Intel) và giải nén.
2. Cài Xcode Command Line Tools nếu chưa có (cần cho Git): `xcode-select --install`, hoặc khi không có mạng thì cài file `.dmg` "Command Line Tools for Xcode" tải sẵn từ developer.apple.com.
3. Chạy:
   ```bash
   bash bootstrap.sh --offline --target ~/du-an --profile full-governed --integration claude --force
   ```
   Bootstrap kiểm tra `SHA256SUMS.txt`, gỡ cờ quarantine của Gatekeeper, cài uv vào `~/.local/bin`, Python 3.12 vào `~/.local/share/full-speckit/` và Spec Kit CLI từ wheel trong `vendor/offline-macos`. Nếu `python3` của máy không có PyYAML, bootstrap đặt `SPECKIT_PYTHON_EXECUTABLE` trỏ về Python đi kèm; nếu máy không có `python3` dùng được, bootstrap tạo `~/.local/bin/python3`. Các dòng `export` được ghi thêm vào `~/.zshrc` (hoặc `~/.bash_profile`); mở terminal mới sau khi cài.
4. Có thể xoá thư mục giải nén sau khi cài.

Không hoạt động khi offline: Jira MCP (`-ConfigureJira`) và bản thân các AI agent, vì đều cần mạng lúc chạy. Extension `doctor` và `orchestrator` không có trong bundle offline (upstream không có license để phân phối lại); cài offline sẽ bỏ qua chúng kèm cảnh báo, chạy lại installer khi có mạng để bổ sung.
