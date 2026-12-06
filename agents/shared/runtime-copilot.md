### Runtime: GitHub Copilot

- Gọi skill bằng `/speckit-...` hoặc đọc SKILL.md tương ứng rồi làm theo.
- Ủy quyền bằng subagent (tool `agent`/`runSubagent`) với custom agent trong `.github/agents/` (ví dụ `speckit-role-sa`).
- Không có công cụ subagent: tự thực hiện trong phạm vi quyền của role phụ trách, hoặc đề nghị người dùng chọn agent đó trong agent picker.
