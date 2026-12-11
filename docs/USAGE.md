# Quy trình sử dụng end-to-end

[English](USAGE.en.md) | **Tiếng Việt**

> Cách gọi: Claude Code/GitHub Copilot dùng `/speckit-...`; Codex dùng `$speckit-...`. Tài liệu bên dưới ghi tên skill không kèm ký tự `/` hoặc `$`.

## 1. Khởi tạo nền tảng dự án

1. Chọn profile dựa trên loại dự án.
2. Chạy `install.ps1` hoặc `install.sh` tại repository khách hàng.
3. Chạy `speckit-doctor-check` để xác nhận cấu trúc, agent integration và extension.
4. Tạo hoặc cập nhật constitution bằng `speckit-constitution`.
5. Với dự án có nhiều feature, chạy `speckit-roadmap-write` để tạo `.specify/memory/roadmap.md`.

## 2. Luồng dự án mới

1. Discovery: dùng `speckit-discovery-feasibility`, `speckit-discovery-techselect` khi còn quyết định kỹ thuật chưa rõ.
2. Architecture: dùng `speckit-arch-full-generate` để tạo các view 4+1.
3. Specification: chạy `speckit-specify` cho một feature có outcome độc lập.
4. Clarification: chạy `speckit-clarify`, sau đó chốt acceptance criteria.
5. Estimation: chạy `speckit-scope-estimate` và xác nhận scope với khách hàng.
6. Planning: chạy `speckit-plan`; chấp nhận security review sau plan.
7. Task breakdown: chạy `speckit-tasks`; nếu dùng Jira, duyệt hierarchy trước khi chạy `speckit-jira-specstoissues`.
8. Consistency: chạy `speckit-analyze` và `speckit-ci-guard-check`.
9. Implementation: chạy `speckit-implement` theo từng nhóm task nhỏ.
10. Quality: chạy `speckit-verify-run`, `speckit-qa-run`, `speckit-ripple-scan` và `speckit-security-review-branch`.
11. Traceability: chạy `speckit-jira-sync-status` hoặc GitHub Issues sync.
12. Delivery: chạy `speckit-pr-bridge-generate`, review checklist và mở pull request.
13. Close-out: chạy `speckit-roadmap-debrief`, `speckit-ci-guard-drift` và lưu token report khi cần tối ưu chi phí.

## 3. Luồng nhận lại dự án cũ

1. Checkout đúng branch bàn giao và chạy test/build hiện có để lấy baseline.
2. Chạy `speckit-brownfield-scan` để nhận diện stack, convention và module.
3. Chạy `speckit-discovery-codebase` để ghi nhận rủi ro, dependency và vùng thiếu test.
4. Dùng `speckit-arch-full-reverse` để tái dựng kiến trúc từ code đang tồn tại.
5. Chạy `speckit-brownfield-bootstrap`, review constitution và artifacts được sinh ra.
6. Chia miền nghiệp vụ thành feature lớn trong roadmap; mỗi outcome nhỏ, có thể release độc lập là một thư mục spec riêng.
7. Migration theo lát cắt bằng `speckit-brownfield-migrate`; không cần viết lại toàn bộ tài liệu trong một lần.
8. Với thay đổi theme, tạo một spec riêng gồm design tokens, component coverage, responsive states, accessibility, visual regression và rollback plan.
9. Sau implementation, chạy QA trên các trang đại diện, ripple scan, security review và drift check.

## 4. Luồng Jira ticket support

1. Query ticket theo project, assignee và trạng thái; đọc description, comments, links và attachments.
2. Xác định loại việc:
   - rất nhỏ: `speckit-tinyspec-classify` rồi `speckit-tinyspec-tinyspec`;
   - bug: `speckit-bugfix-report`, `speckit-bugfix-patch`;
   - feature/change request: full flow `specify -> clarify -> plan -> tasks`.
3. Ghi Jira key vào branch, spec metadata, commit và pull request.
4. Chỉ chuyển ticket sang In Progress khi bắt đầu thực hiện theo quy tắc của dự án.
5. Implement và cập nhật task checkbox; chạy verify, QA, security review và ripple scan.
6. Đồng bộ bằng `speckit-jira-sync-status`.
7. Comment Jira gồm summary, phạm vi file/module, test evidence, PR link, known limitations và deployment note.
8. Chỉ đóng ticket khi acceptance criteria đạt và trạng thái deployment phù hợp workflow khách hàng.

## 5. Tổ chức feature lớn và nhỏ

```text
.specify/memory/roadmap.md
specs/
  001-destination-platform/       # capability/feature lớn
    spec.md
    plan.md
    tasks.md
  002-attraction-detail/          # vertical slice có thể release
    spec.md
    plan.md
    tasks.md
  003-theme-refresh/              # change độc lập
    spec.md
    plan.md
    tasks.md
```

Roadmap giữ quan hệ giữa các capability. Orchestrator cung cấp dashboard và phát hiện xung đột giữa feature. Scope theo dõi estimate/creep. Refine cập nhật spec đã có và truyền thay đổi xuống plan/tasks.

## 6. Quality gate tối thiểu trước merge

- Requirement và acceptance criteria có trace tới task và test.
- `speckit-analyze` không còn finding nghiêm trọng.
- `speckit-verify-run` và test suite đạt.
- QA evidence được lưu theo quy định dự án.
- Security finding mức chặn merge đã được xử lý hoặc phê duyệt ngoại lệ.
- Jira/GitHub Issue, spec, code và PR liên kết hai chiều.
- `speckit-ci-guard-drift` không báo drift chưa giải thích.

