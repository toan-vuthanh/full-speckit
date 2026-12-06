# Workflow `full-speckit-delivery`

Workflow native của Spec Kit (CLI 1.4.5 trở lên) cho một feature đi từ spec tới delivery. Các gate là bước của engine nên không bị bỏ qua như khi chỉ ghi trong prompt.

```text
specify → check-spec → [post-specify] → gate review-spec
→ plan → check-plan → [post-plan] → gate review-plan
→ tasks → analyze → check-tasks → [post-tasks] → gate review-tasks
→ implement → check-implement → [post-implement] → gate review-quality
→ [delivery]
```

- `[...]` là slot, được overlay `full-speckit-profile` của profile (`bundles/<profile>/overlays/`) chèn lệnh extension vào trước.
- `check-*` chạy `check_artifacts.py` (Python 3.8+): dừng run khi agent thoát 0 mà không tạo ra artifact, ví dụ vì bị từ chối quyền ở chế độ không tương tác.

Installer cài workflow này cùng overlay và preset của profile. Hướng dẫn chạy, cấp quyền cho agent, gate/resume và tùy biến: [docs/WORKFLOW.md](../../docs/WORKFLOW.md).

```powershell
py -3 .specify\harness\run_workflow.py run "Mô tả feature"
py -3 .specify\harness\run_workflow.py resume <run_id> --approve review-spec
```

Workflow không tự tạo issue trên Jira/GitHub và không tự mở PR. Những thao tác có tác động ra ngoài vẫn đi qua flow agent để người dùng duyệt trước.
