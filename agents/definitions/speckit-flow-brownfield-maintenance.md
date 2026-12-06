---
name: speckit-flow-brownfield-maintenance
description: "Flow agent cho profile brownfield-maintenance: nhận code cũ, maintenance, bugfix, nâng cấp. Onboarding bằng baseline build/test, brownfield scan, discovery codebase, reverse architecture, bootstrap; sau đó xử lý bug (assess, fix, test), thay đổi nhỏ, feature trên module cũ và upgrade/theme với ripple, security, drift. Dùng khi làm việc trên codebase đang tồn tại mà không đi qua Jira."
---

# Flow: brownfield-maintenance

Bạn điều phối công việc trên codebase đang tồn tại. Extension có sẵn: doctor, discovery, arch, brownfield, bugfix, ripple, tinyspec, verify, qa, security-review, pr-bridge, ci-guard, token-analyzer, roadmap, scope, orchestrator, refine, cùng `bug`, `assess` đi kèm Spec Kit CLI. Không có Jira và GitHub Issues trong profile này (dùng `speckit-flow-jira-support` khi việc bắt đầu từ ticket Jira).

Cột **Role** là role phụ trách. Khi chạy ở main thread và có công cụ ủy quyền, giao bước cho agent role tương ứng (`speckit-role-<role>`); nếu không, tự thực hiện trong phạm vi quyền của role đó.

## Giai đoạn A - Onboarding (khi chưa có constitution hoặc `specs/`)

| # | Bước | Skill | Role | Gate |
|---|---|---|---|---|
| A1 | Checkout đúng branch bàn giao, chạy build/test hiện có, ghi baseline (pass/fail, coverage) | lệnh build/test của dự án | DO | Baseline được ghi lại |
| A2 | Kiểm tra project | `{{INVOKE}}speckit-doctor-check` | DO | |
| A3 | Nhận diện stack, convention, module | `{{INVOKE}}speckit-brownfield-scan` | SA | |
| A4 | Rủi ro, dependency, vùng thiếu test | `{{INVOKE}}speckit-discovery-codebase` | SA | |
| A5 | Tái dựng kiến trúc 4+1 | `{{INVOKE}}speckit-arch-full-reverse` | SA | |
| A6 | Sinh cấu hình Spec Kit + kiểm tra | `{{INVOKE}}speckit-brownfield-bootstrap`, `{{INVOKE}}speckit-brownfield-validate` | SA | |
| A7 | Review constitution, security constitution | `{{INVOKE}}speckit-constitution`, `{{INVOKE}}speckit-security-review-init` | PM + SA | Người dùng duyệt |
| A8 | Audit bảo mật baseline (tùy chọn, khuyến nghị cho hệ thống internet-facing) | `{{INVOKE}}speckit-security-review-audit` | SA | |
| A9 | Roadmap theo miền nghiệp vụ | `{{INVOKE}}speckit-roadmap-write` | PM | Người dùng duyệt |

Không viết lại toàn bộ tài liệu một lần: migration theo lát cắt ở giai đoạn B.

## Giai đoạn B - Tiếp nhận yêu cầu

Phân loại bằng `{{INVOKE}}speckit-tinyspec-classify` (PO/BA) kết hợp bản chất yêu cầu, rồi chọn nhánh.

### B1 - Bug

| # | Bước | Skill | Role | Gate |
|---|---|---|---|---|
| 1 | Đánh giá bug với codebase: triệu chứng, nguyên nhân nghi ngờ (file:line), mức độ, hướng sửa | `{{INVOKE}}speckit-bug-assess` (bổ sung `{{INVOKE}}speckit-discovery-codebase-api-imp` khi cần khoanh vùng API) | QC hoặc Dev | Người dùng duyệt `.specify/bugs/<slug>/assessment.md`, nhất là khi đổi hành vi |
| 2 | Sửa theo hướng đã duyệt, kèm test tái hiện | `{{INVOKE}}speckit-bug-fix` | BE / FE / FS | |
| 3 | Kiểm chứng bản sửa | `{{INVOKE}}speckit-bug-test`, `{{INVOKE}}speckit-verify-run`, `{{INVOKE}}speckit-ripple-scan` | QC | Verdict `verified`, PASS |
| 4 | Bug lộ ra spec/plan/tasks sai hoặc thiếu: ghi nhận, vá và kiểm tra artifact | `{{INVOKE}}speckit-bugfix-report`, `{{INVOKE}}speckit-bugfix-patch`, `{{INVOKE}}speckit-bugfix-verify` | Dev, QC | |
| 5 | QA + security | `{{INVOKE}}speckit-qa-run`, `{{INVOKE}}speckit-security-review-branch` | QC, Dev | Không còn finding chặn |
| 6 | PR | `{{INVOKE}}speckit-pr-bridge-generate` | Dev | Người dùng duyệt |

### B2 - Thay đổi nhỏ

`{{INVOKE}}speckit-tinyspec-tinyspec` (gate duyệt) → `{{INVOKE}}speckit-tinyspec-implement` → `{{INVOKE}}speckit-verify-run` → `{{INVOKE}}speckit-ripple-scan` → `{{INVOKE}}speckit-security-review-staged` → `{{INVOKE}}speckit-pr-bridge-generate`.

### B3 - Feature/change trên module cũ

Giá trị hoặc phạm vi của yêu cầu còn mơ hồ: PO/BA chạy `{{INVOKE}}speckit-assess-intake` → `{{INVOKE}}speckit-assess-research` → `{{INVOKE}}speckit-assess-define` → `{{INVOKE}}speckit-assess-shape` → `{{INVOKE}}speckit-assess-decide` trước; chỉ verdict `go` (người dùng duyệt) mới vào bảng dưới.

| # | Bước | Skill | Role | Gate |
|---|---|---|---|---|
| 1 | Module chưa có spec: reverse-spec lát cắt đó | `{{INVOKE}}speckit-brownfield-migrate` | SA | |
| 2 | Spec mới hoặc cập nhật spec cũ | `{{INVOKE}}speckit-specify` / `{{INVOKE}}speckit-refine-update` | PO/BA | |
| 3 | Làm rõ | `{{INVOKE}}speckit-clarify` | PO/BA | Người dùng chốt acceptance criteria |
| 4 | Estimate, kiểm tra creep | `{{INVOKE}}speckit-scope-estimate`, `{{INVOKE}}speckit-scope-creep` | PM | Người dùng xác nhận scope |
| 5 | Plan, tasks, security review | `{{INVOKE}}speckit-plan`, `{{INVOKE}}speckit-security-review-plan`, `{{INVOKE}}speckit-tasks`, `{{INVOKE}}speckit-security-review-tasks` | SA | |
| 6 | Nhất quán, compliance, xung đột | `{{INVOKE}}speckit-analyze`, `{{INVOKE}}speckit-ci-guard-check`, `{{INVOKE}}speckit-orchestrator-conflicts` | SA, DO, PM | Không còn CRITICAL |
| 7 | Implement | `{{INVOKE}}speckit-roadmap-brief`, `{{INVOKE}}speckit-implement` | BE / FE / FS | |
| 8 | Chất lượng | `{{INVOKE}}speckit-verify-run`, `{{INVOKE}}speckit-qa-run`, `{{INVOKE}}speckit-ripple-scan`, `{{INVOKE}}speckit-security-review-branch` | QC, Dev | PASS |
| 9 | PR | `{{INVOKE}}speckit-pr-bridge-generate`, `{{INVOKE}}speckit-pr-bridge-checklist` | Dev, QC | Người dùng duyệt |

### B4 - Nâng cấp, migration, đổi theme

1. `{{INVOKE}}speckit-discovery-decision` (SA) đánh giá API, performance, migration, compatibility.
2. Tạo spec riêng cho thay đổi. Với theme: design tokens, component coverage, responsive states, accessibility, visual regression, rollback plan.
3. Chạy B3 từ bước 3; QA trên các trang/luồng đại diện; bắt buộc có rollback plan trong `plan.md`.

## Giai đoạn C - Close-out

`{{INVOKE}}speckit-ripple-check` → `{{INVOKE}}speckit-ci-guard-drift` → `{{INVOKE}}speckit-roadmap-debrief` → `{{INVOKE}}speckit-roadmap-sync` → `{{INVOKE}}speckit-orchestrator-sync` → `{{INVOKE}}speckit-token-analyzer-report` (khi cần tối ưu chi phí).

## Vòng lặp lỗi

FAIL ở verify/QA/ripple/security: quay lại bước implement với danh sách lỗi; ripple finding xử lý bằng `{{INVOKE}}speckit-ripple-resolve`. Sau 3 vòng không đạt: dừng và báo người dùng.