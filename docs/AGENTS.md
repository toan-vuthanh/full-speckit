# Agents theo profile và role

Bundle cài thêm hai nhóm agent vào project, render theo integration đã chọn:

| `-Integration` | Thư mục | Định dạng |
|---|---|---|
| `claude` | `.claude/agents/<tên>.md` | Markdown + frontmatter subagent của Claude Code |
| `copilot` | `.github/agents/<tên>.agent.md` | Custom agent của GitHub Copilot |
| `codex` | `.codex/agents/<tên>.toml` | Custom agent của Codex (`name`, `description`, `developer_instructions`) |

Nguồn duy nhất nằm trong bundle: `agents/definitions/*.md` (nội dung agent), `agents/shared/*.md` (quy tắc chung và runtime theo agent CLI, được nối vào cuối mỗi agent), `agents/profiles/<profile>.txt` (agent nào cài với profile nào). Trong định nghĩa, `{{INVOKE}}` được thay bằng `/` (Claude, Copilot) hoặc `$` (Codex), `{{SKILLS_DIR}}` bằng thư mục skills của integration.

## Flow agent - mỗi profile một agent

| Agent | Profile | Vai trò |
|---|---|---|
| `speckit-flow-lean-delivery` | lean-delivery | PoC, thay đổi nhỏ: classify → tinyspec hoặc specify/plan/tasks → implement → verify → QA → PR |
| `speckit-flow-new-project` | new-project | Greenfield: nền tảng, discovery, 4+1, spec → close-out, GitHub Issues |
| `speckit-flow-brownfield-maintenance` | brownfield-maintenance | Onboarding code cũ, bug, thay đổi nhỏ, feature trên module cũ, nâng cấp/theme |
| `speckit-flow-jira-support` | jira-support | Ticket Jira từ tiếp nhận, phân loại, xử lý tới comment và đóng ticket |
| `speckit-flow-full-governed` | full-governed | Governance đầy đủ 22 extension cho một feature, kèm quality gate trước merge |
| `speckit-flow-orchestrator` | full-governed | Phát hiện kiểu dự án/yêu cầu và định tuyến sang flow agent hoặc role agent |

Mỗi bước trong flow ghi rõ skill, role phụ trách và gate cần người dùng duyệt. `validate-bundle.ps1` đảm bảo flow agent chỉ gọi skill thuộc extension có trong profile của nó.

### Cài theo profile

| Profile | Agent được cài |
|---|---|
| lean-delivery, new-project, brownfield-maintenance, jira-support | Flow agent của profile + 9 role agent |
| full-governed | Orchestrator + cả 5 flow agent + 9 role agent |

### Luật định tuyến của orchestrator

Mỗi phiên, orchestrator chạy `.specify/full-speckit/env_check.py --probe` trước khi định tuyến. Nếu thiếu git repository, hoặc có hook Write/Edit của plugin có thể treo, nó dừng lại và báo người dùng.

Yêu cầu nhỏ, rõ ràng (vài file, trang tĩnh/demo, PoC, không Jira, không đổi contract, không migration) đi **đường tắt**: giao thẳng cho `speckit-flow-lean-delivery`, không ghi log điều phối. Các yêu cầu còn lại áp dụng bảng dưới theo thứ tự, dừng ở luật khớp đầu tiên; tín hiệu mâu thuẫn thì hỏi người dùng.

| # | Điều kiện | Định tuyến |
|---|---|---|
| 1 | Yêu cầu chỉ thuộc một role | Role agent tương ứng |
| 2 | Hỏi trạng thái/ưu tiên/xung đột nhiều feature | Orchestrator tự chạy `speckit-orchestrator-*` |
| 3 | Có Jira key hoặc nói về ticket Jira | `speckit-flow-jira-support` |
| 4 | Có code nghiệp vụ, chưa có constitution/`specs/` | `speckit-flow-brownfield-maintenance` (onboarding) |
| 5 | Có code; bug, nâng cấp, migration, theme | `speckit-flow-brownfield-maintenance` |
| 6 | PoC/spike hoặc classify ra tinyspec | `speckit-flow-lean-delivery` |
| 7 | Feature mới, Jira đã cấu hình | `speckit-flow-full-governed` |
| 8 | Feature mới, không Jira | `speckit-flow-new-project` |

Quyết định định tuyến được ghi vào `.specify/memory/routing-log.md` một lần khi kết thúc (trừ việc đi đường tắt). Orchestrator chạy tier `medium` vì chỉ định tuyến; flow agent nó gọi vẫn giữ tier riêng.

### Chế độ tự hành

Giao nhiệm vụ trọn gói cho orchestrator ("hoàn thành feature 002 tới PR draft") kèm ủy quyền trong câu lệnh hoặc `.specify/memory/autonomy.md`. Orchestrator lập kế hoạch theo chặng, tự quyết ở các gate được ủy quyền, ghi mọi quyết định vào `.specify/memory/autonomy-log.md`, đánh dấu giả định `[ASSUMPTION]` trong spec, giữ đủ bước verify/QA/security và nộp báo cáo nghiệm thu.

Không bao giờ tự duyệt: merge vào nhánh chính, deploy, migration/thao tác dữ liệu thật, gửi scope/estimate cho khách, ngoại lệ security chặn merge, sửa constitution, xóa dữ liệu/file ngoài phạm vi. Hướng dẫn từng bước: chương 12 của `docs/Huong-dan-nguoi-moi-Full-Speckit.docx`.

## Role agent

| Agent | Role |
|---|---|
| `speckit-role-pm` | PM - Project Manager |
| `speckit-role-po-ba` | PO/BA - Product Owner / Business Analyst |
| `speckit-role-sa` | SA - Solution Architect |
| `speckit-role-be` | BE - Backend Developer |
| `speckit-role-fe` | FE - Frontend Developer |
| `speckit-role-fs` | FS - Full-Stack Developer |
| `speckit-role-qc` | QC - Tester |
| `speckit-role-do` | DO - DevOps |
| `speckit-role-sp` | SP - Ticket Support |

BE, FE, FS dùng chung bộ skill, khác nhau ở phạm vi task (nhãn layer trong `tasks.md`) và checklist kỹ thuật. DO chỉ được `implement` task hạ tầng/CI/IaC.

### Ma trận skill được phép

Ký hiệu: ● được phép. Skill của extension không có trong profile đang cài sẽ được agent báo `SKIPPED`.

| Skill | PM | PO/BA | SA | BE/FE/FS | QC | DO | SP |
|---|:-:|:-:|:-:|:-:|:-:|:-:|:-:|
| doctor-check | ● | | | | | ● | |
| constitution | ● | | ● | | | | |
| roadmap-write, roadmap-sync, roadmap-debrief | ● | | | | | | |
| roadmap-brief | | ● | ● | ● | | | |
| scope-estimate | ● | | ● | | | | |
| scope-budget | ● | | | | | | |
| scope-compare, scope-creep | ● | ● | | | | | |
| orchestrator-status, -conflicts, -sync | ● | | | | | | |
| orchestrator-next | ● | | | ● | | | |
| specify, clarify | | ● | | | | | |
| checklist | | ● | | | ● | | |
| refine-update | | ● | | | | | |
| refine-diff | | ● | ● | | | | |
| refine-propagate | | | ● | | | | |
| refine-status | ● | ● | | | | | ● |
| discovery-feasibility | | ● | ● | | | | |
| discovery-techselect, -poc | | | ● | | | | |
| discovery-decision | | | ● | | | ● | |
| discovery-codebase | | | ● | | | | ● |
| discovery-codebase-api-imp | | | ● | ● | | | ● |
| arch-scenario-generate/-reverse | | ● | ● | | | | |
| arch-physical-generate/-reverse | | | ● | | | ● | |
| arch-* còn lại (logical, process, development, full) | | | ● | | | | |
| brownfield-scan, -bootstrap, -validate, -migrate | | | ● | | | | |
| plan, tasks | | | ● | | | | |
| analyze | | | ● | | ● | | |
| implement | | | | ● | | ● (hạ tầng) | |
| converge | | | | ● | | | |
| tinyspec-classify | | ● | ● | ● | | | ● |
| tinyspec-tinyspec, tinyspec-implement | | | | ● | | | ● |
| bugfix-report, bugfix-verify | | | | ● | ● | | ● |
| bugfix-patch | | | | ● | | | ● |
| bug-assess | | | ● | ● | ● | | ● |
| bug-fix | | | | ● | | | ● |
| bug-test | | | | ● | ● | | ● |
| assess-intake, -research, -define, -shape, -decide | | ● | | | | | |
| verify-run | | | | ● | ● | ● | ● |
| qa-run | | | | | ● | | ● |
| ripple-scan, ripple-check | | | | ● | ● | | ● |
| ripple-resolve | | | | ● | | | |
| security-review-init, -plan, -tasks, -followup, -apply, -export | | | ● | | | | |
| security-review-audit | | | ● | | | ● | |
| security-review-branch | | | | ● | ● | ● | |
| security-review-staged | | | | ● | | ● | ● |
| ci-guard-check, ci-guard-drift | | | | | ● | ● | |
| ci-guard-report | ● | | | | ● | ● | |
| ci-guard-gate | | | ● | | | ● | |
| ci-guard-badge | ● | | | | | ● | |
| pr-bridge-generate | | | | ● | | ● | ● |
| pr-bridge-summary | | | | ● | | | ● |
| pr-bridge-checklist | | | | | ● | | |
| jira-discover-fields, jira-specstoissues | ● | | | | | | |
| jira-sync-status | ● | | | | | | ● |
| github-issues-import, github-issues-sync | | ● | | | | | ● |
| github-issues-link | ● | | | | | | ● |
| github-taskstoissues | ● | | | | | | |
| token-analyzer-baseline | | | | | | ● | |
| token-analyzer-compare, token-analyzer-report | ● | | | | | ● | |

Phân quyền skill được thực thi ở mức chỉ dẫn agent: agent từ chối yêu cầu ngoài quyền và chỉ ra role phụ trách. Model/effort, phạm vi ghi/đọc, MCP/tool và chi phí được điều khiển bằng [harness](HARNESS.md), bắt buộc native ở những chỗ agent CLI hỗ trợ.

## Cách dùng

| Agent CLI | Chạy agent làm điểm vào | Gọi role/flow từ phiên đang chạy |
|---|---|---|
| Claude Code | `claude --agent speckit-flow-orchestrator` | "Dùng agent speckit-role-sa để review plan" |
| GitHub Copilot | Chọn agent trong agent picker | Subagent hoặc `@`/picker tùy client |
| Codex | Trust project, rồi yêu cầu "spawn agent speckit-flow-orchestrator" | "spawn agent speckit-role-qc chạy QA feature 003" |

Giới hạn cần biết:

- Claude Code không cho subagent tạo subagent. Orchestrator và flow agent nên chạy ở main thread (`claude --agent ...`). Khi chạy như subagent, flow agent tự thực hiện các bước theo quyền của role phụ trách thay vì ủy quyền tiếp.
- Claude Code chỉ chạy hook harness của agent khi thư mục project đã được trust: mở project ở chế độ tương tác một lần và chấp nhận hộp thoại trust. Không chạy flow/role agent bằng `claude -p --agent ...`: phiên `-p` không tính là đã trust, hook bị bỏ qua mà không báo lỗi (kể cả khi bật `failClosed`). Chi tiết: [HARNESS.md](HARNESS.md#khi-nào-harness-có-hiệu-lực-claude-code).
- Codex chỉ spawn subagent khi được yêu cầu rõ ràng và chỉ nạp `.codex/agents/` cho project đã trust.

## Cài, cập nhật và tùy biến

- Installer cài agent mặc định; bỏ qua bằng `-SkipAgents` (PowerShell) hoặc `--skip-agents` (`install.sh`).
- Agent được render cùng harness; tùy biến tier, policy trong `.specify/harness/overrides.json` ([HARNESS.md](HARNESS.md)).
- Chỉ cài/cập nhật agent: `.\agents\install-agents.ps1 -TargetPath <project> -Profile <profile> -Integration <agent>` hoặc `python3 agents/install_agents.py --target <project> --profile <profile> --integration <agent>`.
- File agent sinh ra có dấu `Managed by Full Speckit <version>` và được ghi đè khi cài lại. File cùng tên không có dấu này được giữ nguyên. Muốn tùy biến, sao chép sang tên khác.
- Đổi profile hoặc integration không tự xóa agent cũ; xóa tay nếu không dùng.