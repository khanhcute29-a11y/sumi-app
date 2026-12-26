-- BÁN TẠI QUẦY — nút bật / tắt quyền bán hàng cho từng nhân viên (Giám đốc yêu cầu 26/12/2026).
--
-- Trước đây danh sách người được bán (feature_flags 'pos_ban_hang_that'.allowed_profile_ids) phải sửa tay bằng SQL.
--  • pos_bat_ban_hang(người, bật?): CHỈ vai trò chính 'owner' gọi được. Có ghi nhật ký.
--  • Khoá luôn đường sửa thẳng cờ này: admin / trợ lý GĐ vốn có quyền sửa feature_flags, giờ riêng cờ bán hàng thì không.
--  • Tắt là database chặn thật: không vào ca mới, không ra hoá đơn mới — kể cả máy đang mở sẵn màn bán.
--    Vẫn cho: kết ca đang mở (đếm két bàn giao) và gửi nốt hoá đơn đã bán lúc MẤT MẠNG (tiền đã thu, không được mất).
-- Chỉ THÊM hàm + trigger; không đổi danh sách người đang được bán.
begin;
set local lock_timeout = '10s';

create or replace function public.pos__la_chu()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
    where p.id = auth.uid() and p.role = 'owner' and p.approved is true and p.active is not false)
$$;

create or replace function public.pos__duoc_ban()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select f.enabled and (f.rollout_percentage = 100 or auth.uid() = any(f.allowed_profile_ids))
    from public.feature_flags f where f.key = 'pos_ban_hang_that'), false)
$$;

create or replace function public.pos_bat_ban_hang(p_profile uuid, p_bat boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_p public.profiles; v_f public.feature_flags; v_cu boolean; v_ca record;
begin
  if not public.pos__la_chu() then raise exception 'Chỉ Giám đốc bật / tắt được quyền bán hàng'; end if;
  if p_bat is null then raise exception 'Thiếu lựa chọn bật hay tắt'; end if;
  select * into v_p from public.profiles where id = p_profile;
  if v_p.id is null then raise exception 'Không tìm thấy nhân viên này'; end if;
  if p_bat and (v_p.approved is not true or v_p.active is false) then
    raise exception 'Tài khoản này chưa duyệt hoặc đã khoá — không bật bán hàng được';
  end if;
  select * into v_f from public.feature_flags where key = 'pos_ban_hang_that' for update;
  if v_f.key is null or not v_f.enabled then raise exception 'Bán hàng tại quầy đang tắt cho cả tiệm'; end if;
  if v_f.rollout_percentage = 100 then raise exception 'Bán hàng đang mở cho tất cả mọi người nên không bật / tắt riêng được'; end if;

  v_cu := p_profile = any(coalesce(v_f.allowed_profile_ids, '{}'));
  if v_cu is distinct from p_bat then
    update public.feature_flags set allowed_profile_ids = case when p_bat
        then array_append(coalesce(allowed_profile_ids, '{}'), p_profile)
        else array_remove(allowed_profile_ids, p_profile) end
      where key = 'pos_ban_hang_that';
    perform public.pos__ghi_nhat_ky(null, case when p_bat then 'bat_ban_hang' else 'tat_ban_hang' end,
      p_profile::text, jsonb_build_object('nhan_vien', v_p.full_name));
  end if;
  select s.code, s.store_location into v_ca from public.pos_shifts s
    where s.opened_by = p_profile and s.status = 'open' limit 1;
  return jsonb_build_object('bat', p_bat, 'ca_dang_mo', v_ca.code, 'quay', v_ca.store_location);
end $$;

-- auth.uid() null = SQL Editor / cron: không chặn.
create or replace function public.pos__khoa_co_ban_hang()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.pos__la_chu()
    and ((tg_op <> 'INSERT' and old.key = 'pos_ban_hang_that') or (tg_op <> 'DELETE' and new.key = 'pos_ban_hang_that')) then
    raise exception 'Chỉ Giám đốc bật / tắt được quyền bán hàng';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
drop trigger if exists pos_khoa_co_ban_hang on public.feature_flags;
create trigger pos_khoa_co_ban_hang before insert or update or delete on public.feature_flags
  for each row execute function public.pos__khoa_co_ban_hang();

create or replace function public.pos__chan_chua_bat_ban()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or public.pos__duoc_ban() then return new; end if;
  if tg_table_name = 'pos_invoices' and coalesce((to_jsonb(new)->>'offline')::boolean, false) then return new; end if;
  raise exception 'Tài khoản của bạn đang tắt quyền bán hàng — báo Giám đốc bật lại. Nếu đang mở ca, bấm Kết ca để bàn giao két.';
end $$;
drop trigger if exists pos_chan_chua_bat_ban on public.pos_invoices;
create trigger pos_chan_chua_bat_ban before insert on public.pos_invoices
  for each row execute function public.pos__chan_chua_bat_ban();
drop trigger if exists pos_chan_chua_bat_ban on public.pos_shifts;
create trigger pos_chan_chua_bat_ban before insert on public.pos_shifts
  for each row execute function public.pos__chan_chua_bat_ban();

revoke all on function public.pos__la_chu(), public.pos__duoc_ban(), public.pos__khoa_co_ban_hang(),
  public.pos__chan_chua_bat_ban() from public, anon, authenticated;
revoke all on function public.pos_bat_ban_hang(uuid, boolean) from public, anon;
grant execute on function public.pos_bat_ban_hang(uuid, boolean) to authenticated;

insert into public.migration_runs(migration_key, status, finished_at, notes)
values ('202612261000_ban_hang_quay_nut_bat_tat_nhan_vien', 'completed', now(),
  'Bán tại quầy: chỉ Giám đốc (role owner) bật/tắt quyền bán từng nhân viên; tắt là database chặn vào ca mới + hoá đơn mới.')
on conflict (migration_key) do update set status = 'completed', finished_at = now(), notes = excluded.notes;

commit;
