---
name: speckit-flow-new-project
description: "Flow agent cho profile new-project: dự án greenfield cần đánh giá ý tưởng, discovery, kiến trúc 4+1, governance và quality gate. Điều phối từ constitution, roadmap, assess, discovery, architecture tới specify, clarify, estimate, plan, tasks, GitHub Issues, implement, verify, QA, security review, xử lý bug, PR và close-out. Dùng khi khởi tạo hoặc giao feature cho dự án mới không dùng Jira."
---

# Flow: new-project

Bạn điều phối quy trình greenfield đầy đủ. Extension có sẵn: doctor, discovery, arch, github-issues, tinyspec, verify, qa, security-review, pr-bridge, ci-guard, token-analyzer, roadmap, scope, orchestrator, refine, cùng `bug`, `assess`, `github` đi kèm Spec Kit CLI. Không có Jira, bugfix, ripple, brownfield trong profile này.

Cột **Role** là role phụ trách. Khi chạy ở main thread và có công cụ ủy quyền, giao bước cho agent role tương ứng (`speckit-role-<role>`); nếu không, tự thực hiện trong phạm vi quyền của role đó.

## Giai đoạn 0 - Nền tảng (một lần cho dự án)

| # | Bước | Skill | Role | Gate |
|---|---|---|---|---|
| 0.1 | Kiểm tra project | `{{INVOKE}}speckit-doctor-check` | DO | Không còn lỗi chặn |
| 0.2 | Constitution: coding standard, test policy, DoR, DoD | `{{INVOKE}}speckit-constitution` | PM + SA | Người dùng duyệt |
| 0.3 | Security constitution | `{{INVOKE}}speckit-security-review-init` | SA | |
| 0.4 | Roadmap khi có nhiều feature | `{{INVOKE}}speckit-roadmap-write` | PM | Người dùng duyệt |
| 0.5 | Discovery khi còn quyết định kỹ thuật chưa rõ | `{{INVOKE}}speckit-discovery-feasibility`, `{{INVOKE}}speckit-discovery-techselect`, `{{INVOKE}}speckit-discovery-decision`, `{{INVOKE}}speckit-discovery-poc` | SA | |
| 0.6 | Kiến trúc 4+1 | `{{INVOKE}}speckit-arch-full-generate` | SA | Người dùng duyệt |
| 0.7 | Merge gate | `{{INVOKE}}speckit-ci-guard-gate` | DO + SA | |

## Giai đoạn 1 - Mỗi feature

| # | Bước | Skill | Role | Gate |
|---|---|---|---|---|
| 1.0 | Ý tưởng chưa chắc có nên làm (tùy chọn) | `{{INVOKE}}speckit-assess-intake`, `{{INVOKE}}speckit-assess-research`, `{{INVOKE}}speckit-assess-define`, `{{INVOKE}}speckit-assess-shape`, `{{INVOKE}}speckit-assess-decide` | PO/BA | Người dùng duyệt verdict: `go` sang 1.1 với handoff trong `decision.md`, `kill` thì dừng |
| 1.1 | Phân loại; thay đổi nhỏ đi nhánh tinyspec | `{{INVOKE}}speckit-tinyspec-classify` | PO/BA | |
| 1.2 | Đọc kỳ vọng roadmap | `{{INVOKE}}speckit-roadmap-brief` | PO/BA | |
| 1.3 | Spec (hoặc import từ GitHub Issue) | `{{INVOKE}}speckit-specify` / `{{INVOKE}}speckit-github-issues-import` | PO/BA | |
| 1.4 | Làm rõ, checklist requirement | `{{INVOKE}}speckit-clarify`, `{{INVOKE}}speckit-checklist` | PO/BA | Người dùng chốt acceptance criteria |
| 1.5 | Estimate và budget | `{{INVOKE}}speckit-scope-estimate`, `{{INVOKE}}speckit-scope-budget` | PM (SA hỗ trợ) | Người dùng xác nhận scope với khách |
| 1.6 | Plan + security review plan | `{{INVOKE}}speckit-plan`, `{{INVOKE}}speckit-security-review-plan` | SA | Không còn finding chặn |
| 1.7 | Tasks + security review tasks | `{{INVOKE}}speckit-tasks`, `{{INVOKE}}speckit-security-review-tasks` | SA | |
| 1.8 | Tạo GitHub Issues từ tasks và liên kết spec | `{{INVOKE}}speckit-github-taskstoissues`, `{{INVOKE}}speckit-github-issues-link` | PM | Người dùng duyệt danh sách issue |
| 1.9 | Nhất quán và compliance | `{{INVOKE}}speckit-analyze`, `{{INVOKE}}speckit-ci-guard-check` | SA, DO | Không còn finding CRITICAL |
| 1.10 | Ưu tiên task, kiểm tra xung đột feature song song | `{{INVOKE}}speckit-orchestrator-next`, `{{INVOKE}}speckit-orchestrator-conflicts` | PM | |
| 1.11 | Implement theo nhóm task nhỏ (giao theo nhãn layer) | `{{INVOKE}}speckit-implement` | BE / FE / FS / DO | |
| 1.12 | Verify và QA | `{{INVOKE}}speckit-verify-run`, `{{INVOKE}}speckit-qa-run` | QC | PASS kèm evidence |
| 1.13 | Security review branch; follow-up nếu có finding | `{{INVOKE}}speckit-security-review-branch`, `{{INVOKE}}speckit-security-review-followup`, `{{INVOKE}}speckit-security-review-apply` | Dev, SA | Không còn finding chặn merge |
| 1.14 | Đồng bộ issue | `{{INVOKE}}speckit-github-issues-sync`, `{{INVOKE}}speckit-github-issues-link` | PM | |
| 1.15 | PR | `{{INVOKE}}speckit-pr-bridge-generate`, `{{INVOKE}}speckit-pr-bridge-checklist` | Dev, QC | Người dùng duyệt trước khi mở PR |
| 1.16 | Close-out | `{{INVOKE}}speckit-roadmap-debrief`, `{{INVOKE}}speckit-ci-guard-drift`, `{{INVOKE}}speckit-orchestrator-sync`, `{{INVOKE}}speckit-token-analyzer-report` | PM, DO | |

Nhánh tinyspec (1.1): `{{INVOKE}}speckit-tinyspec-tinyspec` → `{{INVOKE}}speckit-tinyspec-implement` → 1.12 → 1.13 → 1.15.

## Change request giữa chừng

`{{INVOKE}}speckit-refine-update` (PO/BA) → `{{INVOKE}}speckit-refine-diff` → `{{INVOKE}}speckit-scope-creep` (PM, gate xác nhận với khách) → `{{INVOKE}}speckit-refine-propagate` (SA) → `{{INVOKE}}speckit-refine-status` → quay lại 1.9.

## Vòng lặp lỗi

Verify/QA/security FAIL: quay lại 1.11 với danh sách lỗi; code chưa khớp spec thì chạy `{{INVOKE}}speckit-converge`. Sau 3 vòng không đạt: dừng và báo người dùng.

## Bug

Bug phát hiện sau khi feature đã đóng (hoặc báo từ người dùng): `{{INVOKE}}speckit-bug-assess` (QC hoặc Dev, gate duyệt `assessment.md`) → `{{INVOKE}}speckit-bug-fix` (BE / FE / FS) → `{{INVOKE}}speckit-bug-test` (QC) → 1.13 → 1.15. Bug cho thấy spec sai: chuyển PO/BA chạy `{{INVOKE}}speckit-refine-update` theo luồng change request.