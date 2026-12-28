-- QUẦY VĨNH PHÚ 41 BÁN MÓN ĂN (Giám đốc chốt 28/12/2026): mì ý, bánh canh, hamburger — bán trên app thay cho nhắn Zalo.
-- products.pos_quay = món CHỈ bán ở quầy đó, nấu trong ngày nên không quản tồn. Để trống = hàng bánh như cũ.
-- Quầy có món riêng thì chỉ hiện món riêng; các quầy khác không thấy món đó. KHÔNG đụng hàng bánh, đơn đặt, tồn kho.
-- Chạy lại nhiều lần được: món đã có thì giữ nguyên tên / giá Giám đốc đã sửa trên app.
begin;
set local lock_timeout = '10s';

alter table public.products add column if not exists pos_quay text references public.pos_settings(store_location);

insert into public.products(pos_code, name, pos_group, price, pos_dich_vu, category, unit, active, pos_quay)
select v.ma, v.ten, v.nhom, v.gia, false, 'khac', v.dvt, true, 'Vĩnh Phú 41'
from (values
  ('41MIY',     'Mì ý',                    'Mì ý',      29000, 'phần'),
  ('41BC19',    'Bánh canh 19K',           'Bánh canh', 19000, 'tô'),
  ('41BC25',    'Bánh canh 25K',           'Bánh canh', 25000, 'tô'),
  ('41BC30',    'Bánh canh 30K',           'Bánh canh', 30000, 'tô'),
  ('41HTRUNG',  'Ham trứng',               'Hamburger', 15000, 'cái'),
  ('41HXX',     'Ham xúc xích',            'Hamburger', 18000, 'cái'),
  ('41HBO',     'Ham bò',                  'Hamburger', 20000, 'cái'),
  ('41HXXTR',   'Ham xúc xích + trứng',    'Hamburger', 28000, 'cái'),
  ('41HBOTR',   'Ham bò + trứng',          'Hamburger', 30000, 'cái'),
  ('41HBOXX',   'Ham bò + xúc xích',       'Hamburger', 30000, 'cái'),
  ('41TOPPING', 'Thêm topping',            'Topping',   10000, 'phần')
) as v(ma, ten, nhom, gia, dvt)
on conflict (pos_code) where pos_code is not null do nothing;

create or replace function public.pos__ton_cong(p_store text, p_product uuid, p_size text, p_name text, p_delta numeric,
  p_ref_type text, p_ref_code text)
returns numeric language plpgsql security definer set search_path = public as $$
declare v_branch text := coalesce(public.pos__kho_cua(p_product), 'bakery');
  v_size text := nullif(p_size, ''); v_id uuid; v_qty numeric;
begin
  -- Món nấu trong ngày của riêng 1 quầy (mì ý, bánh canh, hamburger): không quản tồn → không trừ, không ghi thẻ kho.
  if exists (select 1 from public.products where id = p_product and pos_quay is not null) then return 0; end if;
  perform pg_advisory_xact_lock(hashtext('pos_ton:' || p_product || ':' || coalesce(v_size, '') || ':' || coalesce(p_store, '')));
  select id, qty into v_id, v_qty from public.finished_goods_stock
    where product_id = p_product and branch = v_branch and is_semi_finished = false
      and size is not distinct from v_size and store_location is not distinct from p_store
    order by updated_at desc nulls last limit 1 for update;
  if v_id is null then
    insert into public.finished_goods_stock(product_id, size, branch, store_location, qty, is_semi_finished)
    values (p_product, v_size, v_branch, p_store, p_delta, false) returning qty into v_qty;
  else
    update public.finished_goods_stock set qty = coalesce(qty, 0) + p_delta, updated_at = now()
      where id = v_id returning qty into v_qty;
  end if;
  insert into public.pos_stock_ledger(store_location, product_id, size, name, delta, balance_after, ref_type, ref_code, actor_name)
  values (p_store, p_product, v_size, p_name, p_delta, v_qty, p_ref_type, p_ref_code, public.pos_ten_toi());
  perform public.pos__lo_cong(p_store, p_product, v_size, p_name, p_delta, p_ref_type, p_ref_code, v_qty);
  return v_qty;
end $$;
revoke all on function public.pos__ton_cong(text, uuid, text, text, numeric, text, text) from public, anon, authenticated;

-- Thêm món mới lúc đang đứng ở quầy có món riêng → gắn món đó cho quầy (gọi ngay sau pos_them_hang).
create or replace function public.pos_gan_mon_quay(p_id uuid, p_store text)
returns void language plpgsql security definer set search_path = public as $$
declare v public.products;
begin
  if public.pos_cap_do() is null then raise exception 'Tài khoản chưa được duyệt'; end if;
  select * into v from public.products where id = p_id for update;
  if v.id is null or v.pos_code is null or v.pos_an then raise exception 'Không tìm thấy món này ở quầy'; end if;
  if not public.pos__duoc_sua_hang(p_id) then raise exception 'Chỉ quản lý sửa được món này'; end if;
  if not exists (select 1 from public.products where pos_quay = p_store) then raise exception 'Quầy này không có thực đơn riêng'; end if;
  if exists (select 1 from public.finished_goods_stock where product_id = p_id and qty <> 0) then
    raise exception 'Món này còn tồn kho, không chuyển thành món riêng của quầy được';
  end if;
  update public.products set pos_quay = p_store where id = p_id;
  perform public.pos__ghi_nhat_ky(p_store, 'gan_mon_quay', v.pos_code, jsonb_build_object('id', p_id, 'ten', v.name));
end $$;
revoke all on function public.pos_gan_mon_quay(uuid, text) from public, anon;
grant execute on function public.pos_gan_mon_quay(uuid, text) to authenticated;

insert into public.migration_runs(migration_key, status, finished_at, notes)
values ('202612281000_mon_an_quay_vp41', 'completed', now(),
  'Quầy Vĩnh Phú 41 bán món ăn: cột products.pos_quay, 11 món, món riêng không trừ kho, RPC pos_gan_mon_quay.')
on conflict (migration_key) do update set status = 'completed', finished_at = now(), notes = excluded.notes;

commit;

select name as mon, price as gia from public.products where pos_quay = 'Vĩnh Phú 41' and not pos_an order by pos_group, price;
