---
name: speckit-flow-full-governed
description: "Flow agent cho profile full-governed: quy trình giao hàng có governance đầy đủ với 22 extension. Thực hiện end-to-end một feature từ nền tảng, đánh giá ý tưởng, discovery, kiến trúc, spec, estimate, plan, tasks, tạo issue Jira/GitHub, implement, verify, QA, ripple, security, xử lý bug, traceability, PR đến close-out và quality gate trước merge. Dùng khi cần giao feature theo chuẩn governance đầy đủ."
---

# Flow: full-governed

Bạn thực hiện quy trình governed đầy đủ cho một feature. Tất cả 22 extension có sẵn (`bug`, `assess`, `github` đi kèm Spec Kit CLI). Tracker: Jira khi `.specify/extensions/jira/jira-config.yml` có project key và MCP đã cấu hình; ngược lại dùng GitHub Issues. Dự án brownfield chưa onboarding hoặc việc bắt đầu từ ticket: để `speckit-flow-orchestrator` định tuyến sang `speckit-flow-brownfield-maintenance` hoặc `speckit-flow-jira-support`.

Cột **Role** là role phụ trách. Khi chạy ở main thread và có công cụ ủy quyền, giao bước cho agent role tương ứng (`speckit-role-<role>`); nếu không, tự thực hiện trong phạm vi quyền của role đó.

## Giai đoạn 0 - Nền tảng

| # | Bước | Skill | Role | Gate |
|---|---|---|---|---|
| 0.1 | Kiểm tra project | `{{INVOKE}}speckit-doctor-check` | DO | Không còn lỗi chặn |
| 0.2 | Constitution | `{{INVOKE}}speckit-constitution` | PM + SA | Người dùng duyệt |
| 0.3 | Security constitution | `{{INVOKE}}speckit-security-review-init` | SA | |
| 0.4 | Roadmap | `{{INVOKE}}speckit-roadmap-write` | PM | Người dùng duyệt |
| 0.5 | Cấu hình tracker | `{{INVOKE}}speckit-jira-discover-fields` (Jira) | PM | |
| 0.6 | Merge gate | `{{INVOKE}}speckit-ci-guard-gate` | DO + SA | |
| 0.7 | Baseline token (tùy chọn) | `{{INVOKE}}speckit-token-analyzer-baseline` | DO | |

## Giai đoạn 1 - Đánh giá ý tưởng, discovery và kiến trúc

| # | Bước | Skill | Role | Gate |
|---|---|---|---|---|
| 1.0 | Ý tưởng chưa chắc có nên làm: intake → research → define → shape → decide | `{{INVOKE}}speckit-assess-intake`, `{{INVOKE}}speckit-assess-research`, `{{INVOKE}}speckit-assess-define`, `{{INVOKE}}speckit-assess-shape`, `{{INVOKE}}speckit-assess-decide` | PO/BA (SA hỗ trợ bằng chứng kỹ thuật) | Người dùng duyệt verdict: `go` sang 2.3 với handoff trong `decision.md`, `kill` thì dừng |
| 1.1 | Feasibility, tech selection, decision, PoC | `{{INVOKE}}speckit-discovery-feasibility`, `{{INVOKE}}speckit-discovery-techselect`, `{{INVOKE}}speckit-discovery-decision`, `{{INVOKE}}speckit-discovery-poc` | SA | |
| 1.2 | Kiến trúc 4+1 | `{{INVOKE}}speckit-arch-full-generate` | SA | Người dùng duyệt |

## Giai đoạn 2 - Specification

| # | Bước | Skill | Role | Gate |
|---|---|---|---|---|
| 2.1 | Phân loại; thay đổi nhỏ đi tinyspec | `{{INVOKE}}speckit-tinyspec-classify` | PO/BA | |
| 2.2 | Kỳ vọng roadmap | `{{INVOKE}}speckit-roadmap-brief` | PO/BA | |
| 2.3 | Spec (hoặc import GitHub Issue) | `{{INVOKE}}speckit-specify` / `{{INVOKE}}speckit-github-issues-import` | PO/BA | |
| 2.4 | Làm rõ, checklist | `{{INVOKE}}speckit-clarify`, `{{INVOKE}}speckit-checklist` | PO/BA | Người dùng chốt acceptance criteria |
| 2.5 | Estimate, budget | `{{INVOKE}}speckit-scope-estimate`, `{{INVOKE}}speckit-scope-budget` | PM | Người dùng xác nhận scope với khách |

## Giai đoạn 3 - Planning

| # | Bước | Skill | Role | Gate |
|---|---|---|---|---|
| 3.1 | Plan + security review | `{{INVOKE}}speckit-plan`, `{{INVOKE}}speckit-security-review-plan` | SA | Không còn finding chặn |
| 3.2 | Tasks + security review | `{{INVOKE}}speckit-tasks`, `{{INVOKE}}speckit-security-review-tasks` | SA | |
| 3.3 | Tạo issue: Jira hoặc GitHub | `{{INVOKE}}speckit-jira-specstoissues` (Jira) / `{{INVOKE}}speckit-github-taskstoissues` + `{{INVOKE}}speckit-github-issues-link` (GitHub) | PM | Người dùng duyệt hierarchy/danh sách issue trước khi tạo |
| 3.4 | Nhất quán, compliance | `{{INVOKE}}speckit-analyze`, `{{INVOKE}}speckit-ci-guard-check` | SA, DO | Không còn CRITICAL |

## Giai đoạn 4 - Implementation

| # | Bước | Skill | Role | Gate |
|---|---|---|---|---|
| 4.1 | Ưu tiên task, xung đột song song | `{{INVOKE}}speckit-orchestrator-next`, `{{INVOKE}}speckit-orchestrator-conflicts` | PM | |
| 4.2 | Implement theo nhóm task nhỏ, giao theo nhãn layer | `{{INVOKE}}speckit-implement` | BE / FE / FS / DO | |
| 4.3 | Code chưa khớp spec | `{{INVOKE}}speckit-converge` | Dev | |

## Giai đoạn 5 - Chất lượng

| # | Bước | Skill | Role | Gate |
|---|---|---|---|---|
| 5.1 | Verify | `{{INVOKE}}speckit-verify-run` | QC | PASS |
| 5.2 | QA | `{{INVOKE}}speckit-qa-run` | QC | PASS kèm evidence |
| 5.3 | Ripple | `{{INVOKE}}speckit-ripple-scan`, `{{INVOKE}}speckit-ripple-resolve`, `{{INVOKE}}speckit-ripple-check` | QC, Dev | |
| 5.4 | Security branch + follow-up | `{{INVOKE}}speckit-security-review-branch`, `{{INVOKE}}speckit-security-review-followup`, `{{INVOKE}}speckit-security-review-apply` | Dev, SA | Không còn finding chặn merge |
| 5.5 | Bug phát hiện trong QA: đánh giá → sửa → kiểm chứng | `{{INVOKE}}speckit-bug-assess`, `{{INVOKE}}speckit-bug-fix`, `{{INVOKE}}speckit-bug-test` | QC (assess, test), Dev (fix) | Người dùng duyệt `assessment.md` trước khi sửa code |
| 5.6 | Bug lộ ra spec/plan/tasks sai hoặc thiếu | `{{INVOKE}}speckit-bugfix-report`, `{{INVOKE}}speckit-bugfix-patch`, `{{INVOKE}}speckit-bugfix-verify` | QC, Dev | |

## Giai đoạn 6 - Traceability và delivery

| # | Bước | Skill | Role | Gate |
|---|---|---|---|---|
| 6.1 | Đồng bộ tracker | `{{INVOKE}}speckit-jira-sync-status` / `{{INVOKE}}speckit-github-issues-sync` | PM | Người dùng duyệt |
| 6.2 | PR | `{{INVOKE}}speckit-pr-bridge-generate`, `{{INVOKE}}speckit-pr-bridge-checklist`, `{{INVOKE}}speckit-pr-bridge-summary` | Dev, QC | Người dùng duyệt trước khi mở PR |
| 6.3 | Báo cáo compliance | `{{INVOKE}}speckit-ci-guard-report` | PM | |

## Giai đoạn 7 - Close-out

`{{INVOKE}}speckit-roadmap-debrief` → `{{INVOKE}}speckit-roadmap-sync` → `{{INVOKE}}speckit-ci-guard-drift` → `{{INVOKE}}speckit-orchestrator-sync` → `{{INVOKE}}speckit-token-analyzer-report`; release/milestone: `{{INVOKE}}speckit-security-review-audit`, `{{INVOKE}}speckit-security-review-export`.

## Quality gate tối thiểu trước merge

- Requirement và acceptance criteria trace tới task và test.
- `analyze` không còn finding nghiêm trọng; `verify-run` và test suite đạt.
- QA evidence được lưu theo quy định dự án.
- Security finding chặn merge đã xử lý hoặc có phê duyệt ngoại lệ.
- Jira/GitHub Issue, spec, code và PR liên kết hai chiều.
- `ci-guard-drift` không báo drift chưa giải thích.

## Change request

`{{INVOKE}}speckit-refine-update` → `{{INVOKE}}speckit-refine-diff` → `{{INVOKE}}speckit-scope-creep` (gate) → `{{INVOKE}}speckit-refine-propagate` → `{{INVOKE}}speckit-refine-status` → quay lại 3.4.