-- Quầy bán theo bàn: tin huỷ món / huỷ đơn / gọi món báo cho Giám đốc VÀ mọi người đang trong ca của quầy đó.
-- "Trong ca" = người mở ca + người đã bấm "Vào bán chung" (hoặc đã ghi / huỷ món) trong ca đang mở. Kết ca thì thôi báo.
-- Người vừa bấm không tự nhận tin của mình. Tin đếm két thiếu/dư vẫn chỉ Giám đốc nhận.
-- Chạy SAU 202701021020. Chỉ thêm bảng và thay 2 hàm nội bộ, không đổi tham số hàm nào.
begin;
set local lock_timeout = '10s';

create table if not exists public.pos_ca_nguoi (
  shift_id uuid not null references public.pos_shifts(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  vao_luc timestamptz not null default now(),
  primary key (shift_id, profile_id)
);
alter table public.pos_ca_nguoi enable row level security;
revoke all on public.pos_ca_nguoi from public, anon, authenticated;  -- chỉ hàm bên dưới được đọc / ghi

-- App gọi khi nhân viên bấm "Vào bán chung". Gọi lại nhiều lần không sao.
create or replace function public.pos_vao_ban_chung(p_shift uuid)
returns boolean language plpgsql security definer set search_path = public as $$
declare v_store text;
begin
  select store_location into v_store from public.pos_shifts where id = p_shift and status = 'open';
  if v_store is null then return false; end if;
  perform public.pos__ban_kiem(v_store);
  insert into public.pos_ca_nguoi(shift_id, profile_id) values (p_shift, auth.uid()) on conflict do nothing;
  return true;
end $$;
revoke all on function public.pos_vao_ban_chung(uuid) from public, anon;
grant execute on function public.pos_vao_ban_chung(uuid) to authenticated;

-- Báo mọi người đang trong ca của quầy có đơn này, trừ người vừa bấm và Giám đốc (Giám đốc đã có tin riêng).
create or replace function public.pos__bao_trong_ca(p_key text, p_title text, p_body text, p_don uuid, p_severity text, p_url text)
returns void language plpgsql security definer set search_path = public as $$
declare r record; v_store text;
begin
  select store_location into v_store from public.pos_don_ban where id = p_don;
  if v_store is null then return; end if;
  insert into public.pos_ca_nguoi(shift_id, profile_id)
    select s.id, p.id from public.pos_shifts s join public.profiles p on p.id = auth.uid()
    where s.store_location = v_store and s.status = 'open' on conflict do nothing;
  for r in select p.id from public.profiles p
    where coalesce(p.approved, false) and p.active is not false and p.id is distinct from auth.uid()
      and not (p.role = 'owner' or coalesce(p.extra_roles, '{}') && array['owner']
        or exists (select 1 from public.pos_giam_doc g where g.profile_id = p.id))
      and exists (select 1 from public.pos_shifts s where s.store_location = v_store and s.status = 'open'
        and (s.opened_by = p.id or exists (select 1 from public.pos_ca_nguoi n where n.shift_id = s.id and n.profile_id = p.id))) loop
    insert into public.notifications(event_key, recipient_profile_id, notification_type, severity, sound_key,
      title, body, entity_type, entity_id, deep_link)
    values (p_key || ':' || r.id, r.id, 'pos_ban_hang', p_severity, 'ting', p_title, p_body, 'pos', p_don, '/?mockup=ban-hang')
    on conflict (event_key) do nothing;
    if found then
      begin
        perform public.notify_push(p_title, p_body, p_url, r.id);
      exception when others then raise warning 'day tin trong ca loi: %', sqlerrm;
      end;
    end if;
  end loop;
exception when others then raise warning 'bao trong ca loi: %', sqlerrm;  -- báo hỏng thì vẫn ghi / huỷ món được
end $$;
revoke all on function public.pos__bao_trong_ca(text, text, text, uuid, text, text) from public, anon, authenticated;

create or replace function public.pos__bao_sep_gap(p_key text, p_title text, p_body text, p_entity uuid, p_severity text default 'warning')
returns void language plpgsql security definer set search_path = public as $$
declare r record;
begin
  perform public.pos__bao_sep(p_key, p_title, p_body, p_entity, p_severity);
  for r in select recipient_profile_id as id from public.notifications
      where event_key in (select p_key || ':' || p.id from public.profiles p) and recipient_profile_id is distinct from auth.uid() loop
    begin
      perform public.notify_push(p_title, p_body, '/?mockup=ban-hang', r.id);
    exception when others then raise warning 'pos bao gap loi: %', sqlerrm;
    end;
  end loop;
  if p_key like 'pos-huy-mon:%' or p_key like 'pos-huy-don:%' then
    perform public.pos__bao_trong_ca(p_key, p_title, p_body, p_entity, p_severity, '/?mockup=ban-hang');
  end if;
end $$;

create or replace function public.pos__bao_goi_mon(p_don uuid, p_khoa text, p_title text, p_body text)
returns void language plpgsql security definer set search_path = public as $$
declare r record; v_url text := '/?mockup=ban-hang&don=' || p_don;
begin
  for r in select p.id from public.profiles p
    where coalesce(p.approved, false) and p.active is not false and p.id is distinct from auth.uid()
      and (p.role = 'owner' or coalesce(p.extra_roles, '{}') && array['owner']
        or exists (select 1 from public.pos_giam_doc g where g.profile_id = p.id)) loop
    insert into public.notifications(event_key, recipient_profile_id, notification_type, severity, sound_key,
      title, body, entity_type, entity_id, deep_link)
    values ('pos-goi-mon:' || p_khoa || ':' || r.id, r.id, 'pos_ban_hang', 'info', 'ting', p_title, p_body, 'pos', p_don, '/?mockup=ban-hang')
    on conflict (event_key) do nothing;
    if found then
      begin
        perform public.notify_push(p_title, p_body, v_url, r.id);
      exception when others then raise warning 'day tin goi mon loi: %', sqlerrm;
      end;
    end if;
  end loop;
  perform public.pos__bao_trong_ca('pos-goi-mon:' || p_khoa, p_title, p_body, p_don, 'info', v_url);
end $$;

insert into public.migration_runs(migration_key, status, finished_at, notes)
values ('202701021030_bao_ca_nguoi_trong_ca_ban_theo_ban', 'completed', now(), 'Huỷ món / gọi món báo cả người đang trong ca.')
on conflict (migration_key) do update set status = 'completed', finished_at = now(), notes = excluded.notes;
commit;

select migration_key, status from public.migration_runs
where migration_key in ('202701021020_bao_giam_doc_khi_goi_mon_theo_ban', '202701021030_bao_ca_nguoi_trong_ca_ban_theo_ban') order by 1;
