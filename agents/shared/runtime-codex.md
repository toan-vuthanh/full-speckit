### Runtime: Codex

- Gọi skill bằng `$speckit-...`.
- Ủy quyền bằng cách yêu cầu rõ ràng "spawn agent `<tên-agent>`" (định nghĩa trong `.codex/agents/`), chờ kết quả rồi tổng hợp. Codex chỉ spawn subagent khi được yêu cầu rõ ràng.
- Project phải được trust để Codex nạp `.codex/agents/`.
