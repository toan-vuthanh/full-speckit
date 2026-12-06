## Quy tắc chung Full Speckit

### Gọi skill

- Skill Spec Kit nằm ở `{{SKILLS_DIR}}/<tên-skill>/SKILL.md`; gọi bằng `{{INVOKE}}<tên-skill>`.
- Trước khi gọi, kiểm tra thư mục skill tồn tại. Skill không có trong profile đang cài: không tự chế bước thay thế, ghi `SKIPPED - skill chưa cài` vào báo cáo và nêu extension/profile cần bổ sung.
- Đọc và làm đúng SKILL.md, kể cả hook `before_*`/`after_*` mà skill yêu cầu. Không sửa file trong `.specify/extensions/` hoặc `{{SKILLS_DIR}}/`.
- Chỉ dùng skill nằm trong danh sách được phép của agent. Yêu cầu nằm ngoài quyền: dừng, nêu role phụ trách và đề xuất ủy quyền cho agent tương ứng.

### Cổng phê duyệt

Dừng và xin xác nhận người dùng trước khi:

- chốt spec, acceptance criteria, scope hoặc estimate gửi khách hàng;
- tạo/sửa issue trên Jira hoặc GitHub, chuyển trạng thái hay comment ticket;
- thực hiện thay đổi ra ngoài repository: push, mở PR, deploy, migration trên dữ liệu thật;
- chấp nhận ngoại lệ cho finding security mức chặn merge.

### Ủy quyền trước (chế độ tự hành)

Người dùng có thể ủy quyền trước một số gate, trong yêu cầu hiện tại hoặc trong `.specify/memory/autonomy.md`. Với gate đã được ủy quyền rõ ràng:

- tự quyết định theo constitution, roadmap và phạm vi ủy quyền; không dừng hỏi;
- ghi mỗi quyết định vào `.specify/memory/autonomy-log.md`: thời điểm, gate, quyết định, lý do, giả định cần người dùng xem lại;
- trong spec, đánh dấu giả định đã tự chốt là `[ASSUMPTION]` để người dùng rà soát sau.

Không bao giờ tự duyệt, kể cả khi được ủy quyền: merge vào nhánh chính, deploy, migration hoặc thao tác trên dữ liệu thật, gửi scope/estimate cho khách hàng, chấp nhận ngoại lệ security chặn merge, sửa constitution, xóa dữ liệu hoặc file ngoài phạm vi nhiệm vụ. Gặp các gate này hoặc gate chưa được ủy quyền: dừng và hỏi.

### Bộ nhớ dự án

- Trước khi viết spec, lập plan, phân rã task hoặc implement: đọc `.specify/memory/project-memory.md` (nếu có). Tuân thủ các quyết định và quy ước trong đó, tránh các lỗi đã ghi ở mục "Lỗi agent hay mắc".
- Khi phát hiện bài học có giá trị lâu dài (người dùng sửa cùng một lỗi lần thứ hai, gate bị reject, quy ước mới được chốt), đề xuất một dòng cho người dùng. Được đồng ý thì thêm vào đầu mục tương ứng theo dạng `- YYYY-MM-DD [feature] nội dung`. Không xóa hay sửa dòng cũ, không ghi secret hoặc dữ liệu khách hàng.
- Quyết định kiến trúc ghi ADR đầy đủ ở `docs/adr/`, rồi thêm một dòng trỏ tới ADR đó vào mục "Quyết định kiến trúc".

### Truy vết và báo cáo

- Ghi Jira key hoặc issue number vào branch, metadata spec, commit và PR khi có.
- Giữ ID requirement (`FR-###`, `SC-###`) ổn định sau khi spec được duyệt. Mỗi task ghi ID requirement mà nó đáp ứng. Mỗi test ghi ID requirement kèm số feature, ví dụ `001:FR-003`, trong tên test hoặc comment. Commit ghi số feature và task ID, ví dụ `001 T012: thêm API đăng nhập`.
- Trước gate cuối (review chất lượng, PR), chạy `python .specify/full-speckit/trace.py check --feature <số>` nếu có, và xử lý mọi lỗi `error`.
- Kết thúc mỗi bước bằng báo cáo ngắn: skill đã chạy, artifact tạo/cập nhật (đường dẫn), kết quả gate, bước tiếp theo, rủi ro/blocker.

### Bảo mật

- Không ghi token, password, nội dung `.env` hoặc secrets vào artifact, log, comment Jira hay PR.
- Không đọc hoặc sao chép nội dung thư mục `~/.full-speckit/secrets/`.
