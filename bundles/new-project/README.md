# Bundle `full-speckit-new-project`

Bundle native của Spec Kit cho profile **new-project**: dự án mới, có kiến trúc, security review và theo dõi bằng GitHub.

| Thành phần | Nội dung |
|---|---|
| Extension | 18 extension của profile, pin theo `extensions.lock.json` |
| Preset | `full-speckit-governance` 1.0.0, priority 20, strategy `append` |
| Workflow | `full-speckit-delivery` 1.1.0 (của bundle), `bugfix` 1.0.1 và `assess` 1.0.0 (đi kèm Spec Kit CLI) |
| Overlay | `overlays/full-speckit-delivery.yml`: scope estimate, security review plan/tasks/branch, ci-guard, verify, QA, PR description |
| MCP | `github` (extension `github`) |

`install.ps1` và `install.sh` cài bundle này sau khi cài extension: preset và workflow riêng được cài từ thư mục starter, overlay được thêm bằng `specify workflow overlay add`, rồi `specify bundle install <thư mục này> --offline` ghi nhận bundle và cài workflow đi kèm CLI.

Bỏ qua bước này bằng `-SkipWorkflows` / `--skip-workflows`. `checks/validate-install` kiểm tra preset, workflow, overlay và bản ghi bundle; cách chạy workflow: [docs/WORKFLOW.md](../../docs/WORKFLOW.md).
