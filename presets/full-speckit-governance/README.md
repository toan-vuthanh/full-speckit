# Full Speckit Governance preset

Preset này nối thêm (strategy `append`) các mục governance vào template của Spec Kit core:

| Template | Mục được nối thêm |
|---|---|
| `spec-template` | Bảng truy vết yêu cầu (FR-### → nguồn → kịch bản nghiệm thu → bằng chứng), Definition of Ready |
| `plan-template` | Bảng phủ yêu cầu theo thiết kế, quality gate của giai đoạn plan |
| `tasks-template` | Quy ước ghi FR-### trong task, Definition of Done (dạng danh sách review, không phải task) |

Installer cài preset này với priority `20` cho các profile `new-project`, `brownfield-maintenance`, `jira-support` và `full-governed`. Profile `lean-delivery` không dùng preset này.

Số priority nhỏ hơn được ưu tiên cao hơn. Vì vậy một preset riêng của dự án dùng `replace` ở priority mặc định `10` sẽ thay hẳn template, và phần nối thêm của preset này không còn hiệu lực.

Kiểm tra trong dự án đã cài:

```powershell
specify preset list
specify preset resolve spec-template
```

Gỡ bỏ: `specify preset remove full-speckit-governance`.
