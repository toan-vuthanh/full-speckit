# Workflow `full-speckit-delivery`

[English](WORKFLOW.en.md) | **Tiếng Việt**

Workflow native của Spec Kit (CLI 1.4.5 trở lên) đưa một feature từ spec tới delivery. Engine của Spec Kit chạy từng bước, gọi CLI của agent ở chế độ không tương tác và **dừng ở các gate để người duyệt**. Gate là bước của engine nên agent không tự vượt qua được như khi gate chỉ được ghi trong prompt.

Workflow và flow agent bổ sung cho nhau:

| | Workflow `full-speckit-delivery` | Flow agent (`speckit-flow-<profile>`) |
|---|---|---|
| Ai điều phối | Engine của Spec Kit, chuỗi bước cố định | Agent, linh hoạt theo tình huống |
| Gate | Bắt buộc, duyệt bằng verdict | Agent hỏi trong hội thoại |
| Hợp với | Feature theo chuẩn, cần quy trình lặp lại và có bằng chứng | Việc mơ hồ, brownfield, bug, cần trao đổi nhiều |
| Thao tác ra ngoài (Jira, GitHub, PR) | Không làm | Làm sau khi người dùng duyệt |

## Thành phần được cài

Installer (`install.ps1`, `install.sh`) cài bundle của profile từ `bundles/<profile>/` sau khi cài extension:

| Thành phần | Nội dung |
|---|---|
| Workflow `full-speckit-delivery` 1.1.0 | Chuỗi bước và gate bên dưới (thư mục `workflows/` của starter) |
| Overlay `full-speckit-profile` | Chèn lệnh extension của profile vào trước các slot (`bundles/<profile>/overlays/`) |
| Preset `full-speckit-governance` 1.0.0 | Thêm truy vết requirement, Definition of Ready, quality gate và Definition of Done vào template spec/plan/tasks (mọi profile trừ `lean-delivery`) |
| Workflow `bugfix`, `assess` | Đi kèm Spec Kit CLI, cài qua `specify bundle install --offline` |

Bỏ qua bằng `-SkipWorkflows` / `--skip-workflows`. Kiểm tra lại bằng `checks/validate-install.ps1` hoặc `checks/validate-install.sh`.

## Các bước

```text
specify → check-spec → [post-specify] → gate review-spec
→ plan → check-plan → [post-plan] → gate review-plan
→ tasks → analyze → check-tasks → [post-tasks] → gate review-tasks
→ implement → check-implement → [post-implement] → gate review-quality
→ [delivery]
```

- `[...]` là slot. Slot trống được bỏ qua (trạng thái `skipped`).
- `check-*` là bước shell chạy `check_artifacts.py`: dừng run nếu agent không tạo ra `spec.md`, `plan.md`, `tasks.md` hoặc chưa đánh dấu task nào xong. Lý do: engine chỉ nhìn exit code, mà agent bị từ chối quyền vẫn thoát 0. Bước này cần Python 3.8+ (`python3`, `py -3` hoặc `python`).

Bước overlay chèn theo profile:

| Profile | Trước `post-specify` | Trước `post-plan` | Trước `post-tasks` | Trước `post-implement` | Trước `delivery` |
|---|---|---|---|---|---|
| `lean-delivery` | | | | verify, QA | PR description |
| `new-project` | scope estimate | security review plan | security review tasks, ci-guard check | verify, QA, security review branch | PR description, ci-guard report |
| `brownfield-maintenance`, `jira-support`, `full-governed` | scope estimate | security review plan | security review tasks, ci-guard check | verify, QA, ripple scan, security review branch | PR description, ci-guard report |

Xem danh sách bước thực tế sau khi áp overlay:

```powershell
specify workflow resolve full-speckit-delivery
```

## Chạy (khuyến nghị): qua harness

Mỗi bước gọi CLI của agent ở chế độ không tương tác, nên **không có ai bấm duyệt quyền**. Launcher `.specify/harness/run_workflow.py` lo việc cấp quyền đúng mức và cách ly:

- tạo **git worktree và branch riêng** (`speckit/<tên>-<thời gian>`, ở `../<project>-worktrees/`), checkout đang làm việc không bị đụng tới;
- nạp **policy của harness** vào CLI của agent: Claude Code dùng hook harness và settings riêng cho workflow, Codex chạy sandbox `workspace-write`, Copilot tắt `--yolo` và chỉ được ghi file và chạy shell trong thư mục làm việc;
- chặn các lệnh nguy hiểm (`git push`, `git reset --hard`...) và ghi ra ngoài project;
- cấp stdin bằng pipe rỗng để gate luôn dừng ở trạng thái `paused`.

Worktree chỉ chứa file đã commit, nên **commit các file Full Speckit sinh ra** (`.specify/`, thư mục agent/skill) trước lần chạy đầu. Launcher báo rõ nếu còn thiếu.

```powershell
py -3 .specify\harness\run_workflow.py run "Mô tả feature"
```

```bash
python3 .specify/harness/run_workflow.py run "Mô tả feature"
```

Tùy chọn: `--name <tên-ngắn>` đặt tên branch, `--in-place` chạy ngay trong checkout hiện tại, `--interactive` duyệt gate ngay trong terminal, `--dry-run` chỉ in các lệnh sẽ chạy, `-i KEY=VALUE` truyền thêm input. `--include <đường dẫn>` chép một file chưa commit của project (ví dụ báo cáo intake) vào worktree.

Input `integration` mặc định `auto`, dùng agent đã cài cho project. CLI của agent (`claude`, `codex` hoặc `copilot`) phải có trên PATH và đã đăng nhập. Chính sách (worktree, mạng, lệnh bị chặn) cấu hình trong `workflowRuns` của harness: xem [HARNESS.md](HARNESS.md#6-workflow-chạy-dưới-harness).

## Gate và resume

Run dừng ở mỗi gate với trạng thái `paused` và in `run_id`. Duyệt artifact **trong worktree** (đường dẫn được in ra), rồi tiếp tục. Launcher tự tìm worktree chứa run:

```powershell
py -3 .specify\harness\run_workflow.py resume <run_id> --approve review-spec
py -3 .specify\harness\run_workflow.py resume <run_id> --reject review-plan
```

Xem trạng thái: `specify workflow status` trong thư mục worktree.

Mỗi lần `resume` chạy tiếp tới gate kế tiếp và dừng lại. Verdict của gate đã qua không cần truyền lại.

| Gate | Input verdict | Duyệt gì |
|---|---|---|
| `review-spec` | `review_spec_verdict` | `spec.md`: requirement, acceptance scenario, Definition of Ready |
| `review-plan` | `review_plan_verdict` | `plan.md` và kết quả review sau plan |
| `review-tasks` | `review_tasks_verdict` | `tasks.md` và báo cáo analyze; xử lý finding CRITICAL trước |
| `review-quality` | `review_quality_verdict` | Bằng chứng verify, QA, security trước khi chuẩn bị delivery |

`reject` dừng hẳn run (`aborted`); sửa artifact rồi chạy run mới.

Khi một bước thất bại (ví dụ `check-spec` báo thiếu `spec.md`), run ở trạng thái `failed`. Khắc phục nguyên nhân (quyền, hook, lỗi agent) rồi `run_workflow.py resume <run_id>` để chạy lại từ bước đó.

Khi xong: đẩy branch và mở PR từ worktree (agent không được `git push`), sau đó `git worktree remove <đường dẫn>`. Muốn bỏ kết quả: `git worktree remove --force <đường dẫn>` và `git branch -D <branch>`.

`python3 .specify/harness/run_workflow.py cleanup` xóa các worktree và branch của những lần chạy đã merge vào branch hiện tại, không còn thay đổi chưa commit hay lần chạy chưa xong; các worktree khác được liệt kê kèm lý do giữ lại (`--dry-run` để xem trước, `--force` để xóa luôn).

## Chạy thủ công (không qua launcher)

Dùng khi cần chạy `specify workflow` trực tiếp, ví dụ trong CI đã có container riêng. In biến môi trường của policy rồi đặt vào phiên terminal:

```powershell
py -3 .specify\harness\run_workflow.py env | Invoke-Expression
'' | specify workflow run full-speckit-delivery -i spec="Mô tả feature"
'' | specify workflow resume <run_id> -i review_spec_verdict=approve
```

```bash
eval "$(python3 .specify/harness/run_workflow.py env)"
echo | specify workflow run full-speckit-delivery -i spec="Mô tả feature"
echo | specify workflow resume <run_id> -i review_spec_verdict=approve
```

Không có harness (cài với `-SkipAgents`) thì tự đặt biến, chỉ trong phiên terminal chạy workflow:

| Agent | Mặc định của Spec Kit | Thiết lập tối thiểu |
|---|---|---|
| Claude Code | `claude -p`, không duyệt được quyền | `SPECKIT_INTEGRATION_CLAUDE_EXTRA_ARGS="--permission-mode acceptEdits --allowedTools PowerShell"` (macOS/Linux: `Bash`) |
| Codex | `codex exec`, sandbox mặc định của Codex | `SPECKIT_INTEGRATION_CODEX_EXTRA_ARGS="--sandbox workspace-write"` |
| GitHub Copilot | `copilot -p --yolo`, **toàn quyền** | `SPECKIT_COPILOT_ALLOW_ALL_TOOLS=0` và `SPECKIT_INTEGRATION_COPILOT_EXTRA_ARGS="--allow-tool=write --allow-tool=shell"` |

Lưu ý:

- Claude Code chỉ chấp nhận quy tắc `PowerShell` trơn (mọi lệnh PowerShell). Quy tắc theo tiền tố như `PowerShell(.specify/scripts/powershell/*)` không khớp với lệnh gọi script `& ...ps1`.
- Hook hoặc plugin cấp user của agent CLI vẫn chạy nếu không có `--setting-sources project,local` (launcher đã thêm cờ này cho Claude Code).

> **Quan trọng:** gate coi EOF trên stdin là **reject**, và trên Windows `NUL` được báo là terminal. Vì vậy chạy với stdin là `NUL` hoặc `/dev/null` (tác vụ nền, Task Scheduler, một số CI runner) sẽ làm gate tự reject và run bị `aborted`. Luôn dùng pipe rỗng; launcher đã làm việc này.

## Tùy biến cho dự án

Overlay của profile chỉ chèn bước, không lấp slot. Dự án có thể thêm overlay riêng để lấp slot hoặc thay bước, với priority khác:

```yaml
# .specify/workflows/overlays/full-speckit-delivery/project.yml
id: "project"
extends: "full-speckit-delivery"
priority: 20
enabled: true
edits:
  - replace: delivery
    step:
      id: delivery
      command: speckit.github.pr
      integration: "{{ inputs.integration }}"
```

```powershell
specify workflow overlay add .\project-overlay.yml --priority 20
specify workflow resolve full-speckit-delivery
```

Không sửa trực tiếp `.specify/workflows/full-speckit-delivery/` hay overlay `full-speckit-profile`: installer ghi đè khi cài lại.

## Xử lý sự cố

| Triệu chứng | Nguyên nhân / cách xử lý |
|---|---|
| `check-spec` báo thiếu `.specify/feature.json` hoặc `spec.md` | Agent bị từ chối quyền hoặc bị hook chặn. Đọc output của bước `specify`; nếu chạy thủ công, dùng launcher hoặc `run_workflow.py env`, rồi `resume` |
| Gate bị `reject` dù không ai chọn, run `aborted` | stdin là `NUL`/`/dev/null` hoặc đã đóng; chạy lại với pipe rỗng (`'' \|` hoặc `echo \|`) |
| `Workflow 'full-speckit-delivery' not found` | Cài với `-SkipWorkflows` hoặc bản cũ; chạy lại installer |
| Bước extension báo command không tồn tại | Overlay của profile khác profile đã cài; chạy lại installer với đúng `-Profile` |
| `Workflow failed: [WinError 5] Access is denied ... state.json` | Engine của Spec Kit không ghi được trạng thái vì Windows tạm khóa file (antivirus quét file vừa ghi), và không thử lại. Launcher tự sửa run: nếu engine đã kết thúc thì lấy trạng thái trong `log.jsonl`, nếu không thì đánh dấu `failed`. Sau đó chạy `resume <run_id>` để chạy lại từ bước đã lưu cuối cùng. Khi chạy `specify` trực tiếp, run sẽ kẹt ở `running`; khi đó dùng launcher để `resume` |
| Launcher báo `not committed yet` | Worktree chỉ có file đã commit: commit `.specify/` và thư mục agent/skill, hoặc dùng `--in-place` |
| Mọi tool của Claude bị chặn với lỗi harness | Profile `full-governed` chạy failClosed: hook không khởi động được (thiếu Git Bash trên Windows hoặc Python). Cài Git for Windows/Python, hoặc đặt `runtime.failClosedProfiles: []` trong overrides rồi cài lại agent |
| Bước `implement` lỗi khi cài package | `workflowRuns.allowNetwork` đang `false`, hoặc worktree chưa có dependency: cài dependency trong worktree trước, hoặc bật mạng |
| Gate `review-spec` hiện ra mà không có spec | Workflow 1.0.0 không có bước `check-*`; cài lại để lên 1.1.0 |
