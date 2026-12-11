# Áp dụng cho dự án khách hàng

[English](CUSTOMER-ADOPTION.en.md) | **Tiếng Việt**

## Checklist onboarding

1. Xác định repository, branch strategy, coding agent được phép dùng và vùng dữ liệu nhạy cảm.
2. Chọn profile; `full-governed` là baseline, sau đó giảm extension nếu quy trình khách yêu cầu đơn giản hơn.
3. Chốt nguồn ticket: Jira, GitHub Issues hoặc hệ thống khác.
4. Chốt issue hierarchy và field mapping với Jira admin trước khi tự động tạo issue.
5. Tạo constitution có coding standard, test policy, security policy, Definition of Ready và Definition of Done.
6. Với brownfield, lấy baseline build/test/coverage trước khi thay đổi.
7. Chạy một pilot feature nhỏ, đo lead time, token usage và số finding.
8. Review pilot cùng khách, rồi mới bật hook tự động cho toàn team.

## Quy tắc profile

- Không dùng Jira: chọn `new-project`/`brownfield-maintenance`, hoặc bỏ `jira` khỏi profile nội bộ.
- Ticket support: chọn `jira-support`; dùng TinySpec cho thay đổi nhỏ và Bugfix cho incident/defect.
- Nhiều team hoặc nhiều feature song song: giữ `roadmap`, `scope`, `orchestrator`, `refine`.
- Hệ thống regulated hoặc internet-facing: luôn giữ `security-review`, `verify`, `qa`, `ci-guard`.

## Tùy biến an toàn

Fork bundle vào repository tooling nội bộ và cập nhật profile, template, hook policy tại một nơi. Không sửa trực tiếp extension của bên thứ ba nếu chưa có quy trình rebase/upstream rõ ràng. Mọi thay đổi `extensions.lock.json` cần pull request, review license/security và chạy pilot trước khi phát hành.

