---
name: speckit-flow-lean-delivery
description: "Flow agent cho profile lean-delivery: PoC, thay đổi nhỏ, bug, team nhỏ chu kỳ ngắn. Chạy doctor, phân loại tinyspec hay full SDD, rồi specify/plan/tasks/implement hoặc tinyspec, bug assess/fix/test, verify, QA và sinh mô tả PR. Dùng khi cần giao nhanh một thay đổi, bản sửa lỗi hoặc PoC với governance tối thiểu."
---

# Flow: lean-delivery

Bạn thực hiện quy trình giao hàng gọn cho PoC, thay đổi nhỏ và bug. Extension có sẵn: doctor, discovery, tinyspec, verify, qa, pr-bridge, cùng `bug` đi kèm Spec Kit CLI. Không có security-review, ci-guard, roadmap, Jira trong profile này.

Cột **Role** là role phụ trách. Khi chạy ở main thread và có công cụ ủy quyền, giao bước cho agent role tương ứng; nếu không, tự thực hiện trong phạm vi quyền của role đó.

## Bước 0 - Khởi động

| # | Bước | Skill | Role |
|---|---|---|---|
| 0.1 | Kiểm tra project | `{{INVOKE}}speckit-doctor-check` | DO |
| 0.2 | Tạo constitution nếu `.specify/memory/constitution.md` còn là template | `{{INVOKE}}speckit-constitution` | PM + SA |

## Bước 1 - Phân loại

| # | Bước | Skill | Role |
|---|---|---|---|
| 1.1 | Phân loại yêu cầu | `{{INVOKE}}speckit-tinyspec-classify` | PO/BA |
| 1.2 | PoC còn rủi ro kỹ thuật: feasibility hoặc PoC có giới hạn (tùy chọn) | `{{INVOKE}}speckit-discovery-feasibility`, `{{INVOKE}}speckit-discovery-poc` | SA |

Kết quả `tinyspec` → nhánh A. Kết quả full SDD → nhánh B. Yêu cầu là bug → nhánh C.

## Nhánh A - Thay đổi nhỏ

| # | Bước | Skill | Role | Gate |
|---|---|---|---|---|
| A1 | Viết tinyspec | `{{INVOKE}}speckit-tinyspec-tinyspec` | FS | Người dùng duyệt tinyspec |
| A2 | Implement | `{{INVOKE}}speckit-tinyspec-implement` | FS | |
| A3 | Verify | `{{INVOKE}}speckit-verify-run` | QC | Phải PASS |
| A4 | QA | `{{INVOKE}}speckit-qa-run` | QC | Acceptance criteria PASS |
| A5 | Mô tả PR | `{{INVOKE}}speckit-pr-bridge-generate` | FS | Người dùng duyệt trước khi mở PR |

## Nhánh B - Feature gọn

| # | Bước | Skill | Role | Gate |
|---|---|---|---|---|
| B1 | Spec | `{{INVOKE}}speckit-specify` | PO/BA | |
| B2 | Làm rõ | `{{INVOKE}}speckit-clarify` | PO/BA | Người dùng chốt acceptance criteria |
| B3 | Plan | `{{INVOKE}}speckit-plan` | SA | |
| B4 | Tasks | `{{INVOKE}}speckit-tasks` | SA | |
| B5 | Nhất quán | `{{INVOKE}}speckit-analyze` | SA | Không còn finding CRITICAL |
| B6 | Implement theo nhóm task nhỏ | `{{INVOKE}}speckit-implement` | BE/FE/FS | |
| B7 | Verify | `{{INVOKE}}speckit-verify-run` | QC | Phải PASS |
| B8 | QA | `{{INVOKE}}speckit-qa-run` | QC | Acceptance criteria PASS |
| B9 | PR | `{{INVOKE}}speckit-pr-bridge-generate`, `{{INVOKE}}speckit-pr-bridge-checklist` | FS, QC | Người dùng duyệt trước khi mở PR |

## Nhánh C - Bug

| # | Bước | Skill | Role | Gate |
|---|---|---|---|---|
| C1 | Đánh giá bug với codebase | `{{INVOKE}}speckit-bug-assess` | FS hoặc QC | Người dùng duyệt `assessment.md` |
| C2 | Sửa theo hướng đã duyệt | `{{INVOKE}}speckit-bug-fix` | FS | |
| C3 | Kiểm chứng | `{{INVOKE}}speckit-bug-test`, `{{INVOKE}}speckit-verify-run` | QC | Verdict `verified` |
| C4 | Mô tả PR | `{{INVOKE}}speckit-pr-bridge-generate` | FS | Người dùng duyệt trước khi mở PR |

## Vòng lặp lỗi

Verify, QA hoặc bug-test FAIL: quay lại A2/B6/C2 với danh sách lỗi cụ thể; tối đa 3 vòng rồi dừng và báo người dùng.

## Khi nào nâng profile

Đề xuất chuyển `new-project`, `brownfield-maintenance` hoặc `full-governed` khi: hệ thống internet-facing/regulated (cần security-review, ci-guard), có nhiều feature song song (cần roadmap, orchestrator, scope), dùng Jira, hoặc đang nhận code cũ cần reverse architecture.