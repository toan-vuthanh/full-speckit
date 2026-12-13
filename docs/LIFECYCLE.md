# Vòng đời sau spec: truy vết, vận hành, bài học và fleet

[English](LIFECYCLE.en.md) | **Tiếng Việt**

Full Speckit cài thêm vào mỗi project các công cụ khép vòng SDLC:

| Thành phần | Vị trí trong project | Dùng để |
|---|---|---|
| `trace.py` | `.specify/full-speckit/` | Truy vết requirement → task → test → commit, phát hiện drift, xuất evidence |
| `ops.py` | `.specify/full-speckit/` | Biến alert/log/ticket thành bug report đã che secret và chạy workflow `bugfix`; viết retro cho feature |
| `env_check.py` | `.specify/full-speckit/` | Kiểm tra môi trường: project có git repository (thiếu là lỗi); Python mà Spec Kit dùng có PyYAML; hook Write/Edit của plugin Claude Code có `timeout` quá 60 giây, hoặc (`--probe`) không xong trong 3 giây. Installer chạy nó sau validate, orchestrator chạy mỗi phiên |
| Bộ nhớ dự án | `.specify/memory/project-memory.md` | Quyết định, quy ước, lỗi agent hay mắc, bài học. Agent đọc trước khi làm và ghi thêm khi người dùng đồng ý |
| Stamp | `.specify/full-speckit/install.json` | Version, profile, agent đã cài; `tools/fleet.py` của maintainer đọc file này |

Cần Python 3.8+. Ví dụ dưới đây dùng `python`; trên Windows có thể thay bằng `py -3`. Agent không được sửa `.specify/full-speckit/` (policy `protect-agent-config`). Installer ghi đè công cụ khi cài lại nhưng không ghi đè bộ nhớ dự án.

## 1. Truy vết và drift

### Quy ước ID

Preset `full-speckit-governance` và quy tắc chung của agent đã yêu cầu các quy ước sau:

| Nơi | Quy ước | Ví dụ |
|---|---|---|
| `spec.md` | Requirement có ID ổn định | `- **FR-001**: ...`, `- **SC-001**: ...` (nhận cả `NFR-###`) |
| `tasks.md` | Task ghi ID requirement nó đáp ứng | `- [x] T012 [US1] API đăng nhập (FR-001, FR-003)` |
| Test | Ghi ID requirement kèm số feature | `def test_login_rejects_empty():  # 001:FR-003` |
| Commit | Ghi số feature và task ID | `001 T012: thêm API đăng nhập` |

Project chỉ có một feature thì test ghi `FR-003` là đủ. Có nhiều feature thì dùng dạng `001:FR-003` (nhận cả `001/FR-003`, `001-FR-003`), hoặc đặt số/tên feature trong đường dẫn hay nội dung file test.

### Lệnh

```powershell
python .specify/full-speckit/trace.py check                 # mọi feature
python .specify/full-speckit/trace.py check --feature 001   # một feature
python .specify/full-speckit/trace.py build                 # .specify/trace/trace.json + bảng <feature>.md
python .specify/full-speckit/trace.py evidence 001-login    # .specify/trace/evidence/001-login.md
```

| Quy tắc | Mức | Ý nghĩa |
|---|---|---|
| `requirement-uncovered` | error | FR/NFR không được task nào nhắc tới |
| `unknown-requirement` | error | Task nhắc tới ID không có trong spec |
| `requirement-untested` | warning (`--strict`: error) | Feature đã có task xong nhưng FR chưa có test nào ghi ID |
| `tasks-stale` | warning | `spec.md` được commit sau `tasks.md`: chạy lại tasks/analyze |
| `code-without-spec` | warning (`--strict`: error) | Với `--base`: code đổi so với nhánh gốc mà không đổi gì trong `specs/` |
| `spec-without-tests` | warning | Với `--base`: `spec.md` đổi nhưng không test nào đổi |
| `task-without-commit` | info | Task xong nhưng không commit nào ghi task ID |
| `no-tasks`, `no-requirements` | info / warning | Feature mới ở giai đoạn spec, hoặc spec chưa có ID |

`check` trả mã 1 khi có `error`. Flow agent chạy lệnh này trước gate cuối.

**Evidence bundle** gồm: bảng truy vết, các finding, mọi workflow run của feature với kết quả từng gate (paused, approve, reject), và danh sách artifact. File này dùng cho audit hoặc nghiệm thu với khách hàng.

### Chạy trong CI

Chép [ci/github/speckit-trace.yml](../ci/github/speckit-trace.yml) vào `.github/workflows/` của project. Mỗi pull request sẽ chạy `trace.py check --base origin/<nhánh gốc> --strict` và đính kèm evidence của các feature thay đổi làm artifact. CI khác (Azure DevOps, GitLab) dùng cùng lệnh, với điều kiện checkout đủ lịch sử (`fetch-depth: 0`).

## 2. Bộ nhớ dự án

`.specify/memory/project-memory.md` có bốn mục: **Quyết định kiến trúc** (một dòng mỗi quyết định, trỏ tới ADR ở `docs/adr/`), **Quy ước**, **Lỗi agent hay mắc**, **Bài học**.

- Mọi flow/role agent đọc file này trước khi viết spec, lập plan, phân rã task hoặc implement.
- Agent đề xuất bài học khi người dùng sửa cùng một lỗi lần thứ hai, khi gate bị reject, hoặc khi chốt quy ước mới. Bài học chỉ được ghi vào file khi người dùng đồng ý; agent không xóa dòng cũ.
- Team rà soát định kỳ: bài học đã ổn định thì chuyển thành quy tắc trong constitution và xóa khỏi bộ nhớ.

**Index codebase (tùy chọn).** Với codebase lớn, đăng ký một MCP server dạng code graph hoặc code search cho agent CLI, rồi ghi vào mục **Quy ước** khi nào nên dùng, ví dụ: "Dùng MCP `<tên>` để tìm symbol, caller và phạm vi ảnh hưởng trước khi grep." Như vậy `ripple`, `brownfield` và bước implement tra cứu nhanh và chính xác hơn. Bundle không cài sẵn server nào, vì lựa chọn phụ thuộc chính sách dữ liệu của khách hàng.

## 3. Phản hồi từ vận hành

Alert, log lỗi hoặc ticket support được chuyển thành bug report rồi đi qua workflow `bugfix` có gate (mọi profile đều có extension `bug` và workflow `bugfix`, trừ khi cài với `-SkipWorkflows`):

```powershell
python .specify/full-speckit/ops.py intake .\alert.log --title "Đăng nhập trả 500 sau khi deploy" --source alert
Get-Content .\ticket.txt | python .specify/full-speckit/ops.py intake - --title "Không xuất được báo cáo" --source ticket
```

- Kết quả ghi vào `.specify/intake/<thời gian>-<slug>.md`, gồm tiêu đề, nguồn, phần trích log (300 dòng cuối) và hướng dẫn cho agent đánh giá.
- Trước khi ghi, công cụ che: password/token/API key, header `Authorization`, JWT, khóa AWS, token GitHub/Slack/OpenAI, mật khẩu trong URL, email và dãy số dài như số thẻ. Việc che dựa trên mẫu nhận dạng, nên vẫn cần đọc lại bug report trước khi commit.
- Công cụ in lệnh chạy workflow `bugfix` qua launcher của harness (worktree riêng, có gate `review-assessment` trước khi sửa code). Lệnh này chép báo cáo vào worktree (`--include`), nên không cần commit trước; thêm `--run` để chạy ngay. Việc che dữ liệu nhạy cảm chạy trên toàn bộ đầu vào trước khi cắt còn 300 dòng cuối, và tên file, tên branch được tạo từ tiêu đề đã che.

Ticket Jira vẫn đi qua flow `speckit-flow-jira-support`. `intake` dùng cho nguồn không có tích hợp sẵn, như alert của hệ thống giám sát, log hoặc email.

## 4. Retro sau mỗi feature

```powershell
python .specify/full-speckit/ops.py retro 001
python .specify/full-speckit/ops.py retro 001 --save-lessons
```

Retro ghi `.specify/retro/<feature>.md`, gồm:

- **Số liệu:** requirement có test, task xong, số workflow run, số gate bị reject, bước thất bại, thời gian từng bước agent, số lần dùng tool theo agent (lấy từ nhật ký harness).
- **Drift:** các finding của `trace.py check`.
- **Đề xuất cải tiến** theo quy tắc. Ví dụ: FR thiếu test thì đề xuất thêm quy tắc test vào constitution; gate bị reject thì ghi lý do; bước agent quá 15 phút thì đề xuất chia nhỏ; bước `check-*` thất bại thì xem lại quyền.

`--save-lessons` thêm các đề xuất vào mục **Bài học** của bộ nhớ dự án. Đề xuất chỉ là gợi ý: người quyết định điều gì thành quy tắc.

## 5. Fleet (maintainer)

Chạy từ bundle có version cần triển khai:

```powershell
python tools/fleet.py scan C:\working C:\customers --depth 3
python tools/fleet.py upgrade C:\working\customer-a C:\working\customer-b --offline
python tools/fleet.py upgrade C:\working\customer-a --dry-run
```

- **`scan`** liệt kê các project có stamp, kèm version (dấu `*` là cũ hơn bundle), profile, agent, lần chạy workflow gần nhất, số lỗi trace và các khóa đã tùy biến trong `overrides.json`. Lệnh trả mã 1 khi có project cũ hơn bundle, nên chạy định kỳ được.
- **`upgrade`** chạy lại installer của bundle với profile, agent và các cờ `-SkipAgents`/`-SkipWorkflows` đã ghi trong stamp, kèm `-Force`. `overrides.json`, bộ nhớ dự án và file của project được giữ nguyên. Sau khi nâng cấp, commit thay đổi trong project.

Project cài từ bản 4.0.0 trở về trước chưa có stamp. Cài lại một lần bằng `install.ps1`/`install.sh` để `fleet` nhận ra.
