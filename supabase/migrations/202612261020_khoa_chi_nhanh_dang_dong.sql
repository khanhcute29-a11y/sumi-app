-- KHOÁ CHI NHÁNH ĐANG ĐÓNG CỬA (Giám đốc chốt 26/12/2026: Quốc Lộ 13 tạm đóng, khi nào báo mới mở lại).
-- Khoá = không vào ca, không ra hoá đơn mới, không giao / chuyển bánh tới quầy đó; app tự ẩn quầy khỏi các ô chọn.
-- KHÔNG đụng: số liệu cũ, đơn khách, và điểm chấm công GPS (bộ phận giao hàng đang dùng điểm Quốc lộ 13).
-- MỞ LẠI (không cần cập nhật app), chạy đúng 1 dòng:
--   update public.pos_settings set dong_cua = false where store_location = 'Quốc Lộ 13';
begin;
set local lock_timeout = '10s';

alter table public.pos_settings add column if not exists dong_cua boolean not null default false;

create or replace function public.pos__quay_dong(p_store text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.pos_settings where store_location = p_store and dong_cua)
$$;

create or replace function public.pos__chan_quay_dong()
returns trigger language plpgsql security definer set search_path = public as $$
declare v jsonb := to_jsonb(new); v_dong text;
begin
  -- Hoá đơn đã bán lúc mất mạng (trước khi khoá) vẫn phải gửi lên được.
  if tg_table_name = 'pos_invoices' and coalesce((v->>'offline')::boolean, false) then return new; end if;
  if tg_table_name = 'pos_stock_docs' then
    -- Chỉ chặn hàng ĐI VÀO quầy đóng; kiểm kho / xuất huỷ / chuyển bánh ra khỏi đó vẫn làm được.
    if public.pos__quay_dong(v->>'to_store') then v_dong := v->>'to_store';
    elsif v->>'doc_type' in ('bep_giao', 'nhan_chuyen') and public.pos__quay_dong(v->>'store_location') then v_dong := v->>'store_location';
    end if;
  elsif public.pos__quay_dong(v->>'store_location') then v_dong := v->>'store_location';
  end if;
  if v_dong is not null then
    raise exception 'Chi nhánh % đang đóng cửa — chọn chi nhánh khác. Cần mở lại thì báo Giám đốc.', v_dong;
  end if;
  return new;
end $$;

drop trigger if exists pos_chan_quay_dong on public.pos_shifts;
create trigger pos_chan_quay_dong before insert on public.pos_shifts
  for each row execute function public.pos__chan_quay_dong();
drop trigger if exists pos_chan_quay_dong on public.pos_invoices;
create trigger pos_chan_quay_dong before insert on public.pos_invoices
  for each row execute function public.pos__chan_quay_dong();
drop trigger if exists pos_chan_quay_dong on public.pos_stock_docs;
create trigger pos_chan_quay_dong before insert on public.pos_stock_docs
  for each row execute function public.pos__chan_quay_dong();

-- App hỏi để ẩn quầy đang đóng (nhân viên tạo đơn / kho không đọc được pos_settings nên cần hàm riêng).
create or replace function public.pos_quay_dang_dong()
returns text[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(store_location order by store_location), '{}') from public.pos_settings where dong_cua
$$;

revoke all on function public.pos__quay_dong(text), public.pos__chan_quay_dong() from public, anon, authenticated;
revoke all on function public.pos_quay_dang_dong() from public, anon;
grant execute on function public.pos_quay_dang_dong() to authenticated;

do $$ begin
  if exists (select 1 from public.pos_shifts where store_location = 'Quốc Lộ 13' and status = 'open') then
    raise exception 'Quốc Lộ 13 còn ca đang mở — kết ca trước rồi chạy lại';
  end if;
  update public.pos_settings set dong_cua = true where store_location = 'Quốc Lộ 13';
  if not found then raise exception 'Không thấy quầy Quốc Lộ 13 — chưa đổi gì cả'; end if;
end $$;

insert into public.migration_runs(migration_key, status, finished_at, notes)
values ('202612261020_khoa_chi_nhanh_dang_dong', 'completed', now(),
  'Cột pos_settings.dong_cua + chặn vào ca / hoá đơn / hàng vào quầy đang đóng. Khoá Quốc Lộ 13.')
on conflict (migration_key) do update set status = 'completed', finished_at = now(), notes = excluded.notes;

commit;

select store_location as chi_nhanh, case when dong_cua then 'ĐANG KHOÁ' else 'đang mở' end as trang_thai from public.pos_settings order by 1;
