-- Bán tại quầy: Giám đốc thanh toán KHÔNG cần ảnh bán hàng. Nhân viên / Quản lý vẫn bắt buộc như cũ.
-- Chỉ sửa đúng 1 câu kiểm tra trong hàm pos_ban đang chạy, mọi phần khác giữ nguyên.
-- Không thấy đúng 1 câu cần sửa thì dừng, không đổi gì. Chạy lại nhiều lần không sao.
begin;
set local lock_timeout = '10s';

do $sua$
declare
  v_ham text := pg_get_functiondef('public.pos_ban(jsonb)'::regprocedure);
  v_cu constant text := 'if v_anh is null then raise exception';
  v_moi constant text := 'if v_anh is null and v_cap is distinct from ''gd'' then raise exception';
begin
  if position(v_moi in v_ham) > 0 then return; end if;
  if (length(v_ham) - length(replace(v_ham, v_cu, ''))) / length(v_cu) <> 1 then
    raise exception 'Hàm pos_ban khác bản đã biết — chưa đổi gì cả';
  end if;
  execute replace(v_ham, v_cu, v_moi);
end $sua$;

insert into public.migration_runs(migration_key, status, finished_at, notes)
values ('202612281010_giam_doc_ban_khong_can_anh', 'completed', now(),
  'Bán tại quầy: Giám đốc thanh toán không cần ảnh; nhân viên / quản lý vẫn bắt buộc.')
on conflict (migration_key) do update set status = 'completed', finished_at = now(), notes = excluded.notes;

commit;

-- Kết quả phải là: true
select position('v_cap is distinct from ''gd'' then raise exception' in pg_get_functiondef('public.pos_ban(jsonb)'::regprocedure)) > 0 as giam_doc_khoi_anh;
