-- Thông báo về điện thoại: một máy đổi tài khoản thì đăng ký nhận tin phải chuyển theo tài khoản đang đăng nhập.
-- Trước đây máy đã đăng ký cho tài khoản A, sau đó đăng nhập B thì dòng cũ của A không đổi được (B không có quyền sửa
-- dòng của A) → B không bao giờ nhận tin trên máy đó.
-- Cách sửa: lúc app đăng ký lại, bỏ dòng cũ của đúng máy đó trước khi ghi dòng mới. Không đổi app, không đổi quyền đọc.
-- Ghi dòng mới vẫn phải đúng tài khoản của mình (quyền cũ giữ nguyên); sai thì cả việc bỏ dòng cũ cũng không xảy ra.
begin;
set local lock_timeout = '10s';

create or replace function public.push__may_doi_tai_khoan()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  delete from public.push_subscriptions where endpoint = new.endpoint;
  return new;
end $$;
revoke all on function public.push__may_doi_tai_khoan() from public, anon, authenticated;

drop trigger if exists push_may_doi_tai_khoan on public.push_subscriptions;
create trigger push_may_doi_tai_khoan before insert on public.push_subscriptions
  for each row execute function public.push__may_doi_tai_khoan();

insert into public.migration_runs(migration_key, status, finished_at, notes)
values ('202701021010_dang_ky_thong_bao_theo_tai_khoan_dang_dung', 'completed', now(),
  'Máy đổi tài khoản thì đăng ký thông báo đẩy chuyển theo tài khoản đang đăng nhập.')
on conflict (migration_key) do update set status = 'completed', finished_at = now(), notes = excluded.notes;
commit;
