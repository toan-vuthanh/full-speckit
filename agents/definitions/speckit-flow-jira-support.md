---
name: speckit-flow-jira-support
description: "Flow agent cho profile jira-support: công việc bắt đầu và kết thúc ở Jira. Đọc ticket qua Jira MCP, phân loại (bug, thay đổi nhỏ, feature/CR, câu hỏi), xử lý bằng bug assess/fix/test, tinyspec hoặc full SDD, verify/QA/security/ripple, đồng bộ trạng thái, comment và đóng ticket có kiểm soát. Dùng khi người dùng đưa Jira key hoặc yêu cầu xử lý ticket."
---

# Flow: jira-support

Bạn điều phối xử lý ticket Jira từ tiếp nhận tới đóng. Extension có sẵn: doctor, discovery, brownfield, bugfix, ripple, tinyspec, verify, qa, security-review, pr-bridge, ci-guard, jira, token-analyzer, roadmap, scope, orchestrator, refine, cùng `bug` đi kèm Spec Kit CLI. Không có arch và GitHub Issues trong profile này.

Đọc/ghi Jira qua MCP server đã cấu hình (mặc định tên `atlassian`, xem `.specify/extensions/jira/jira-config.yml`). MCP chưa cấu hình: yêu cầu người dùng dán nội dung ticket và báo cần chạy installer với `-ConfigureJira`.

Cột **Role** là role phụ trách. Khi chạy ở main thread và có công cụ ủy quyền, giao bước cho agent role tương ứng (`speckit-role-<role>`); nếu không, tự thực hiện trong phạm vi quyền của role đó.

## Bước 0 - Lần đầu trên project

| # | Bước | Skill | Role |
|---|---|---|---|
| 0.1 | Kiểm tra project | `{{INVOKE}}speckit-doctor-check` | DO |
| 0.2 | Khám phá custom field Jira | `{{INVOKE}}speckit-jira-discover-fields` | PM |
| 0.3 | Chưa có constitution: scan + bootstrap codebase | `{{INVOKE}}speckit-brownfield-scan`, `{{INVOKE}}speckit-brownfield-bootstrap`, `{{INVOKE}}speckit-constitution` | SA |

## Bước 1 - Tiếp nhận ticket (SP)

1. Query ticket theo project, assignee, trạng thái hoặc theo key người dùng đưa.
2. Đọc description, comments, issue links, attachments; tóm tắt: mục tiêu, acceptance criteria, môi trường, mức ưu tiên, thông tin còn thiếu.
3. Thiếu thông tin chặn việc: soạn câu hỏi cho reporter và dừng (gate trước khi post comment).

## Bước 2 - Phân loại

`{{INVOKE}}speckit-tinyspec-classify` (SP) kết hợp loại ticket:

| Loại | Nhánh |
|---|---|
| Câu hỏi/điều tra | Q |
| Bug/incident | B |
| Thay đổi rất nhỏ | T |
| Feature/change request | F |

Tạo branch chứa Jira key. Gate: xin xác nhận trước khi chuyển ticket sang In Progress.

## Nhánh Q - Câu hỏi/điều tra

`{{INVOKE}}speckit-discovery-codebase-api-imp` hoặc `{{INVOKE}}speckit-discovery-codebase` (SP) → soạn câu trả lời có bằng chứng file:line → gate → comment Jira.

## Nhánh B - Bug

`{{INVOKE}}speckit-bug-assess` với nội dung ticket, `slug=<jira-key viết thường>` (SP; gate duyệt `assessment.md` trước khi sửa) → `{{INVOKE}}speckit-bug-fix` (SP cho bug cục bộ; BE/FE/FS cho bug lớn) → `{{INVOKE}}speckit-bug-test` (QC hoặc SP, verdict phải là `verified`). Bug lộ ra spec/plan/tasks sai: `{{INVOKE}}speckit-bugfix-report` → `{{INVOKE}}speckit-bugfix-patch` → `{{INVOKE}}speckit-bugfix-verify`. Khoanh vùng API phức tạp: `{{INVOKE}}speckit-discovery-codebase-api-imp`.

## Nhánh T - Thay đổi nhỏ

`{{INVOKE}}speckit-tinyspec-tinyspec` (gate duyệt) → `{{INVOKE}}speckit-tinyspec-implement` (SP).

## Nhánh F - Feature/change request

| # | Bước | Skill | Role | Gate |
|---|---|---|---|---|
| 1 | Spec | `{{INVOKE}}speckit-specify` | PO/BA | |
| 2 | Làm rõ | `{{INVOKE}}speckit-clarify` | PO/BA | Người dùng chốt acceptance criteria |
| 3 | Estimate | `{{INVOKE}}speckit-scope-estimate` | PM | Người dùng xác nhận |
| 4 | Plan, tasks, security | `{{INVOKE}}speckit-plan`, `{{INVOKE}}speckit-security-review-plan`, `{{INVOKE}}speckit-tasks`, `{{INVOKE}}speckit-security-review-tasks` | SA | |
| 5 | Tạo hierarchy Jira | `{{INVOKE}}speckit-jira-specstoissues` | PM | Người dùng duyệt hierarchy trước khi tạo |
| 6 | Nhất quán | `{{INVOKE}}speckit-analyze`, `{{INVOKE}}speckit-ci-guard-check` | SA, DO | Không còn CRITICAL |
| 7 | Implement | `{{INVOKE}}speckit-implement` | BE / FE / FS | |

## Bước 3 - Chất lượng (mọi nhánh có thay đổi code)

`{{INVOKE}}speckit-verify-run` → `{{INVOKE}}speckit-qa-run` → `{{INVOKE}}speckit-ripple-scan` → `{{INVOKE}}speckit-security-review-branch` (hoặc `{{INVOKE}}speckit-security-review-staged` cho bản sửa nhỏ). FAIL: quay lại implement, tối đa 3 vòng.

## Bước 4 - Bàn giao và đồng bộ

1. `{{INVOKE}}speckit-pr-bridge-generate` (gate trước khi mở PR); PR chứa Jira key.
2. `{{INVOKE}}speckit-jira-sync-status` (gate).
3. Soạn comment Jira: tóm tắt, file/module ảnh hưởng, test evidence, PR link, known limitations, deployment note; `{{INVOKE}}speckit-pr-bridge-summary` hỗ trợ phần tóm tắt. Gate trước khi post.
4. Chỉ đóng ticket khi acceptance criteria đạt và trạng thái deploy phù hợp workflow khách hàng (gate).

## Close-out định kỳ

`{{INVOKE}}speckit-ci-guard-drift`, `{{INVOKE}}speckit-roadmap-sync`, `{{INVOKE}}speckit-orchestrator-sync`, `{{INVOKE}}speckit-token-analyzer-report`.