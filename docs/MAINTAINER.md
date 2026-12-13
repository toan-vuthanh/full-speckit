# Duy trì và phát hành bundle

[English](MAINTAINER.en.md) | **Tiếng Việt**

## Chính sách version

- Bundle dùng Semantic Versioning.
- Patch: sửa script hoặc tài liệu, không đổi profile behavior.
- Minor: thêm extension/profile hoặc thay đổi hook không breaking.
- Major: thay đổi quy trình, cấu trúc config hoặc yêu cầu CLI.

## Quy trình nâng cấp extension

Dùng `upgrade-bundle.ps1` ở thư mục gốc bundle (cần `git` và mạng):

1. Kiểm tra, chưa ghi gì: `.\upgrade-bundle.ps1`. Script đọc tag mới của Spec Kit CLI và từng extension, rồi báo trạng thái:
   `upgrade` (an toàn), `breaking` (bỏ skill mà agent/harness còn gọi), `major` (đổi major, hoặc đổi minor khi major = 0), `blocked`, `held`.
2. Review changelog, license, quyền truy cập file/network và hook mới của các bản `major`/`breaking`.
3. Áp dụng bản an toàn: `.\upgrade-bundle.ps1 -Apply` (có thể giới hạn bằng `-Only core,bugfix`).
   Script sao lưu `extensions.lock.json`, `prerequisites.lock.json`, `bundle.yml`, `bundles/*/bundle.yml`, `VERSION`, `README*.md`, `THIRD_PARTY_NOTICES.md`, `docs/*.md`, `docs/*.docx` vào thư mục temp của hệ thống (`speckit-upgrade-backup/<yyyyMMdd-HHmmss>-<id>/`, nằm ngoài bundle), chụp lại các mirror có thay đổi, ghi pin mới (tag, `commit`, `contentSha256`), cập nhật version Spec Kit trong tài liệu (kể cả file `.docx`) rồi chạy `checks/validate-bundle.ps1`. Nếu có lỗi, hoặc lần chạy bị ngắt giữa chừng, các file được khôi phục từ bản sao lưu.
   Khi catalog báo repository của một extension đã chuyển chỗ, script chỉ báo; truyền `-AcceptRepositoryMove <id>` sau khi đã kiểm tra chủ sở hữu mới.
4. Bản `major` cần cờ rõ ràng: `-AllowMajor`; bản `breaking` cần `-AllowBreaking`; vừa major vừa breaking cần cả hai.
   Ví dụ: `.\upgrade-bundle.ps1 -Only core -Apply -AllowMajor`. Sau đó sửa agent/harness theo mục "Agents/flows/harness follow-up" mà script in ra.
5. Khi chỉ cần đọc lại danh sách skill của pin hiện tại: `.\upgrade-bundle.ps1 -RefreshSkills`.
6. Cài bundle vào một project sandbox bằng `install.ps1 -Force`, chạy `checks/validate-install.ps1`, một greenfield scenario, một brownfield scenario, một Jira scenario và một lần `specify workflow run full-speckit-delivery`.
7. So sánh token report và quality findings với baseline.
8. Version bundle được script tự tăng (major khi yêu cầu CLI đổi, ngược lại minor); dùng `-BundleVersion` để ghi đè. Tạo release zip, ghi release notes (script in bản nháp). Khi version Spec Kit CLI thay đổi, build lại payload với `-RefreshRequirements` / `--refresh-requirements` (tạo lại `requirements/offline-*.txt`). Sau đó làm theo quy trình phát hành bên dưới.

### Lock pin những gì

Mỗi entry không bundled trong `extensions.lock.json` có tag (`ref`) và `commit` mà tag đó trỏ tới; installer và script build từ chối bản clone có HEAD khác (tag có thể bị dời). Entry có `source` hoặc `mirror` còn có `contentSha256`, hash các file của thư mục (CRLF tính như LF, bỏ qua `.git`/`__pycache__`/`.DS_Store`; xem `lib/tree_hash.py`, `Get-TreeSha256` trong `lib/manifest.ps1`). `checks/validate-bundle.ps1` tính lại hash này cho mọi thư mục vendored và mirror. Sau khi sửa một extension patch trong `vendor/extensions/`, cập nhật hash bằng `python lib/tree_hash.py vendor/extensions/<id>`.

Version Spec Kit tối thiểu của installer lấy từ `specifyCli.minimumVersion` trong `prerequisites.lock.json`; không ghi cứng trong script.

## Workflow, overlay và preset

- Mỗi profile có bundle native `bundles/<profile>/bundle.yml`: extension của profile, preset `full-speckit-governance` (trừ `lean-delivery`), workflow `full-speckit-delivery` và workflow đi kèm CLI (`bugfix`, `assess`). Overlay `bundles/<profile>/overlays/` chèn lệnh extension vào trước slot của workflow.
- Sửa `workflows/full-speckit-delivery/` (kể cả `check_artifacts.py`) hoặc preset thì tăng version trong `workflow.yml`/`preset.yml` **và** pin tương ứng trong cả 5 `bundles/*/bundle.yml`. Installer so pin với registry của project để biết cần cài lại hay không.
- Logic cài bundle nằm ở ba chỗ, giữ đồng bộ: `Install-ProfileBundle` trong `install.ps1`, `lib/profile_bundle.py` (`install.sh`, `checks/validate-install.sh`) và phần bundle trong `checks/validate-install.ps1`.
- `checks/validate-bundle.ps1` kiểm tra: id/version của từng bundle, extension khớp profile và lock, preset/workflow tồn tại đúng version, mọi lệnh mà workflow và overlay gọi thuộc core hoặc extension của **cùng profile**, overlay chỉ trỏ tới step có thật và không trùng id. Workflow đi kèm CLI được kiểm tra khi tìm thấy `core_pack` của Spec Kit CLI qua `uv tool dir`.
- Trước khi phát hành, chạy thử `run_workflow.py run` trên project sandbox theo [WORKFLOW.md](WORKFLOW.md), ít nhất tới gate `review-spec`, với từng integration cần hỗ trợ.
- Launcher `harness/run_workflow.py` dựng cờ cho CLI của agent (`SPECKIT_INTEGRATION_*_EXTRA_ARGS`). Khi nâng Spec Kit, Claude Code, Codex hoặc Copilot CLI, kiểm tra lại các cờ `--settings`/`--setting-sources`, `--sandbox`, `--allow-tool`/`--deny-tool` và biến `SPECKIT_COPILOT_ALLOW_ALL_TOOLS` vẫn còn hiệu lực.

## Fleet và công cụ vòng đời

- `tools/trace.py`, `tools/ops.py`, `tools/env_check.py` được installer chép vào `.specify/full-speckit/` của project, kèm stamp `install.json`. `tools/templates/project-memory.md` chỉ được chép khi project chưa có bộ nhớ. Sửa các công cụ này thì chạy `python -m unittest discover -s tests`.
- Sau khi phát hành bản mới, chạy `python tools/fleet.py scan <thư mục dự án>` để biết project nào còn bản cũ, rồi `python tools/fleet.py upgrade <project>` (thêm `--dry-run` để xem lệnh trước). Chi tiết: [LIFECYCLE.md](LIFECYCLE.md#5-fleet-maintainer).

## Quy trình phát hành

Chỉ build release từ một checkout sạch, đã commit: cả hai script build chỉ lấy các file git đang theo dõi (cộng `vendor/offline*`), nên file chưa track hoặc bị ignore như `.env` không bao giờ lọt vào zip.

1. Cập nhật `VERSION`, `CHANGELOG.md` và, nếu đổi pin, chạy `upgrade-bundle.ps1` như trên.
2. Commit, rồi gắn tag: `git tag -a v<version> -m "Full Speckit <version>"`.
3. Trên Windows: `.\build-offline-bundle.ps1` (hoặc `-PackageOnly` khi pin payload không đổi).
   Trên Mac: `bash build-offline-bundle.sh` (hoặc `--package-only`).
   Cả hai từ chối build khi cây làm việc còn thay đổi; `-AllowDirty` / `--allow-dirty` chỉ dùng để thử local, không bao giờ cho bản release.
4. Cài từng zip trên một máy sạch (`bootstrap.* --offline`), rồi chạy `checks/validate-install.*`.
5. Phát hành các zip kèm file `.sha256` và release notes lấy từ `CHANGELOG.md`.

Không bao giờ đưa file secret, `.env`, token, `.upgrade-backup/` hoặc dữ liệu khách hàng vào repository: thứ gì được commit thì thứ đó được phát hành.

## Offline bundle

- `vendor/mirror/extensions/` (đã commit): snapshot nguyên bản của các extension không phải bản patch, được tham chiếu qua `mirror` trong `extensions.lock.json`. Ngoại lệ: `doctor` và `orchestrator` có `onlineOnly` (upstream không có file license nên không được phân phối lại); installer luôn clone tag, cài `--offline` sẽ bỏ qua chúng kèm cảnh báo. Xem [vendor/README.md](../vendor/README.md).
- `.\build-offline-bundle.ps1` (cần Internet): tải uv/Python/wheel đã pin theo block `offline` trong `prerequisites.lock.json` vào `vendor/offline/` (gitignored), ghi `SHA256SUMS.txt`, rồi đóng gói zip vào `dist/`.
  `-RefreshMirrors` chụp lại toàn bộ mirror; `-SkipZip` chỉ build payload.
- `.\build-offline-bundle.ps1 -PackageOnly` (không cần mạng): kiểm tra `vendor/offline` còn khớp `SHA256SUMS.txt`, chạy `checks/validate-bundle.ps1`, rồi đóng gói payload hiện có thành `dist/full-speckit-offline-<version>-win_amd64.zip` kèm file `.sha256`. Dùng khi chỉ đổi script, tài liệu, agent, workflow mà không đổi pin uv/Python/Spec Kit.
- Zip chứa các file git đang theo dõi (cộng mirror vừa làm mới và payload), không bao giờ có `.git`, `dist`, `.upgrade-backup`, `.install-cache`, cache Python hay `.DS_Store`. `SHA256SUMS.txt` bao phủ toàn bộ payload, kể cả cây CPython (trừ `__pycache__` và `*.pdb`).
- Sau khi `upgrade-bundle.ps1` nâng version một extension: xoá mirror của nó rồi chạy `build-offline-bundle.ps1` để chụp lại tag mới.
- Đổi `specifyCli.version` hoặc `offline.*` thì phải build lại zip.
- macOS: `bash build-offline-bundle.sh` (chạy trên Mac có Internet) tải uv, Python standalone và wheel cho cả `arm64` và `x86_64` theo block `offlineMacos` trong `prerequisites.lock.json` vào `vendor/offline-macos/` (gitignored), ghi `SHA256SUMS.txt`, thử cài `specify-cli` offline, rồi đóng gói `dist/full-speckit-offline-<version>-macos-all.zip`. Tuỳ chọn: `--arch arm64|x86_64`, `--refresh-mirrors`, `--skip-zip`, `--package-only` (không cần mạng), `--include-windows` (gộp cả payload Windows vào zip).
- Build payload Windows từ Mac/Linux: `bash build-offline-bundle.sh --platform windows` (cùng layout `vendor/offline` với `build-offline-bundle.ps1`, tạo `dist/full-speckit-offline-<version>-win_amd64.zip`). Sau đó script kiểm tra wheelhouse resolve được `specify-cli` offline cho Windows.
- Wheel lấy từ `requirements/offline-<platform>.txt` (đã commit, mỗi pin có `--hash`), tải với `--require-hashes`. `--refresh-requirements` / `-RefreshRequirements` tạo lại các file này bằng `uv pip compile --python-platform --generate-hashes` (cần sau khi nâng Spec Kit CLI; hãy review diff). File nén uv và CPython cho Windows được đối chiếu với file SHA-256 công bố kèm theo; trên macOS, `uv python install` kiểm tra CPython theo checksum có sẵn trong uv.
- Linux không có payload offline: trên Linux dùng cài online (`bootstrap.sh` không có `--offline`).
- Mỗi zip chỉ chứa payload của nền tảng mình: zip Windows bỏ `vendor/offline-macos`, zip macOS bỏ `vendor/offline`.
