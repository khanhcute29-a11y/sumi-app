-- BÁN TẠI QUẦY — chỉ ĐÚNG 1 tài khoản Giám đốc chính bật / tắt được quyền bán hàng (Giám đốc chốt 26/12/2026).
-- Tiệm có nhiều tài khoản vai trò owner; các tài khoản owner khác không thấy nút và database cũng chặn.
-- Người được giao = tài khoản owner lập đầu tiên, ghi 1 lần vào pos_nguoi_bat_ban (sau này đổi thì sửa bảng bằng SQL Editor).
-- Chạy SAU 202612261000. Không đổi danh sách người đang được bán.
begin;
set local lock_timeout = '10s';

create table if not exists public.pos_nguoi_bat_ban (
  profile_id uuid primary key references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.pos_nguoi_bat_ban enable row level security;
revoke all on public.pos_nguoi_bat_ban from public, anon, authenticated;

insert into public.pos_nguoi_bat_ban(profile_id)
select p.id from public.profiles p
where p.role = 'owner' and p.approved is true and p.active is not false
  and not exists (select 1 from public.pos_nguoi_bat_ban)
order by p.created_at limit 1;

create or replace function public.pos__la_chu()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p join public.pos_nguoi_bat_ban n on n.profile_id = p.id
    where p.id = auth.uid() and p.role = 'owner' and p.approved is true and p.active is not false)
$$;
revoke all on function public.pos__la_chu() from public, anon, authenticated;

-- Màn Nhân Viên hỏi để biết có hiện nút không.
create or replace function public.pos_duoc_bat_ban()
returns boolean language sql stable security definer set search_path = public as $$
  select public.pos__la_chu()
$$;
revoke all on function public.pos_duoc_bat_ban() from public, anon;
grant execute on function public.pos_duoc_bat_ban() to authenticated;

do $$ begin
  if (select count(*) from public.pos_nguoi_bat_ban) <> 1 then
    raise exception 'Phải có đúng 1 người được bật / tắt bán hàng — chưa đổi gì cả';
  end if;
end $$;

insert into public.migration_runs(migration_key, status, finished_at, notes)
values ('202612261010_ban_hang_quay_chi_1_nguoi_bat_tat', 'completed', now(),
  'Bán tại quầy: chỉ 1 tài khoản Giám đốc chính (pos_nguoi_bat_ban) bật/tắt được quyền bán của nhân viên.')
on conflict (migration_key) do update set status = 'completed', finished_at = now(), notes = excluded.notes;

commit;

-- Kết quả hiện ra phải là đúng tên Giám đốc chính:
select p.full_name as nguoi_duoc_bat_tat from public.pos_nguoi_bat_ban n join public.profiles p on p.id = n.profile_id;
