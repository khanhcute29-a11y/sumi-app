-- Bán theo bàn: nhân viên gọi món cho bàn nào thì báo Giám đốc ngay (trong app + về điện thoại).
-- Chỉ thêm việc báo tin; cách ghi món, giá, số đơn giữ nguyên như 202701021000. Không đổi tham số hàm.
begin;
set local lock_timeout = '10s';

-- Báo Giám đốc, trừ chính người đang ghi món. Đường dẫn kèm mã đơn để tin gọi món không đè mất tin huỷ món trên điện thoại.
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
end $$;
revoke all on function public.pos__bao_goi_mon(uuid, text, text, text) from public, anon, authenticated;

create or replace function public.pos_don_gui(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_store text := p->>'store'; v_id uuid := (p->>'id')::uuid; v_ban uuid := nullif(p->>'ban_id', '')::uuid;
  v_don public.pos_don_ban; v_m jsonb; v_sp public.products; v_sl int; v_ngay text; v_stt int; v_i int := 0; v_ten text := public.pos_ten_toi();
  v_cu boolean; v_phan int := 0; v_tien numeric := 0; v_ds text := ''; v_khoa text;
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

  v_cu := exists (select 1 from public.pos_don_mon where don_id = v_don.id);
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
    if found then  -- chỉ báo món vừa ghi mới, gửi lại do rớt mạng thì không báo lần 2
      v_phan := v_phan + v_sl; v_tien := v_tien + v_sl * coalesce(v_sp.price, 0); v_khoa := coalesce(v_khoa, v_m->>'id');
      v_ds := v_ds || case when v_ds = '' then '' else ', ' end || v_sl || ' ' || v_sp.name
        || coalesce(' (' || nullif(left(btrim(coalesce(v_m->>'ghi_chu', '')), 200), '') || ')', '');
    end if;
  end loop;
  update public.pos_don_ban set cap_nhat = now() where id = v_don.id;
  if v_phan > 0 then
    begin
      perform public.pos__bao_goi_mon(v_don.id, v_khoa,
        '🍜 ' || public.pos__don_ten(v_don.id) || case when v_cu then ' gọi thêm ' else ' gọi ' end || v_phan || ' phần · ' || to_char(v_tien, 'FM999G999G990') || 'đ',
        v_ds || '. ' || v_ten || ' ghi · đơn ' || v_don.ma || ' · ' || v_store);
    exception when others then raise warning 'bao goi mon loi: %', sqlerrm;  -- báo hỏng thì vẫn ghi được món
    end;
  end if;
  return public.pos__don_xem(v_don.id);
end $$;

insert into public.migration_runs(migration_key, status, finished_at, notes)
values ('202701021020_bao_giam_doc_khi_goi_mon_theo_ban', 'completed', now(), 'Gọi món theo bàn thì báo Giám đốc.')
on conflict (migration_key) do update set status = 'completed', finished_at = now(), notes = excluded.notes;
commit;

select migration_key, status from public.migration_runs where migration_key = '202701021020_bao_giam_doc_khi_goi_mon_theo_ban';
