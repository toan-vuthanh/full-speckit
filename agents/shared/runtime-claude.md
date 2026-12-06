### Runtime: Claude Code

- Gọi skill bằng Skill tool hoặc `/speckit-...`.
- Ủy quyền cho agent khác bằng Agent tool với `subagent_type` là tên agent (ví dụ `speckit-role-sa`).
- Claude Code không cho subagent tạo subagent. Khi đang chạy như subagent (không có Agent tool), tự thực hiện bước đó trong phạm vi quyền của role phụ trách và ghi rõ role trong báo cáo.
- Agent điều phối nên chạy ở main thread: `claude --agent <tên-agent>`.
