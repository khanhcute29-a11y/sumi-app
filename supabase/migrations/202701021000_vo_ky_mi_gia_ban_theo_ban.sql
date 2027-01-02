-- VÕ KÍ MÌ GIA — quán mì trong chi nhánh Vĩnh Phú 41, bán theo bàn (Giám đốc chốt 02/01/2027, mở cửa 06/01).
-- 1. Thực đơn 8 món (chỉ bán ở quầy Vĩnh Phú 41, không trừ kho).
-- 2. Bàn + đơn của bàn dùng chung mọi máy: ai ở quầy cũng thấy, ghi món, tính tiền được.
-- 3. Riêng quầy bật "theo_ban": nhiều người bán chung 1 ca / 1 két. Quầy khác giữ nguyên luật mỗi người 1 ca.
-- Tiền vẫn đi qua đúng hàm pos_ban đang chạy → báo cáo, két, ảnh bắt buộc, giảm giá… y như bán tại quầy.
-- KHÔNG đụng món, hoá đơn, ca, tồn kho đang có. Chạy lại nhiều lần không sao.
begin;
set local lock_timeout = '10s';

-- ───────── 1. Thực đơn ─────────
insert into public.products(pos_code, name, pos_group, price, pos_dich_vu, category, unit, active, pos_quay)
select v.ma, v.ten, 'Võ Kí Mì Gia', v.gia, false, 'khac', 'tô', true, 'Vĩnh Phú 41'
from (values
  ('41VK01', 'Hủ tiếu xá xíu', 29000),
  ('41VK02', 'Hủ tiếu hoành thánh', 29000),
  ('41VK03', 'Hủ tiếu hoành thánh - thịt bằm', 36000),
  ('41VK04', 'Hủ tiếu sủi cảo - xá xíu', 40000),
  ('41VK05', 'Hủ tiếu xí quách', 40000),
  ('41VK06', 'Sủi cảo', 40000),
  ('41VK07', 'Thập cẩm đặc biệt (xương, xá xíu, sủi cảo, thịt bằm)', 48000),
  ('41VK08', 'Hủ tiếu khô đặc biệt', 48000)
) v(ma, ten, gia)
on conflict (pos_code) where pos_code is not null do nothing;

-- ───────── 2. Bảng ─────────
alter table public.pos_settings add column if not exists theo_ban boolean not null default false;

create table if not exists public.pos_ban_an (
  id uuid primary key default gen_random_uuid(),
  store_location text not null references public.pos_settings(store_location),
  ten text not null check (length(btrim(ten)) between 1 and 30),
  khu text,
  thu_tu int not null default 0,
  an boolean not null default false,
  created_at timestamptz not null default now(),
  unique (store_location, ten)
);

create table if not exists public.pos_don_ban (
  id uuid primary key,
  ma text not null unique,
  store_location text not null references public.pos_settings(store_location),
  ban_id uuid references public.pos_ban_an(id),          -- null = khách mang đi
  khach text,
  ghi_chu text,
  trang_thai text not null default 'mo' check (trang_thai in ('mo', 'xong', 'huy', 'gop')),
  gop_vao uuid references public.pos_don_ban(id),
  mo_boi uuid references public.profiles(id) on delete set null,
  mo_boi_ten text,
  created_at timestamptz not null default now(),
  cap_nhat timestamptz not null default now(),
  dong_luc timestamptz,
  dong_boi_ten text,
  ly_do_huy text
);
-- Mỗi bàn chỉ có 1 đơn đang mở: 2 người cùng ghi 1 bàn thì món vào chung 1 đơn.
create unique index if not exists pos_don_ban_1_don_mo on public.pos_don_ban(ban_id) where trang_thai = 'mo' and ban_id is not null;
create index if not exists pos_don_ban_dang_mo on public.pos_don_ban(store_location) where trang_thai = 'mo';

create table if not exists public.pos_don_mon (
  id uuid primary key,
  don_id uuid not null references public.pos_don_ban(id),
  product_id uuid not null references public.products(id),
  ten text not null,
  gia numeric(14,0) not null default 0,                  -- giá lúc ghi món, để xem; lúc tính tiền pos_ban lấy giá database
  sl int not null check (sl between 1 and 200),
  huy_sl int not null default 0 check (huy_sl >= 0),
  da_tra int not null default 0 check (da_tra >= 0),
  ghi_chu text,
  da_ra boolean not null default false,
  ra_boi_ten text,
  huy jsonb not null default '[]',                       -- [{id, sl, ly_do, ten, luc}]
  them_boi uuid references public.profiles(id) on delete set null,
  them_boi_ten text,
  created_at timestamptz not null default now(),
  check (huy_sl + da_tra <= sl)
);
create index if not exists pos_don_mon_don on public.pos_don_mon(don_id);

create table if not exists public.pos_don_tra (          -- hoá đơn nào đã trả cho món nào (trả 1 lần hoặc tách nhiều hoá đơn)
  invoice_id uuid primary key references public.pos_invoices(id),
  don_id uuid not null references public.pos_don_ban(id),
  mon jsonb not null,                                    -- { id món: số lượng }
  da_hoan boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists pos_don_tra_don on public.pos_don_tra(don_id);

alter table public.pos_ban_an enable row level security;
alter table public.pos_don_ban enable row level security;
alter table public.pos_don_mon enable row level security;
alter table public.pos_don_tra enable row level security;
revoke all on public.pos_ban_an, public.pos_don_ban, public.pos_don_mon, public.pos_don_tra from public, anon, authenticated;
grant select on public.pos_ban_an, public.pos_don_ban, public.pos_don_mon, public.pos_don_tra to authenticated;
drop policy if exists pos_ban_an_doc on public.pos_ban_an;
create policy pos_ban_an_doc on public.pos_ban_an for select to authenticated using (public.pos_cap_do() is not null);
drop policy if exists pos_don_ban_doc on public.pos_don_ban;
create policy pos_don_ban_doc on public.pos_don_ban for select to authenticated using (public.pos_cap_do() is not null);
drop policy if exists pos_don_mon_doc on public.pos_don_mon;
create policy pos_don_mon_doc on public.pos_don_mon for select to authenticated using (public.pos_cap_do() is not null);
drop policy if exists pos_don_tra_doc on public.pos_don_tra;
create policy pos_don_tra_doc on public.pos_don_tra for select to authenticated using (public.pos_cap_do() is not null);

-- ───────── 3. Hàm nội bộ ─────────
-- Kiểm người gọi + xếp hàng lần lượt theo quầy (2 máy bấm cùng lúc không giẫm nhau).
create or replace function public.pos__ban_kiem(p_store text)
returns void language plpgsql security definer set search_path = public as $$
declare v_set public.pos_settings;
begin
  if public.pos_cap_do() is null then raise exception 'Tài khoản chưa được duyệt'; end if;
  if not public.pos__duoc_ban() then raise exception 'Tài khoản của bạn đang tắt quyền bán hàng — báo Giám đốc bật lại'; end if;
  select * into v_set from public.pos_settings where store_location = p_store;
  if v_set.store_location is null or not v_set.theo_ban then raise exception 'Quầy này không bán theo bàn'; end if;
  if v_set.dong_cua then raise exception 'Chi nhánh % đang đóng cửa', p_store; end if;
  perform pg_advisory_xact_lock(hashtext('pos_ban_an:' || p_store));
end $$;

create or replace function public.pos__don_mo(p_don uuid)
returns public.pos_don_ban language plpgsql security definer set search_path = public as $$
declare v public.pos_don_ban; v_store text;
begin
  select store_location into v_store from public.pos_don_ban where id = p_don;
  if v_store is null then raise exception 'Không tìm thấy đơn'; end if;
  perform public.pos__ban_kiem(v_store);
  select * into v from public.pos_don_ban where id = p_don for update;
  if v.trang_thai <> 'mo' then
    raise exception 'Đơn này % — tải lại để xem đơn mới nhất', case v.trang_thai when 'huy' then 'đã huỷ' when 'gop' then 'đã gộp sang bàn khác' else 'đã xong' end;
  end if;
  return v;
end $$;

create or replace function public.pos__don_ten(p_don uuid)
returns text language sql stable security definer set search_path = public as $$
  select coalesce(b.ten, 'Mang đi ' || d.ma) from public.pos_don_ban d left join public.pos_ban_an b on b.id = d.ban_id where d.id = p_don
$$;

create or replace function public.pos__don_con_no(p_don uuid)   -- số phần chưa trả tiền
returns int language sql stable security definer set search_path = public as $$
  select coalesce(sum(sl - huy_sl - da_tra), 0)::int from public.pos_don_mon where don_id = p_don
$$;

create or replace function public.pos__don_xem(p_don uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select to_jsonb(d) || jsonb_build_object('mon', coalesce((select jsonb_agg(to_jsonb(m) order by m.created_at, m.id) from public.pos_don_mon m where m.don_id = d.id), '[]'))
  from public.pos_don_ban d where d.id = p_don
$$;

-- ───────── 4. Hàm app gọi ─────────
-- Gửi món: mở đơn mới hoặc ghi thêm vào đơn đang mở. Mỗi món có mã riêng nên gửi lại (mạng chập chờn) không bị ghi đôi.
create or replace function public.pos_don_gui(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_store text := p->>'store'; v_id uuid := (p->>'id')::uuid; v_ban uuid := nullif(p->>'ban_id', '')::uuid;
  v_don public.pos_don_ban; v_m jsonb; v_sp public.products; v_sl int; v_ngay text; v_stt int; v_i int := 0; v_ten text := public.pos_ten_toi();
begin
  perform public.pos__ban_kiem(v_store);
  if v_id is null then raise exception 'Thiếu mã đơn'; end if;
  if jsonb_typeof(p->'mon') is distinct from 'array' or jsonb_array_length(p->'mon') = 0 then raise exception 'Chưa chọn món'; end if;
  if jsonb_array_length(p->'mon') > 100 then raise exception 'Nhiều món quá — chia làm 2 lần gửi'; end if;

  select * into v_don from public.pos_don_ban where id = v_id for update;
  if v_don.id is not null and v_don.store_location <> v_store then raise exception 'Đơn này của quầy khác'; end if;
  -- Gửi lại đúng những món đã ghi rồi → trả đơn hiện tại, không báo lỗi.
  if not exists (select 1 from jsonb_array_elements(p->'mon') x
      where not exists (select 1 from public.pos_don_mon m where m.id = (x->>'id')::uuid)) then
    select don_id into v_id from public.pos_don_mon where id = (p->'mon'->0->>'id')::uuid;
    return public.pos__don_xem(v_id);
  end if;
  if v_don.id is not null and v_don.trang_thai <> 'mo' then
    raise exception 'Đơn này % — mở lại bàn rồi ghi món', case v_don.trang_thai when 'huy' then 'đã huỷ' when 'gop' then 'đã gộp sang bàn khác' else 'đã xong' end;
  end if;
  if v_don.id is null then
    if v_ban is not null then
      if not exists (select 1 from public.pos_ban_an where id = v_ban and store_location = v_store and not an) then raise exception 'Bàn này không còn — tải lại'; end if;
      select * into v_don from public.pos_don_ban where ban_id = v_ban and trang_thai = 'mo' for update;  -- máy khác vừa mở bàn này
    end if;
    if v_don.id is null then
      v_ngay := to_char(now() at time zone 'Asia/Ho_Chi_Minh', 'DDMMYY');
      select coalesce(max(split_part(ma, '-', 2)::int), 0) + 1 into v_stt from public.pos_don_ban where ma like v_ngay || '-%';
      insert into public.pos_don_ban(id, ma, store_location, ban_id, khach, ghi_chu, mo_boi, mo_boi_ten)
      values (v_id, v_ngay || '-' || lpad(v_stt::text, 2, '0'), v_store, v_ban,
        nullif(left(btrim(coalesce(p->>'khach', '')), 80), ''), nullif(left(btrim(coalesce(p->>'ghi_chu', '')), 200), ''), auth.uid(), v_ten)
      returning * into v_don;
    end if;
  end if;

  for v_m in select value from jsonb_array_elements(p->'mon') loop
    v_sl := (v_m->>'sl')::int; v_i := v_i + 1;
    if v_sl is null or v_sl < 1 or v_sl > 200 then raise exception 'Số lượng món không hợp lệ'; end if;
    select * into v_sp from public.products where id = (v_m->>'product_id')::uuid;
    if v_sp.id is null or not v_sp.active or v_sp.pos_an or v_sp.pos_quay is distinct from v_store then
      raise exception 'Món "%" không còn bán ở quầy này — tải lại rồi chọn lại', coalesce(v_sp.name, '?');
    end if;
    insert into public.pos_don_mon(id, don_id, product_id, ten, gia, sl, ghi_chu, them_boi, them_boi_ten, created_at)
    values ((v_m->>'id')::uuid, v_don.id, v_sp.id, v_sp.name, coalesce(v_sp.price, 0), v_sl,
      nullif(left(btrim(coalesce(v_m->>'ghi_chu', '')), 200), ''), auth.uid(), v_ten, clock_timestamp() + v_i * interval '1 millisecond')   -- giữ đúng thứ tự người ghi chọn
    on conflict (id) do nothing;
  end loop;
  update public.pos_don_ban set cap_nhat = now() where id = v_don.id;
  return public.pos__don_xem(v_don.id);
end $$;

-- Đánh dấu món đã bưng ra (hoặc bỏ dấu).
create or replace function public.pos_don_ra_mon(p_don uuid, p_mon uuid[], p_ra boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public.pos__don_mo(p_don);
  update public.pos_don_mon set da_ra = coalesce(p_ra, true), ra_boi_ten = case when coalesce(p_ra, true) then public.pos_ten_toi() end
    where don_id = p_don and id = any(p_mon) and da_ra is distinct from coalesce(p_ra, true);
  update public.pos_don_ban set cap_nhat = now() where id = p_don;
  return public.pos__don_xem(p_don);
end $$;

-- Sửa tên khách / ghi chú đơn; hoặc ghi chú của 1 món (p_mon có giá trị).
create or replace function public.pos_don_ghi_chu(p_don uuid, p_mon uuid, p_ghi_chu text, p_khach text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_g text := nullif(left(btrim(coalesce(p_ghi_chu, '')), 200), '');
begin
  perform public.pos__don_mo(p_don);
  if p_mon is not null then
    update public.pos_don_mon set ghi_chu = v_g where id = p_mon and don_id = p_don;
    if not found then raise exception 'Không tìm thấy món'; end if;
  else
    update public.pos_don_ban set ghi_chu = v_g, khach = nullif(left(btrim(coalesce(p_khach, '')), 80), '') where id = p_don;
  end if;
  update public.pos_don_ban set cap_nhat = now() where id = p_don;
  return public.pos__don_xem(p_don);
end $$;

-- Huỷ món đã ghi: ai cũng huỷ được, bắt buộc ghi lý do, lưu tên + giờ. Món đã trả tiền thì phải huỷ hoá đơn trước.
-- Báo Giám đốc loại cần biết ngay: ghi trong mục thông báo + đẩy về điện thoại kể cả khi tắt app (cùng đường với báo hoá đơn mới).
-- Gửi đẩy lỗi không bao giờ làm hỏng việc đang làm.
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
end $$;
revoke all on function public.pos__bao_sep_gap(text, text, text, uuid, text) from public, anon, authenticated;

create or replace function public.pos_don_huy_mon(p_don uuid, p_mon uuid, p_sl int, p_ly_do text, p_khoa uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_m public.pos_don_mon; v_ly text := left(btrim(coalesce(p_ly_do, '')), 200); v_d public.pos_don_ban;
begin
  v_d := public.pos__don_mo(p_don);
  select * into v_m from public.pos_don_mon where id = p_mon and don_id = p_don for update;
  if v_m.id is null then raise exception 'Không tìm thấy món'; end if;
  if v_m.huy @> jsonb_build_array(jsonb_build_object('id', p_khoa)) then return public.pos__don_xem(p_don); end if;  -- bấm / gửi lại
  if length(v_ly) < 2 then raise exception 'Ghi lý do huỷ món'; end if;
  if p_sl is null or p_sl < 1 then raise exception 'Số lượng huỷ không hợp lệ'; end if;
  if p_sl > v_m.sl - v_m.huy_sl - v_m.da_tra then
    raise exception 'Món này chỉ còn % phần chưa trả tiền — phần đã trả thì huỷ hoá đơn trước', v_m.sl - v_m.huy_sl - v_m.da_tra;
  end if;
  update public.pos_don_mon set huy_sl = huy_sl + p_sl,
    huy = huy || jsonb_build_object('id', p_khoa, 'sl', p_sl, 'ly_do', v_ly, 'ten', public.pos_ten_toi(), 'luc', now(), 'da_ra', v_m.da_ra) where id = p_mon;
  update public.pos_don_ban set cap_nhat = now() where id = p_don;
  perform public.pos__ghi_nhat_ky(v_d.store_location, 'huy_mon_ban', v_d.ma, jsonb_build_object('ban', public.pos__don_ten(p_don),
    'mon', v_m.ten, 'sl', p_sl, 'gia', v_m.gia, 'da_ra', v_m.da_ra, 'ly_do', v_ly));
  -- Bấm nhầm sửa ngay (chưa ra món, trong 2 phút) thì chỉ ghi lại; còn lại báo Giám đốc liền.
  if v_m.da_ra or v_m.created_at < now() - interval '2 minutes' then
    perform public.pos__bao_sep_gap('pos-huy-mon:' || p_khoa,
      '⚠️ Huỷ món ' || case when v_m.da_ra then 'ĐÃ RA ' else '' end || to_char(p_sl * v_m.gia, 'FM999G999G990') || 'đ — ' || v_d.store_location,
      public.pos_ten_toi() || ' huỷ ' || p_sl || ' ' || v_m.ten || ' · ' || public.pos__don_ten(p_don) || ' (đơn ' || v_d.ma || '). Lý do: ' || v_ly,
      p_don, 'warning');
  end if;
  return public.pos__don_xem(p_don);
end $$;

-- Chuyển bàn; bàn kia đang có khách thì phải bấm đồng ý gộp (p_gop). p_ban null = đổi thành mang đi.
create or replace function public.pos_don_chuyen(p_don uuid, p_ban uuid, p_gop boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_d public.pos_don_ban; v_k public.pos_don_ban; v_tu text; v_b public.pos_ban_an;
begin
  v_d := public.pos__don_mo(p_don);
  v_tu := public.pos__don_ten(p_don);
  if v_d.ban_id is not distinct from p_ban then return public.pos__don_xem(p_don); end if;
  if p_ban is not null then
    select * into v_b from public.pos_ban_an where id = p_ban and store_location = v_d.store_location and not an;
    if v_b.id is null then raise exception 'Bàn này không còn — tải lại'; end if;
    select * into v_k from public.pos_don_ban where ban_id = p_ban and trang_thai = 'mo' for update;
  end if;
  if v_k.id is not null then
    if not coalesce(p_gop, false) then raise exception '% vừa có khách — bấm gộp nếu muốn gộp 2 bàn', v_b.ten; end if;
    update public.pos_don_mon set don_id = v_k.id where don_id = p_don;
    update public.pos_don_tra set don_id = v_k.id where don_id = p_don;
    update public.pos_don_ban set trang_thai = 'gop', gop_vao = v_k.id, dong_luc = now(), dong_boi_ten = public.pos_ten_toi() where id = p_don;
    update public.pos_don_ban set cap_nhat = now(), khach = coalesce(khach, v_d.khach),
      ghi_chu = nullif(left(concat_ws(' · ', ghi_chu, v_d.ghi_chu), 200), '') where id = v_k.id;
    perform public.pos__ghi_nhat_ky(v_d.store_location, 'gop_ban', v_d.ma, jsonb_build_object('tu', v_tu, 'vao', v_b.ten, 'don', v_k.ma));
    return public.pos__don_xem(v_k.id);
  end if;
  update public.pos_don_ban set ban_id = p_ban, cap_nhat = now() where id = p_don;
  perform public.pos__ghi_nhat_ky(v_d.store_location, 'chuyen_ban', v_d.ma, jsonb_build_object('tu', v_tu, 'sang', coalesce(v_b.ten, 'Mang đi')));
  return public.pos__don_xem(p_don);
end $$;

-- Trả bàn (khách đã trả hết tiền). Còn món chưa trả tiền thì không cho.
create or replace function public.pos_don_dong(p_don uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.pos_don_ban;
begin
  select * into v from public.pos_don_ban where id = p_don;
  if v.trang_thai = 'xong' then return public.pos__don_xem(p_don); end if;
  v := public.pos__don_mo(p_don);
  if public.pos__don_con_no(p_don) > 0 then raise exception 'Còn % phần chưa trả tiền — thanh toán hoặc huỷ món rồi mới trả bàn', public.pos__don_con_no(p_don); end if;
  update public.pos_don_ban set trang_thai = case when exists (select 1 from public.pos_don_mon where don_id = p_don and da_tra > 0) then 'xong' else 'huy' end,
    dong_luc = now(), dong_boi_ten = public.pos_ten_toi(), cap_nhat = now() where id = p_don;
  return public.pos__don_xem(p_don);
end $$;

-- Huỷ cả đơn (khách bỏ về…): huỷ hết món chưa trả tiền, bắt buộc lý do.
create or replace function public.pos_don_huy(p_don uuid, p_ly_do text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.pos_don_ban; v_ly text := left(btrim(coalesce(p_ly_do, '')), 200); v_ds jsonb; v_tien numeric;
begin
  select * into v from public.pos_don_ban where id = p_don;
  if v.trang_thai = 'huy' then return public.pos__don_xem(p_don); end if;
  v := public.pos__don_mo(p_don);
  if length(v_ly) < 2 then raise exception 'Ghi lý do huỷ đơn'; end if;
  select jsonb_agg(jsonb_build_object('mon', ten, 'sl', sl - huy_sl - da_tra, 'da_ra', da_ra)), sum((sl - huy_sl - da_tra) * gia) into v_ds, v_tien
    from public.pos_don_mon where don_id = p_don and sl - huy_sl - da_tra > 0;
  update public.pos_don_mon set huy = huy || jsonb_build_object('id', gen_random_uuid(), 'sl', sl - huy_sl - da_tra, 'ly_do', v_ly, 'ten', public.pos_ten_toi(), 'luc', now(), 'da_ra', da_ra),
    huy_sl = sl - da_tra where don_id = p_don and sl - huy_sl - da_tra > 0;
  update public.pos_don_ban set trang_thai = case when exists (select 1 from public.pos_don_mon where don_id = p_don and da_tra > 0) then 'xong' else 'huy' end,
    ly_do_huy = v_ly, dong_luc = now(), dong_boi_ten = public.pos_ten_toi(), cap_nhat = now() where id = p_don;
  perform public.pos__ghi_nhat_ky(v.store_location, 'huy_don_ban', v.ma, jsonb_build_object('ban', public.pos__don_ten(p_don), 'ly_do', v_ly, 'tong', coalesce(v_tien, 0), 'mon', coalesce(v_ds, '[]')));
  if v_ds is not null then
    perform public.pos__bao_sep_gap('pos-huy-don:' || p_don,
      '⚠️ Huỷ đơn ' || to_char(v_tien, 'FM999G999G990') || 'đ — ' || v.store_location,
      public.pos_ten_toi() || ' huỷ ' || public.pos__don_ten(p_don) || ' (đơn ' || v.ma || '): '
        || (select string_agg((x->>'sl') || ' ' || (x->>'mon') || case when (x->>'da_ra')::boolean then ' (đã ra)' else '' end, ', ') from jsonb_array_elements(v_ds) x)
        || '. Lý do: ' || v_ly, p_don, 'warning');
  end if;
  return public.pos__don_xem(p_don);
end $$;

-- Tính tiền đơn bàn: p = đúng gói gửi cho pos_ban, p_mon = { id món: số phần trả lần này }. Hoá đơn và dấu "đã trả" ghi cùng 1 lần,
-- hỏng giữa chừng thì không có gì được ghi. Gửi lại cùng mã hoá đơn không bị thu 2 lần.
create or replace function public.pos_ban_don(p_don uuid, p_mon jsonb, p jsonb, p_dong boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_d public.pos_don_ban; v_kq jsonb; v_inv uuid := (p->>'id')::uuid; v_con int; v_lech int;
begin
  if exists (select 1 from public.pos_don_tra where invoice_id = v_inv) then
    select * into v_d from public.pos_don_ban where id = (select don_id from public.pos_don_tra where invoice_id = v_inv);
    return public.pos_ban(p) || jsonb_build_object('da_dong', v_d.trang_thai <> 'mo', 'con_lai', public.pos__don_con_no(v_d.id));
  end if;
  v_d := public.pos__don_mo(p_don);
  if p->>'store' is distinct from v_d.store_location then raise exception 'Đơn này của quầy khác'; end if;
  if jsonb_typeof(p_mon) is distinct from 'object' or p_mon = '{}' then raise exception 'Chưa chọn món để tính tiền'; end if;
  if exists (select 1 from public.pos_invoices where id = v_inv) then raise exception 'Hoá đơn này đã dùng cho lần bán khác — tính tiền lại'; end if;
  if exists (select 1 from jsonb_each_text(p_mon) x left join public.pos_don_mon m on m.id = x.key::uuid and m.don_id = p_don
      where m.id is null or x.value::int < 1 or x.value::int > m.sl - m.huy_sl - m.da_tra) then
    raise exception 'Đơn vừa thay đổi ở máy khác — quay lại đơn bàn rồi tính tiền lại';
  end if;
  -- Món trên hoá đơn phải khớp món của bàn (hàng tặng khuyến mại không tính).
  select count(*) into v_lech from (
    select m.product_id, sum(x.value::int) as sl from jsonb_each_text(p_mon) x join public.pos_don_mon m on m.id = x.key::uuid group by 1) a
    full join (select (l->>'product_id')::uuid as product_id, sum((l->>'qty')::numeric) as sl from jsonb_array_elements(p->'lines') l
      where not coalesce((l->>'km')::boolean, false) group by 1) b using (product_id)
    where a.sl is distinct from b.sl;
  if v_lech > 0 then raise exception 'Món trên hoá đơn không khớp đơn bàn — quay lại đơn bàn rồi tính tiền lại'; end if;

  v_kq := public.pos_ban(p - 'offline');
  insert into public.pos_don_tra(invoice_id, don_id, mon) values (v_inv, p_don, p_mon);
  update public.pos_don_mon m set da_tra = m.da_tra + x.value::int from jsonb_each_text(p_mon) x where m.id = x.key::uuid and m.don_id = p_don;
  v_con := public.pos__don_con_no(p_don);
  update public.pos_don_ban set cap_nhat = now(),
    trang_thai = case when coalesce(p_dong, false) and v_con = 0 then 'xong' else trang_thai end,
    dong_luc = case when coalesce(p_dong, false) and v_con = 0 then now() end,
    dong_boi_ten = case when coalesce(p_dong, false) and v_con = 0 then public.pos_ten_toi() end where id = p_don;
  return v_kq || jsonb_build_object('da_dong', coalesce(p_dong, false) and v_con = 0, 'con_lai', v_con);
end $$;

-- Huỷ hoá đơn mà bàn còn đang mở → món trở lại "chưa trả tiền" để tính lại.
create or replace function public.pos__don_hoan_tra()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_t public.pos_don_tra;
begin
  select t.* into v_t from public.pos_don_tra t where t.invoice_id = new.id and not t.da_hoan for update;
  if v_t.invoice_id is null then return new; end if;
  update public.pos_don_tra set da_hoan = true where invoice_id = new.id;
  if exists (select 1 from public.pos_don_ban where id = v_t.don_id and trang_thai = 'mo') then
    update public.pos_don_mon m set da_tra = greatest(m.da_tra - x.value::int, 0) from jsonb_each_text(v_t.mon) x where m.id = x.key::uuid;
    update public.pos_don_ban set cap_nhat = now() where id = v_t.don_id;
  end if;
  return new;
end $$;
drop trigger if exists pos_don_hoan_tra on public.pos_invoices;
create trigger pos_don_hoan_tra after update of status on public.pos_invoices
  for each row when (new.status = 'huy' and old.status is distinct from 'huy') execute function public.pos__don_hoan_tra();

-- Thêm / đổi tên / cất bàn: Quản lý hoặc Giám đốc.
create or replace function public.pos_luu_ban_an(p_store text, p_id uuid, p_ten text, p_an boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.pos_ban_an; v_ten text := btrim(coalesce(p_ten, ''));
begin
  if coalesce(public.pos_cap_do(), '') not in ('gd', 'ql') then raise exception 'Chỉ Quản lý / Giám đốc sửa được danh sách bàn'; end if;
  perform public.pos__ban_kiem(p_store);
  if length(v_ten) not between 1 and 30 then raise exception 'Tên bàn từ 1 đến 30 chữ'; end if;
  if exists (select 1 from public.pos_ban_an where store_location = p_store and lower(ten) = lower(v_ten) and id is distinct from p_id and (not an or p_id is not null)) then raise exception 'Đã có %', v_ten; end if;
  if coalesce(p_an, false) and exists (select 1 from public.pos_don_ban where ban_id = p_id and trang_thai = 'mo') then raise exception 'Bàn đang có khách — trả bàn rồi mới cất'; end if;
  if p_id is null then
    insert into public.pos_ban_an(store_location, ten, thu_tu)
    values (p_store, v_ten, (select coalesce(max(thu_tu), 0) + 1 from public.pos_ban_an where store_location = p_store))
    on conflict (store_location, ten) do update set an = false returning * into v;
  else
    update public.pos_ban_an set ten = v_ten, an = coalesce(p_an, false) where id = p_id and store_location = p_store returning * into v;
    if v.id is null then raise exception 'Không tìm thấy bàn'; end if;
  end if;
  return to_jsonb(v);
end $$;

-- ───────── 5. Nhiều người bán chung 1 ca — CHỈ quầy bật theo_ban ─────────
-- Sửa đúng 1 câu kiểm trong pos_ban đang chạy, mọi phần khác giữ nguyên. Vẫn phải có ca đang mở.
do $sua$
declare
  v_ham text := pg_get_functiondef('public.pos_ban(jsonb)'::regprocedure);
  v_cu constant text := 'if v_chu_ca is distinct from auth.uid() then';
  v_moi constant text := 'if v_chu_ca is distinct from auth.uid() and not (v_set.theo_ban and v_chu_ca is not null) then';
begin
  if position(v_moi in v_ham) > 0 then return; end if;
  if (length(v_ham) - length(replace(v_ham, v_cu, ''))) / length(v_cu) <> 1 then
    raise exception 'Hàm pos_ban khác bản đã biết — chưa đổi gì cả';
  end if;
  execute replace(v_ham, v_cu, v_moi);
end $sua$;

-- Kết ca chung (bấm kết hoặc máy tự kết): doanh số báo Giám đốc là của CẢ QUẦY, không chỉ của người mở ca.
do $sua$
declare
  v_ten text; v_ham text;
  v_cu constant text := 'and d.cashier_id is not distinct from v_s.opened_by;';
  v_moi constant text := 'and (d.cashier_id is not distinct from v_s.opened_by or exists (select 1 from public.pos_settings st where st.store_location = v_s.store_location and st.theo_ban));';
begin
  foreach v_ten in array array['public.pos_ket_ca(uuid, numeric, text, text, jsonb)', 'public.pos__ket_ca_ho(uuid, numeric, text, text, text)'] loop
    v_ham := pg_get_functiondef(v_ten::regprocedure);
    if position(v_moi in v_ham) > 0 then continue; end if;
    if (length(v_ham) - length(replace(v_ham, v_cu, ''))) / length(v_cu) <> 1 then
      raise exception 'Hàm % khác bản đã biết — chưa đổi gì cả', v_ten;
    end if;
    execute replace(v_ham, v_cu, v_moi);
  end loop;
end $sua$;

-- ───────── 6. Quyền gọi hàm ─────────
revoke all on function public.pos__ban_kiem(text), public.pos__don_mo(uuid), public.pos__don_ten(uuid), public.pos__don_con_no(uuid),
  public.pos__don_xem(uuid), public.pos__don_hoan_tra() from public, anon, authenticated;
revoke all on function public.pos_don_gui(jsonb), public.pos_don_ra_mon(uuid, uuid[], boolean), public.pos_don_ghi_chu(uuid, uuid, text, text),
  public.pos_don_huy_mon(uuid, uuid, int, text, uuid), public.pos_don_chuyen(uuid, uuid, boolean), public.pos_don_dong(uuid),
  public.pos_don_huy(uuid, text), public.pos_ban_don(uuid, jsonb, jsonb, boolean), public.pos_luu_ban_an(text, uuid, text, boolean) from public, anon;
grant execute on function public.pos_don_gui(jsonb), public.pos_don_ra_mon(uuid, uuid[], boolean), public.pos_don_ghi_chu(uuid, uuid, text, text),
  public.pos_don_huy_mon(uuid, uuid, int, text, uuid), public.pos_don_chuyen(uuid, uuid, boolean), public.pos_don_dong(uuid),
  public.pos_don_huy(uuid, text), public.pos_ban_don(uuid, jsonb, jsonb, boolean), public.pos_luu_ban_an(text, uuid, text, boolean) to authenticated;

-- ───────── 7. Bật cho Vĩnh Phú 41 + 10 bàn ─────────
update public.pos_settings set theo_ban = true where store_location = 'Vĩnh Phú 41';
insert into public.pos_ban_an(store_location, ten, thu_tu)
select 'Vĩnh Phú 41', 'Bàn ' || n, n from generate_series(1, 10) n
where not exists (select 1 from public.pos_ban_an where store_location = 'Vĩnh Phú 41')
on conflict do nothing;

-- Máy này ghi món, máy kia thấy liền.
do $rt$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'pos_don_ban') then
      alter publication supabase_realtime add table public.pos_don_ban;
    end if;
  end if;
end $rt$;

do $kiem$ begin
  if (select count(*) from public.products where pos_code like '41VK0%' and pos_quay = 'Vĩnh Phú 41') <> 8
    or (select count(*) from public.pos_ban_an where store_location = 'Vĩnh Phú 41') < 10
    or (select count(*) from public.pos_settings where theo_ban) <> 1 then
    raise exception 'Thiếu món / bàn / quầy — chưa đổi gì cả, báo lại để kiểm';
  end if;
end $kiem$;

-- ───────── Đếm két: quầy bán chung ca thì ca nào cũng phải có người đếm ─────────
-- Ca trước hết giờ máy tự kết mà chưa ai đếm → người vào ca sau phải đếm. Số đếm ghi thẳng vào ca trước,
-- thiếu thì báo Giám đốc đúng ca đó (kèm tên người giữ két và người đếm), không dồn sang ca sau.
create or replace function public.pos__dem_ca_truoc(p_shift uuid, p_dem numeric)
returns public.pos_shifts language plpgsql security definer set search_path = public as $$
declare v public.pos_shifts; f text := 'FM999G999G990';
begin
  update public.pos_shifts set counted_cash = p_dem, diff = p_dem - expected_cash,
    note = concat_ws(' · ', note, public.pos_ten_toi() || ' đếm két lúc vào ca sau')
    where id = p_shift and status = 'closed' and counted_cash is null returning * into v;
  if v.id is null then raise exception 'Ca trước vừa có người đếm két — bấm Vào ca lại'; end if;
  perform public.pos__ghi_nhat_ky(v.store_location, 'dem_ca_truoc', v.code, jsonb_build_object('he_thong', v.expected_cash, 'dem', p_dem, 'chenh', v.diff));
  if v.diff <> 0 then
    perform public.pos__bao_sep_gap('pos-dem-ca-truoc:' || v.id,
      '⚠️ ' || case when v.diff < 0 then 'Thiếu két ' else 'Dư két ' end || to_char(abs(v.diff), f) || 'đ — ' || v.store_location,
      'Ca ' || v.code || ' do ' || coalesce(v.opened_by_name, '') || ' giữ két: máy tính ' || to_char(v.expected_cash, f) || 'đ, '
        || public.pos_ten_toi() || ' vào ca sau đếm được ' || to_char(p_dem, f) || 'đ.', v.id, 'warning');
  end if;
  return v;
end $$;
revoke all on function public.pos__dem_ca_truoc(uuid, numeric) from public, anon, authenticated;

do $sua$
declare
  v_ham text := pg_get_functiondef('public.pos_vao_ca_v2(text, numeric, text, text)'::regprocedure);
  v_cu constant text := 'v_truoc := public.pos__ket_ca_truoc(p_store);';
  v_moi constant text := $moi$v_truoc := public.pos__ket_ca_truoc(p_store);
  if v_set.theo_ban and v_truoc.id is not null and v_truoc.counted_cash is null then
    if p_opening_cash is null then
      raise exception 'Ca trước của % chưa ai đếm két — đếm tiền mặt trong két rồi nhập số đếm được', coalesce(v_truoc.opened_by_name, 'người trước');
    end if;
    -- Thiếu vì đã chi tiền (có ghi chi gì) thì đi đường phiếu chi bên dưới.
    if v_ly is null or round(p_opening_cash) >= v_truoc.expected_cash then
      v_truoc := public.pos__dem_ca_truoc(v_truoc.id, round(p_opening_cash));
    end if;
  end if;$moi$;
begin
  if position('pos__dem_ca_truoc' in v_ham) = 0 then
    if (length(v_ham) - length(replace(v_ham, v_cu, ''))) / length(v_cu) <> 1 then
      raise exception 'Hàm pos_vao_ca_v2 khác bản đã biết — chưa đổi gì cả';
    end if;
    execute replace(v_ham, v_cu, v_moi);
  end if;
end $sua$;

-- ───────── Báo cáo: tách tiền Võ Kí với bánh & món khác + danh sách món đã huỷ ─────────
create or replace function public.pos_bao_cao_ban(p_store text, p_from timestamptz, p_to timestamptz)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_cap text := public.pos_cap_do(); v jsonb;
begin
  if v_cap is null or v_cap not in ('gd', 'ql') then raise exception 'Chỉ Quản lý / Giám đốc xem báo cáo'; end if;
  if not exists (select 1 from public.pos_settings where theo_ban and (p_store is null or store_location = p_store)) then return null; end if;
  with ok as (select id, total - vat_amount - other_fee as thuan from public.pos_invoices
      where status = 'xong' and (p_store is null or store_location = p_store) and created_at >= p_from and created_at < p_to),
    ln as (select l.*, ok.thuan, sum(l.line_total) over (partition by l.invoice_id) as tong,
        coalesce(p.pos_group = 'Võ Kí Mì Gia' or p.pos_code like '41VK%', false) as vk
      from public.pos_invoice_lines l join ok on ok.id = l.invoice_id left join public.products p on p.id = l.product_id),
    -- Giảm giá cả hoá đơn chia theo tỉ lệ tiền từng món → cộng 2 phần luôn bằng doanh thu thuần.
    g as (select coalesce(round(sum(thuan * line_total / nullif(tong, 0)) filter (where vk)), 0) as vk_tien,
        coalesce(sum(qty) filter (where vk), 0) as vk_sl, count(distinct invoice_id) filter (where vk) as vk_hd,
        coalesce(sum(qty) filter (where not vk), 0) as k_sl, count(distinct invoice_id) filter (where not vk) as k_hd from ln),
    h as (select m.ten as mon, m.gia, d.ma, d.id as don_id, x from public.pos_don_mon m join public.pos_don_ban d on d.id = m.don_id,
        jsonb_array_elements(m.huy) x where (p_store is null or d.store_location = p_store)
          and (x->>'luc')::timestamptz >= p_from and (x->>'luc')::timestamptz < p_to)
  select jsonb_build_object(
    'nhom', jsonb_build_array(
      jsonb_build_object('ten', 'Võ Kí Mì Gia', 'tien', g.vk_tien, 'sl', g.vk_sl, 'so_hd', g.vk_hd),
      jsonb_build_object('ten', 'Bánh & món khác', 'tien', (select coalesce(sum(thuan), 0) from ok) - g.vk_tien, 'sl', g.k_sl, 'so_hd', g.k_hd)),
    'huy_sl', (select coalesce(sum((x->>'sl')::int), 0) from h), 'huy_tien', (select coalesce(sum((x->>'sl')::int * gia), 0) from h),
    'huy', (select coalesce(jsonb_agg(t.j order by t.luc desc), '[]') from (
        select (x->>'luc')::timestamptz as luc, jsonb_build_object('mon', mon, 'sl', (x->>'sl')::int, 'tien', (x->>'sl')::int * gia,
          'ly_do', x->>'ly_do', 'ten', x->>'ten', 'luc', x->>'luc', 'da_ra', coalesce((x->>'da_ra')::boolean, false),
          'don', public.pos__don_ten(don_id) || ' · ' || ma) as j from h order by 1 desc limit 50) t)) into v from g;
  return v;
end $$;
revoke all on function public.pos_bao_cao_ban(text, timestamptz, timestamptz) from public, anon;
grant execute on function public.pos_bao_cao_ban(text, timestamptz, timestamptz) to authenticated;

insert into public.migration_runs(migration_key, status, finished_at, notes)
values ('202701021000_vo_ky_mi_gia_ban_theo_ban', 'completed', now(),
  'Võ Kí Mì Gia (Vĩnh Phú 41): 8 món, 10 bàn, đơn theo bàn dùng chung mọi máy, nhiều người bán chung 1 ca chỉ ở quầy này.')
on conflict (migration_key) do update set status = 'completed', finished_at = now(), notes = excluded.notes;

commit;

-- Kết quả phải là: 8 món · 10 bàn · true
select (select count(*) from public.products where pos_code like '41VK0%') as so_mon,
  (select count(*) from public.pos_ban_an where store_location = 'Vĩnh Phú 41' and not an) as so_ban,
  position('v_set.theo_ban' in pg_get_functiondef('public.pos_ban(jsonb)'::regprocedure)) > 0 as nhieu_nguoi_1_ca;
