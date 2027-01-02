# Kiểm tra database Bán hàng tại quầy (không cần Supabase)

Chạy toàn bộ migration `202611141000_ban_hang_quay_that.sql` trên Postgres giả lập (PGlite) rồi
đi qua các luồng: bán, gửi trùng khi mất mạng, sửa giá, giảm giá vượt mức + duyệt, ghi nợ, thu nợ,
huỷ, chuyển khoản, xuất huỷ, kiểm kho, bếp giao/quầy nhận, kết ca, báo cáo, phân quyền đọc/ghi.

```bash
mkdir -p /tmp/pgtest && cd /tmp/pgtest && npm i @electric-sql/pglite@0.2.17
node <repo>/supabase/tests/ban_hang_quay/kich_ban.mjs <repo>/supabase/tests/ban_hang_quay/khung_gia_lap.sql <repo>/supabase/migrations/202611141000_ban_hang_quay_that.sql <repo>/supabase/migrations/202611141010_ban_hang_quay_mat_mang_va_thu_don.sql <repo>/supabase/migrations/202611141020_ban_hang_quay_giao_don_dat.sql <repo>/supabase/migrations/202611151000_ban_hang_quay_lo_hsd.sql <repo>/supabase/migrations/202611151010_ban_hang_quay_doanh_so_nhan_vien.sql <repo>/supabase/migrations/202611161000_ban_hang_quay_hang_kiotviet_va_quay_vp41.sql
```

`khung_gia_lap.sql` chỉ dựng các bảng tối thiểu (profiles, products, finished_goods_stock…) để chạy thử — KHÔNG chạy trên database thật.

## Thử GIAO DIỆN chạy thật mà không đụng database thật

`thu_giao_dien.jsx` chạy màn Bán tại quầy ở chế độ thật trên PGlite (Postgres chạy ngay trong trình duyệt).
Mọi `supabase.rpc` / `supabase.from` bị chuyển vào PGlite; ghi thẳng bảng bị chặn; ảnh không tải lên thật.
Chỉ ĐỌC sản phẩm + khách thật (60 món, 50 khách) để có dữ liệu giống thật.

1. Tạo thư mục `.thu-that/` ở gốc repo (đừng commit), chép vào:
   - `node_modules/@electric-sql/pglite/dist` → `.thu-that/pglite`
   - `khung_gia_lap.sql` + `them_cho_giao_dien.sql` (nối lại) → `.thu-that/stub.sql`
   - `thu_giao_dien.jsx` → `.thu-that/harness.jsx`
2. `npm run dev`, đăng nhập, mở `/?mockup=ban-hang`.
3. Console trình duyệt:
   `const m = await import('/.thu-that/harness.jsx'); await m.chay({ vaiTro: 'sale' }); m.troGiup();`
   (`vaiTro`: `sale` = nhân viên, `admin` = quản lý, `owner` = giám đốc). `window.__q(sql)` đọc PGlite;
   `window.__la(uid, sql)` chạy 1 câu dưới tên người khác (VD quản lý `…0a2` bấm duyệt).

Thử thêm nút bật / tắt quyền bán từng nhân viên: đặt biến `SQL_NUT_BAN=<repo>/supabase/migrations/202612261000_ban_hang_quay_nut_bat_tat_nhan_vien.sql`
trước lệnh `node` ở trên (đừng đưa file này vào danh sách tham số — nó chạy cuối vì từ đó database chặn người chưa bật).
Thêm `SQL_NUT_BAN_2=<repo>/supabase/migrations/202612261010_ban_hang_quay_chi_1_nguoi_bat_tat.sql` để thử phần chỉ 1 Giám đốc chính được bật / tắt.
Thêm `SQL_KHOA_QUAY=<repo>/supabase/migrations/202612261020_khoa_chi_nhanh_dang_dong.sql` để thử khoá chi nhánh đang đóng cửa.
Thêm `SQL_MON_VP41=<repo>/supabase/migrations/202612281000_mon_an_quay_vp41.sql` để thử quầy Vĩnh Phú 41 bán món ăn.
Thêm `SQL_GD_KHOI_ANH=<repo>/supabase/migrations/202612281010_giam_doc_ban_khong_can_anh.sql` để thử Giám đốc thanh toán không cần ảnh.

Thử bán theo bàn (Võ Kí Mì Gia · Vĩnh Phú 41): chép `ban_theo_ban.mjs` vào thư mục pgtest rồi chạy `node ban_theo_ban.mjs <repo>` → `ALL OK`.
