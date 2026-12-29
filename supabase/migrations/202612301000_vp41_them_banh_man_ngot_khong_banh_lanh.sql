-- QUẦY VĨNH PHÚ 41 BÁN THÊM (Giám đốc chốt 30/12/2026, thay bản 29/12 chưa chạy): bánh mặn ngọt như Vĩnh Phú 42 + Bánh canh 20K + ham bán lẻ.
-- Mỗi quầy 1 mã riêng như trước giờ: chép tên + giá đang bán ở Vĩnh Phú 42 sang mã 41MN… (41LT… là mã KiotViet cũ đã ẩn), không trừ kho (như món ăn của quầy).
-- KHÔNG lấy bánh lạnh, bánh kem, phụ kiện, ship. KHÔNG đụng hàng / tồn / giá của Vĩnh Phú 42, giữ nguyên các món ham cũ.
-- Chạy lại nhiều lần được: mã đã có thì giữ nguyên tên / giá Giám đốc đã sửa trên app.
begin;
set local lock_timeout = '10s';

do $them$
declare v_nguon int; v_co int;
begin
  create temp table _vp41_moi on commit drop as
  select distinct on (ten, gia) '41MN' || case when pos_code like '42%' then substr(pos_code, 3) else pos_code end as ma, ten, nhom, gia, dvt
  from (
    select pos_code, price as gia, coalesce(unit, 'cái') as dvt,
      -- bỏ đuôi "- VP42" / "-42" trong tên
      trim(regexp_replace(name, '\s*-?\s*(VP\s?)?42\s*$', '', 'i')) as ten,
      case pos_group when '42Bông Lan' then 'Bông lan' else 'Bánh mì' end as nhom
    from public.products
    where pos_code is not null and pos_quay is null and active and not pos_an
      and (pos_group in ('42Bánh mì', '42Bông Lan') or (pos_group = 'Bánh mì' and name ~* 'VP\s?42'))
  ) n
  order by ten, gia, pos_code;                 -- 2 mã trùng tên + giá (Su que 30K) → lấy 1

  insert into _vp41_moi(ma, ten, nhom, gia, dvt) values
    ('41BC20',    'Bánh canh 20K',  'Bánh canh', 20000, 'tô'),
    ('41VOHAM',   'Vỏ ham',         'Hamburger',  5000, 'cái'),
    ('41NTRUNG',  'Nhân trứng',     'Hamburger', 10000, 'phần'),
    ('41NXX',     'Nhân xúc xích',  'Hamburger', 13000, 'phần'),
    ('41NBO',     'Nhân bò',        'Hamburger', 15000, 'phần');

  insert into public.products(pos_code, name, pos_group, price, pos_dich_vu, category, unit, active, pos_quay)
  select ma, ten, nhom, gia, false, 'khac', dvt, true, 'Vĩnh Phú 41' from _vp41_moi
  on conflict (pos_code) where pos_code is not null do nothing;

  select count(*) into v_nguon from _vp41_moi;
  select count(*) into v_co from _vp41_moi m join public.products p on p.pos_code = m.ma and p.pos_quay = 'Vĩnh Phú 41';
  if v_nguon < 6 or v_co <> v_nguon then
    raise exception 'Thiếu mã (cần %, có %) — không đổi gì, báo lại để kiểm', v_nguon, v_co;
  end if;
end $them$;

insert into public.migration_runs(migration_key, status, finished_at, notes)
values ('202612301000_vp41_them_banh_man_ngot_khong_banh_lanh', 'completed', now(),
  'Quầy Vĩnh Phú 41: thêm bánh mặn ngọt như Vĩnh Phú 42 (không bánh lạnh), Bánh canh 20K, vỏ ham + nhân bán lẻ.')
on conflict (migration_key) do update set status = 'completed', finished_at = now(), notes = excluded.notes;

commit;

-- Kết quả: số món mỗi nhóm đang bán ở Vĩnh Phú 41
select pos_group as nhom, count(*) as so_mon from public.products
where pos_quay = 'Vĩnh Phú 41' and active and not pos_an group by pos_group order by pos_group;
