# Bundle `full-speckit-lean-delivery`

Bundle native của Spec Kit cho profile **lean-delivery**: thay đổi nhỏ, quy trình tối giản.

| Thành phần | Nội dung |
|---|---|
| Extension | 7 extension của profile, pin theo `extensions.lock.json` |
| Preset | Không dùng preset governance |
| Workflow | `full-speckit-delivery` 1.1.0 (của bundle), `bugfix` 1.0.1 (đi kèm Spec Kit CLI) |
| Overlay | `overlays/full-speckit-delivery.yml`: verify, QA, PR description |
| MCP | Không bắt buộc |

`install.ps1` và `install.sh` cài bundle này sau khi cài extension: workflow riêng được cài từ thư mục starter, overlay được thêm bằng `specify workflow overlay add`, rồi `specify bundle install <thư mục này> --offline` ghi nhận bundle và cài workflow đi kèm CLI.

Bỏ qua bước này bằng `-SkipWorkflows` / `--skip-workflows`. `checks/validate-install` kiểm tra preset, workflow, overlay và bản ghi bundle; cách chạy workflow: [docs/WORKFLOW.md](../../docs/WORKFLOW.md).
