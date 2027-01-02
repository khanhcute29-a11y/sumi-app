-- Bán tại quầy, trước khai trương 6/1:
-- 1. Huỷ hoá đơn (kể cả trong ca đang mở) → báo Giám đốc ngay, đẩy về điện thoại. Hoá đơn của bàn thì người trong ca cũng nhận.
-- 2. Kết ca (bấm kết hoặc máy tự kết) mà còn bàn chưa thu tiền → báo Giám đốc danh sách bàn.
-- 3. Bàn còn đơn từ hôm trước → không cho ghi món khách mới chung vào đơn cũ.
-- Chạy SAU 202701021030. Chỉ thêm, không xoá gì, không đổi tham số hàm nào. Chạy lại nhiều lần không sao.
begin;
set local lock_timeout = '10s';

create or replace function public.pos__trg_bao_huy_hd()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_don uuid; v_td text; v_nd text;
begin
  select don_id into v_don from public.pos_don_tra where invoice_id = new.id limit 1;
  v_td := '⚠️ Huỷ hoá đơn ' || to_char(new.total, 'FM999G999G990') || 'đ — ' || new.store_location;
  v_nd := coalesce(new.cancelled_by_name, 'Không rõ') || ' huỷ ' || new.code || coalesce(' (' || public.pos__don_ten(v_don) || ')', '')
    || ' · bán lúc ' || to_char(new.created_at at time zone 'Asia/Ho_Chi_Minh', 'HH24:MI DD/MM') || ', người thu ' || coalesce(new.cashier_name, 'không rõ')
    || case new.pay_method when 'tien_mat' then ' · tiền mặt' when 'chuyen_khoan' then ' · chuyển khoản' else '' end
    || '. Lý do: ' || coalesce(new.cancel_reason, 'không ghi');
  -- Trùng khoá với tin "huỷ hoá đơn ca cũ" có sẵn → mỗi hoá đơn chỉ 1 tin.
  perform public.pos__bao_sep_gap('pos-huy-hd:' || new.id, v_td, v_nd, new.id, 'warning');
  if v_don is not null then
    perform public.pos__bao_trong_ca('pos-huy-hd:' || new.id, v_td, v_nd, v_don, 'warning', '/?mockup=ban-hang');
  end if;
  return new;
exception when others then raise warning 'bao huy hoa don loi: %', sqlerrm; return new;  -- báo hỏng thì vẫn huỷ được
end $$;
revoke all on function public.pos__trg_bao_huy_hd() from public, anon, authenticated;
drop trigger if exists pos_bao_huy_hd on public.pos_invoices;
create trigger pos_bao_huy_hd after update of status on public.pos_invoices
  for each row when (new.status = 'huy' and old.status is distinct from 'huy') execute function public.pos__trg_bao_huy_hd();

create or replace function public.pos__trg_bao_ban_chua_thu()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_n int; v_tien numeric; v_ds text;
begin
  select count(*), sum(x.tien), string_agg(x.ten || ' ' || to_char(x.tien, 'FM999G999G990') || 'đ', ', ' order by x.created_at) into v_n, v_tien, v_ds
  from (select d.created_at, public.pos__don_ten(d.id) as ten, sum((m.sl - m.huy_sl - m.da_tra) * m.gia) as tien
    from public.pos_don_ban d join public.pos_don_mon m on m.don_id = d.id
    where d.store_location = new.store_location and d.trang_thai = 'mo'
    group by d.id, d.created_at having sum(m.sl - m.huy_sl - m.da_tra) > 0) x;
  if v_n > 0 then
    perform public.pos__bao_sep_gap('pos-ban-chua-thu:' || new.id,
      '⚠️ Còn ' || v_n || ' đơn chưa thu ' || to_char(v_tien, 'FM999G999G990') || 'đ — ' || new.store_location,
      'Ca ' || new.code || ' vừa kết. Chưa thu: ' || v_ds || '. Ca sau thu tiếp; hết ngày vẫn còn thì hỏi lại nhân viên.', new.id, 'warning');
  end if;
  return new;
exception when others then raise warning 'bao ban chua thu loi: %', sqlerrm; return new;
end $$;
revoke all on function public.pos__trg_bao_ban_chua_thu() from public, anon, authenticated;
drop trigger if exists pos_bao_ban_chua_thu on public.pos_shifts;
create trigger pos_bao_ban_chua_thu after update of status on public.pos_shifts
  for each row when (new.status = 'closed' and old.status = 'open') execute function public.pos__trg_bao_ban_chua_thu();

-- Đơn từ hôm trước (và đã mở quá 6 tiếng, để khách ngồi qua nửa đêm vẫn gọi thêm được) thì phải xử lý xong mới ghi món mới.
do $sua$
declare
  v_ham text := pg_get_functiondef('public.pos_don_gui(jsonb)'::regprocedure);
  v_cu constant text := 'v_cu := exists (select 1 from public.pos_don_mon where don_id = v_don.id);';
  v_moi constant text := $moi$if v_don.created_at < now() - interval '6 hours'
      and (v_don.created_at at time zone 'Asia/Ho_Chi_Minh')::date < (now() at time zone 'Asia/Ho_Chi_Minh')::date then
    raise exception '% còn đơn từ hôm trước — thu tiền, trả bàn hoặc huỷ đơn đó rồi mới ghi khách mới', public.pos__don_ten(v_don.id);
  end if;
  v_cu := exists (select 1 from public.pos_don_mon where don_id = v_don.id);$moi$;
begin
  if position('còn đơn từ hôm trước' in v_ham) > 0 then return; end if;
  if (length(v_ham) - length(replace(v_ham, v_cu, ''))) / length(v_cu) <> 1 then
    raise exception 'Hàm pos_don_gui khác bản đã biết — chưa đổi gì cả';
  end if;
  execute replace(v_ham, v_cu, v_moi);
end $sua$;

insert into public.migration_runs(migration_key, status, finished_at, notes)
values ('202701021040_va_lo_hong_truoc_khai_truong', 'completed', now(), 'Báo huỷ hoá đơn, báo bàn chưa thu lúc kết ca, chặn ghi món vào đơn hôm trước.')
on conflict (migration_key) do update set status = 'completed', finished_at = now(), notes = excluded.notes;
commit;

select (select count(*) from pg_trigger where tgname in ('pos_bao_huy_hd', 'pos_bao_ban_chua_thu')) as so_cho_tu_bao,
  position('còn đơn từ hôm trước' in pg_get_functiondef('public.pos_don_gui(jsonb)'::regprocedure)) > 0 as chan_don_cu;
