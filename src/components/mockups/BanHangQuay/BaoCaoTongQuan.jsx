import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Ban, Bell, ChevronDown, ChevronLeft, ChevronRight, Clock, Eye, EyeOff, Flame, PackageX, RefreshCw, Scale, Store, Undo2, Users, Wallet } from 'lucide-react';
import { supabase } from '../../../lib/supabaseClient';
import { layHetTrang } from '../../../lib/featureFlags';
import { goi, chuLoi, taiDonMo } from './posThat';
import { baoLau, donChuaThu } from './donBanLogic';
import { khoangKy, ngayO } from './QuayThat';
import './bao-cao-tong-quan.css';

// ── Tổng quan của Giám đốc / Quản lý — bố cục theo app KiotViet ──
// Màn chính CHỈ có các ô thông số; bấm ô nào mở trang chi tiết của ô đó, trang nào cũng đổi được kỳ xem.
// Đổi kỳ không xoá số cũ: số cũ mờ đi tới khi số mới về, nên màn hình không co giật. Kỳ đã xem thì hiện ngay.
const so = (n) => Math.round(Number(n) || 0).toLocaleString('en-US');
const tru = (x) => (Number(x) ? `−${so(x)}` : '0');
const p2 = (n) => String(n).padStart(2, '0');
const ngayGio = (t) => new Date(t).toLocaleString('vi-VN', { hour: '2-digit', minute: '2-digit', day: '2-digit', month: '2-digit' });
const ngayDu = (t) => { const d = new Date(t); return `${p2(d.getDate())}/${p2(d.getMonth() + 1)}/${d.getFullYear()}`; };
// KiotViet: "904 nghìn", "6.21 triệu".
const gonTien = (x) => { const n = Number(x) || 0; const a = Math.abs(n);
  return a >= 1e6 ? [(n / 1e6).toFixed(2).replace(/\.?0+$/, ''), 'triệu'] : a >= 1e3 ? [String(+(n / 1e3).toFixed(1)), 'nghìn'] : [so(n), '']; };
const KY = [['hom_nay', 'Hôm nay'], ['7_ngay', '1 tuần'], ['30_ngay', '1 tháng'], ['tuy_chinh', 'Tuỳ chỉnh']];

// Khoảng ngày đang xem [từ, đến) — chọn sai thì báo bằng chữ.
function khoang({ ky, tu, den }) {
  if (ky !== 'tuy_chinh') return khoangKy(ky);
  if (!tu || !den) throw new Error('Chọn đủ từ ngày và đến ngày');
  if (tu > den) throw new Error('"Từ ngày" phải trước hoặc bằng "Đến ngày"');
  const n = (s, them) => { const [y, m, d] = s.split('-').map(Number); return new Date(y, m - 1, d + them).getTime(); };
  return [n(tu, 0), n(den, 1)]; // tính trọn ngày cuối
}

// Mọi thứ bị huỷ trong khoảng (tính theo LÚC HUỶ): hoá đơn đã huỷ + món huỷ ở bàn.
// Database trả mỗi lần 50 lần huỷ món gần nhất, nên còn nữa thì hỏi tiếp phần cũ hơn.
async function taiHuy(store, a, b, trangDau) {
  const tu = new Date(a).toISOString();
  const layHd = layHetTrang(() => {
    let q = supabase.from('pos_invoices').select('id, code, store_location, total, cancel_reason, cancelled_by_name, cancelled_at, pos_invoice_lines(name, size, qty)')
      .eq('status', 'huy').gte('cancelled_at', tu).lt('cancelled_at', new Date(b).toISOString());
    if (store) q = q.eq('store_location', store);
    return q.order('cancelled_at', { ascending: false }).order('id');
  });
  const layMon = async () => {
    let r = trangDau; let mon = [];
    for (let lan = 0; lan < 40; lan += 1) {
      const trang = r?.huy || [];
      if (trang.length < 50) return mon.concat(trang);
      const cuoi = new Date(trang[trang.length - 1].luc).getTime();
      const giu = trang.filter((x) => new Date(x.luc).getTime() > cuoi); // các dòng trùng lúc cuối lấy lại ở lần sau
      if (!giu.length) return mon.concat(trang);
      mon = mon.concat(giu);
      r = await goi('pos_bao_cao_ban', { p_store: store, p_from: tu, p_to: new Date(cuoi + 1).toISOString() });
    }
    return mon;
  };
  const [rHd, mon] = await Promise.all([layHd, layMon()]);
  if (rHd.error) throw new Error(rHd.error.message);
  const hd = rHd.data;
  return { hd, hdTien: hd.reduce((t, h) => t + Number(h.total), 0), mon, monSl: Number(trangDau?.huy_sl) || 0, monTien: Number(trangDau?.huy_tien) || 0 };
}
async function taiKy(store, a, b) {
  const p = { p_store: store, p_from: new Date(a).toISOString(), p_to: new Date(b).toISOString() };
  const ban = goi('pos_bao_cao_ban', p);
  const [bc, nhom, huy, mo] = await Promise.all([goi('pos_bao_cao', p), ban.catch(() => null), ban.then((r) => taiHuy(store, a, b, r)).catch(() => null), taiDonMo(store).then((x) => donChuaThu(x)).catch(() => null)]);
  return { bc, ban: nhom, huy, mo }; // huy = null: chưa tải được, KHÔNG được hiện thành 0
}
// Tiền từng hoá đơn để vẽ biểu đồ theo giờ / theo ngày (cùng cách tính với Doanh thu thuần).
async function taiHoaDon(store, a, b) {
  const { data, error } = await layHetTrang(() => {
    let q = supabase.from('pos_invoices').select('id, created_at, total, vat_amount, other_fee').eq('status', 'xong')
      .gte('created_at', new Date(a).toISOString()).lt('created_at', new Date(b).toISOString());
    if (store) q = q.eq('store_location', store);
    return q.order('created_at').order('id');
  });
  if (error) throw new Error(error.message);
  return data.map((h) => [new Date(h.created_at).getTime(), Number(h.total) - Number(h.vat_amount) - Number(h.other_fee)]);
}

// Nhớ số đã tải (chỉ trong lúc app đang mở, tách theo tài khoản) → mở lại kỳ cũ là hiện ngay, rồi tự làm mới ngầm.
const KHO = new Map();
const DANG_TAI = new Map();
function layVao(khoa, tai) {
  if (!DANG_TAI.has(khoa)) {
    DANG_TAI.set(khoa, tai().then((r) => {
      KHO.delete(khoa); KHO.set(khoa, r);
      if (KHO.size > 40) KHO.delete(KHO.keys().next().value);
      return r;
    }).finally(() => DANG_TAI.delete(khoa)));
  }
  return DANG_TAI.get(khoa);
}
// d = số để hiện (có thể là của kỳ trước, khi đó cu = true và màn hình làm mờ).
function useSoLieu(khoa, tai, lan) {
  const [s, setS] = useState({ khoa: null, d: null, loi: '' });
  const taiRef = useRef(tai); taiRef.current = tai;
  useEffect(() => {
    if (!khoa) return undefined;
    let bo = false;
    if (KHO.has(khoa)) setS({ khoa, d: KHO.get(khoa), loi: '' });
    layVao(khoa, () => taiRef.current()).then((d) => { if (!bo) setS({ khoa, d, loi: '' }); })
      // Lỗi: giữ số chỉ khi đúng kỳ đang chọn, không để số kỳ cũ đứng dưới tên kỳ mới.
      .catch((e) => { if (!bo) setS((x) => ({ khoa, d: x.khoa === khoa ? x.d : null, loi: chuLoi(e) })); });
    return () => { bo = true; };
  }, [khoa, lan]);
  const nho = khoa && s.khoa !== khoa && KHO.has(khoa) ? KHO.get(khoa) : null;
  return { d: nho || s.d, cu: !nho && s.khoa !== khoa, loi: s.khoa === khoa ? s.loi : '' };
}

function ThanhKy({ k, setK }) {
  return (
    <>
      <nav className="bq-ky" aria-label="Thời gian">{KY.map(([m, l]) => (
        <button key={m} type="button" aria-pressed={k.ky === m} className={k.ky === m ? 'on' : ''} onClick={() => setK({ ...k, ky: m })}>{l}</button>
      ))}</nav>
      {k.ky === 'tuy_chinh' && (
        <div className="bq-ngay">
          <label>Từ ngày<input type="date" value={k.tu} max={k.den || undefined} onChange={(e) => setK({ ...k, tu: e.target.value })} /></label>
          <label>Đến ngày<input type="date" value={k.den} min={k.tu || undefined} max={ngayO(Date.now())} onChange={(e) => setK({ ...k, den: e.target.value })} /></label>
        </div>
      )}
    </>
  );
}

const R = ({ t, v, lon, am, phu }) => <div className={`bq-r ${lon ? 'lon' : ''}`}><span>{t}{phu && <small>{phu}</small>}</span><b className={am ? 'do' : ''}>{v}</b></div>;
const The = ({ ten, children }) => <section className="bq-the">{ten && <h3>{ten}</h3>}{children}</section>;
const Rong = ({ children }) => <p className="bq-rong">{children}</p>;

// Biểu đồ cột: 1 ngày → theo giờ, nhiều ngày → theo ngày, quá 62 ngày → theo tháng.
function BieuDo({ hds, a, b }) {
  const { cots, kieu } = useMemo(() => {
    const soNgay = Math.round((b - a) / 86400000); const m = new Map();
    const loai = soNgay <= 1 ? 'giờ' : soNgay <= 62 ? 'ngày' : 'tháng';
    const ten = (t) => { const d = new Date(t); return loai === 'giờ' ? `${d.getHours()}h` : loai === 'ngày' ? `${p2(d.getDate())}/${p2(d.getMonth() + 1)}` : `${p2(d.getMonth() + 1)}/${d.getFullYear()}`; };
    const them = (k) => { if (!m.has(k)) m.set(k, { k, tien: 0, n: 0 }); return m.get(k); };
    if (loai === 'giờ') { if (hds.length) for (let h = new Date(hds[0][0]).getHours(); h <= new Date(hds[hds.length - 1][0]).getHours(); h += 1) them(`${h}h`); }
    else for (const d = new Date(a); d.getTime() < b; d.setDate(d.getDate() + 1)) them(ten(d));
    hds.forEach(([t, v]) => { const c = them(ten(t)); c.tien += v; c.n += 1; });
    return { cots: [...m.values()], kieu: loai };
  }, [hds, a, b]);
  const dinh = Math.max(1, ...cots.map((c) => c.tien));
  const buoc = [1e4, 2e4, 5e4, 1e5, 2e5, 5e5, 1e6, 2e6, 5e6, 1e7, 2e7, 5e7, 1e8, 2e8, 5e8].find((x) => dinh / x <= 5) || 1e9;
  const lon = (Math.floor(dinh / buoc) + 1) * buoc;
  const vach = Array.from({ length: Math.round(lon / buoc) + 1 }, (_, i) => i * buoc);
  const truc = (n) => (n >= 1e6 ? `${+(n / 1e6).toFixed(1)}Tr` : n ? `${n / 1e3}K` : '0');
  const cach = Math.ceil(cots.length / 7);
  const co = cots.filter((c) => c.n);
  return (
    <>
      <The ten={`Doanh thu theo ${kieu}`}>
        {co.length ? (
          <div className="bq-bd" role="img" aria-label={`Biểu đồ doanh thu theo ${kieu}`}>
            {vach.map((v) => <i key={v} className="vach" style={{ bottom: `${(v / lon) * 100}%` }}><em>{truc(v)}</em></i>)}
            <div className="cots">{cots.map((c, i) => <span key={c.k}><i style={{ height: `${(Math.max(c.tien, 0) / lon) * 100}%` }} />{i % cach === 0 && <small>{c.k}</small>}</span>)}</div>
          </div>
        ) : <div className="bq-bd trong"><Rong>Chưa bán hoá đơn nào</Rong></div>}
      </The>
      {co.length > 0 && <The>{[...co].reverse().map((c) => <R key={c.k} t={kieu === 'giờ' ? `${c.k} – ${parseInt(c.k, 10) + 1}h` : c.k} phu={`${so(c.n)} hoá đơn`} v={so(c.tien)} />)}</The>}
    </>
  );
}

function soVoiTruoc(bc) {
  const n = bc.doanh_thu - bc.ky_truoc.doanh_thu;
  return <span className={n >= 0 ? 'xanh-la' : 'do'}>{n >= 0 ? '▲' : '▼'} {so(Math.abs(n))} so với kỳ trước</span>;
}
function CtDoanhThu({ d, store, khoaGoc, ab, lan, cuCha }) {
  const { bc } = d;
  const hd = useSoLieu(ab && `${khoaGoc}|hd`, () => taiHoaDon(store, ab[0], ab[1]), lan);
  // Chỉ vẽ biểu đồ khi số đúng kỳ; đang tải thì giữ nguyên chỗ để màn hình không nhảy.
  const veRef = useRef(null);
  if (hd.d && !hd.cu && ab) veRef.current = { hds: hd.d, a: ab[0], b: ab[1] };
  return (
    <>
      <The><p className="bq-to">{so(bc.doanh_thu)}</p><p className="bq-phu">{so(bc.so_hd)} hoá đơn · {soVoiTruoc(bc)}</p></The>
      {hd.loi && <p className="kv-loi" role="alert">{hd.loi}</p>}
      <div className={`bq-nd ${hd.cu && !cuCha ? 'mo' : ''}`}>{veRef.current ? <BieuDo {...veRef.current} /> : !hd.loi && <The ten="Doanh thu"><div className="bq-bd trong" /></The>}</div>
      <The ten="Cách tính">
        <R t="Tổng tiền hàng" v={so(bc.tong_hang)} /><R t="Giảm giá" v={tru(bc.giam)} /><R t="Giảm giá cuối ngày" v={tru(bc.giam_cuoi_ngay)} />
        {bc.diem > 0 && <R t="Khách dùng điểm" v={tru(bc.diem)} />}
        <R t="Doanh thu thuần" v={so(bc.doanh_thu)} lon />
        <R t="Thu khác" v={so(bc.thu_khac)} /><R t="VAT thu hộ" v={so(bc.vat)} />
        {bc.tra_hang?.so > 0 && <R t="Trả lại khách" phu={`${so(bc.tra_hang.so)} đơn trả hàng`} v={tru(bc.tra_hang.tra_khach)} am />}
      </The>
    </>
  );
}
const CtTien = ({ d: { bc } }) => (
  <>
    <The ten="Tiền khách trả">
      <R t="Tiền mặt" v={so(bc.tien_mat)} /><R t="Chuyển khoản" v={so(bc.chuyen_khoan)} />
      {bc.ck_cho > 0 && <R t="↳ Chưa xác nhận tiền về" v={so(bc.ck_cho)} am />}
      {bc.ck_khong_thay > 0 && <R t="↳ KHÔNG thấy tiền về" v={so(bc.ck_khong_thay)} am />}
      <R t="Thẻ" v={so(bc.the)} /><R t="Ví" v={so(bc.vi)} />
      <R t="Tổng" v={so(Number(bc.tien_mat) + Number(bc.chuyen_khoan) + Number(bc.the) + Number(bc.vi))} lon />
    </The>
    <The ten="Nợ và đơn đặt"><R t="Ghi nợ mới" v={so(bc.ghi_no)} /><R t="Thu nợ cũ" v={so(bc.thu_no)} /><R t="Thu đơn đặt" phu="Tiền cọc và tiền lấy bánh" v={so(bc.thu_don)} /></The>
  </>
);
const CtLai = ({ d: { bc } }) => (
  <>
    {bc.chua_co_gia_von > 0 && <p className="bq-nhac">Còn {so(bc.chua_co_gia_von)} món chưa có giá vốn, nên lãi ở đây đang cao hơn thật.</p>}
    <The><R t="Doanh thu thuần" v={so(bc.doanh_thu)} /><R t="Giá vốn hàng bán" v={tru(bc.gia_von)} /><R t="Lãi gộp" v={so(bc.doanh_thu - bc.gia_von)} lon />
      <R t="Hàng huỷ (giá vốn)" v={tru(bc.huy_gia_von)} am={bc.huy_gia_von > 0} /><R t="Lãi gộp sau huỷ" v={so(bc.doanh_thu - bc.gia_von - bc.huy_gia_von)} lon /></The>
  </>
);
const CtHuy = ({ d: { huy }, store }) => (!huy ? <The><Rong>Chưa tải được phần huỷ. Bấm nút tải lại ở góc trên.</Rong></The> : (
  <>
    <The ten="Hoá đơn đã huỷ">
      {huy.hd.length > 0 ? <R t={`${so(huy.hd.length)} hoá đơn`} v={so(huy.hdTien)} lon am /> : <Rong>Không huỷ hoá đơn nào</Rong>}
      {huy.hd.map((h) => <R key={h.id} t={h.code} v={so(h.total)} am phu={<>{h.cancelled_by_name} huỷ {ngayGio(h.cancelled_at)}{!store && ` · ${h.store_location}`}<br />Lý do: {h.cancel_reason}<br />{(h.pos_invoice_lines || []).map((l) => `${so(l.qty)} × ${l.name}${l.size ? ` ${l.size}` : ''}`).join(', ')}</>} />)}
    </The>
    <The ten="Món huỷ ở bàn (chưa tính tiền)">
      {huy.monSl > 0 ? <R t={`${so(huy.monSl)} phần`} v={so(huy.monTien)} lon am /> : <Rong>Không huỷ món nào</Rong>}
      {huy.mon.map((h, i) => <R key={i} t={<>{h.sl} × {h.mon}{h.da_ra && <em className="bq-nhan">Đã ra món</em>}</>} v={so(h.tien)} am phu={<>{h.ten} huỷ {ngayGio(h.luc)} · {String(h.don).replace(/-/g, '\u2011')}<br />Lý do: {h.ly_do}</>} />)}
    </The>
  </>
));
const CtNhom = ({ d: { ban } }) => (!ban ? <The><Rong>Cửa hàng này không bán theo bàn.</Rong></The> : (
  <><The>{(ban.nhom || []).map((n) => <R key={n.ten} t={n.ten} phu={`${so(n.sl)} phần · ${so(n.so_hd)} hoá đơn`} v={so(n.tien)} />)}</The>
    <p className="bq-phu">Cộng lại đúng bằng doanh thu thuần. Hoá đơn có cả mì và bánh thì tính ở cả hai dòng.</p></>
));
const CtMon = ({ d: { bc } }) => <The>{(bc.theo_mon || []).map((m, i) => <R key={i} t={`${i + 1}. ${m.ten}`} phu={`Đã bán ${so(m.sl)}`} v={so(m.tien)} />)}{!(bc.theo_mon || []).length && <Rong>Chưa bán món nào</Rong>}</The>;
const CtNv = ({ d: { bc } }) => <The>{(bc.theo_nv || []).map((n) => <R key={n.ten} t={n.ten} phu={`${so(n.so_hd)} hoá đơn`} v={so(n.tien)} />)}{!(bc.theo_nv || []).length && <Rong>Chưa ai bán hoá đơn nào</Rong>}</The>;
const CtHang = ({ d: { bc } }) => <The>{(bc.huy_hang || []).map((h) => <R key={h.ten} t={h.ten} v={`${so(h.sl)} cái`} am />)}{!(bc.huy_hang || []).length && <Rong>Không xuất huỷ món nào</Rong>}</The>;
const CtCa = ({ d: { bc } }) => <The>{(bc.chenh_ca || []).map((c) => <R key={c.ma} t={c.ma} phu={`${c.nguoi || ''}${c.duyet ? ' · đã duyệt' : ''}`} v={`${c.chenh > 0 ? '+' : ''}${so(c.chenh)}`} am={c.chenh < 0} />)}{!(bc.chenh_ca || []).length && <Rong>Không ca nào lệch tiền</Rong>}</The>;
const CtMo = ({ d: { mo }, store }) => (!mo ? <The><Rong>Chưa tải được. Bấm nút tải lại ở góc trên.</Rong></The> : (
  <><The>{mo.length > 0 ? <R t={`${so(mo.length)} đơn`} v={so(mo.reduce((t, x) => t + x.tien, 0))} lon /> : <Rong>Không còn bàn nào chưa thu tiền</Rong>}
    {mo.map((x) => <R key={x.id} t={<>{x.ten}{x.cu && <em className="bq-nhan">Từ hôm trước</em>}</>} v={so(x.tien)} am={x.cu} phu={`${so(x.phan)} phần · ${x.daRa ? 'đã ra hết món' : 'còn món chưa ra'} · mở ${baoLau(x.luc)}${x.nguoi ? ` · ${x.nguoi}` : ''}${store ? '' : ` · ${x.cn}`}`} />)}</The>
    <p className="bq-phu">Đây là các đơn đang mở ngay lúc này, không theo kỳ đang chọn.</p></>
));
const TRANG = { mo: ['Bàn chưa thu tiền', CtMo], doanh_thu: ['Doanh thu', CtDoanhThu], tien: ['Tiền thu', CtTien], lai: ['Lãi gộp', CtLai], huy: ['Huỷ hoá đơn, huỷ món', CtHuy], nhom: ['Võ Kí và bánh', CtNhom],
  mon: ['Món bán chạy', CtMon], nv: ['Theo nhân viên', CtNv], hang: ['Hàng xuất huỷ', CtHang], ca: ['Ca lệch tiền', CtCa] };

export default function BaoCaoThat({ chiNhanh, uid, laGD, dienThoai, soTb = 0, onMo }) {
  const [k, setK] = useState(() => ({ ky: 'hom_nay', tu: ngayO(Date.now()), den: ngayO(Date.now()) }));
  const [tatCa, setTatCa] = useState(false);
  const [trang, setTrang] = useState(null);
  const [hienLai, setHienLai] = useState(false);
  const [lan, setLan] = useState(0);
  const store = tatCa ? null : chiNhanh;
  let ab = null; let loiNgay = '';
  try { ab = khoang(k); } catch (e) { loiNgay = e.message; }
  const khoaCua = (x) => [uid, laGD ? 'gd' : 'ql', store || '*', x[0], x[1]].join('|');
  const khoa = ab && khoaCua(ab);
  const { d, cu, loi } = useSoLieu(khoa, () => taiKy(store, ab[0], ab[1]), lan);
  // Xem xong kỳ đầu thì tải sẵn 1 tuần + 1 tháng, lúc bấm là có ngay.
  const coSo = !!d;
  useEffect(() => {
    if (!coSo) return undefined;
    const h = setTimeout(async () => {
      for (const ky of ['7_ngay', '30_ngay']) { const x = khoangKy(ky); const kh = khoaCua(x); if (!KHO.has(kh)) await layVao(kh, () => taiKy(store, x[0], x[1])).catch(() => {}); }
    }, 400);
    return () => clearTimeout(h);
  }, [coSo, store, uid, laGD]); // eslint-disable-line react-hooks/exhaustive-deps
  const dongTrang = useCallback(() => setTrang(null), []);
  useEffect(() => {
    if (!trang) return undefined;
    const f = (e) => { if (e.key === 'Escape') dongTrang(); };
    window.addEventListener('keydown', f); return () => window.removeEventListener('keydown', f);
  }, [trang, dongTrang]);

  const mo = cu || loiNgay ? 'mo' : '';
  const nhanNgay = ab ? (ab[1] - ab[0] <= 90000000 ? ngayDu(ab[0]) : `${ngayDu(ab[0])} – ${ngayDu(ab[1] - 1)}`) : '';
  const nutTai = <button type="button" className="bq-ic" aria-label="Tải lại" onClick={() => setLan((x) => x + 1)}><RefreshCw size={22} /></button>;
  const bao = (loiNgay || loi) && <p className="kv-loi" role="alert">{loiNgay || loi}</p>;
  const bc = d?.bc;
  const [dtSo, dtDv] = gonTien(bc?.doanh_thu);
  const [laiSo, laiDv] = gonTien(bc ? bc.doanh_thu - bc.gia_von : 0);
  const tien = bc ? Number(bc.tien_mat) + Number(bc.chuyen_khoan) + Number(bc.the) + Number(bc.vi) : 0;
  const ck = bc ? Number(bc.ck_cho) + Number(bc.ck_khong_thay) : 0;
  const huy = d?.huy; const tongChenh = (bc?.chenh_ca || []).reduce((t, c) => t + Number(c.chenh), 0);
  const slHang = (bc?.huy_hang || []).reduce((t, h) => t + Number(h.sl), 0);
  const nhomDau = d?.ban?.nhom?.[0];
  const oDs = bc ? [
    ['tien', 'Tiền thu', Wallet, so(tien), ck > 0 ? `${so(ck)} chờ xác nhận` : 'Tiền mặt, chuyển khoản…', '', ck > 0],
    ['huy', 'Đã huỷ', Ban, huy ? so(huy.hdTien + huy.monTien) : '—', huy ? `${so(huy.hd.length)} hoá đơn · ${so(huy.monSl)} món` : 'Chưa tải được', huy && (huy.hd.length || huy.monSl) ? 'do' : ''],
    nhomDau && ['mo', 'Bàn chưa thu tiền', Clock, d.mo ? so(d.mo.reduce((t, x) => t + x.tien, 0)) : '—', !d.mo ? 'Chưa tải được' : d.mo.some((x) => x.cu) ? `${so(d.mo.filter((x) => x.cu).length)} đơn từ hôm trước` : d.mo.length ? `${so(d.mo.length)} đơn đang mở` : 'Đã thu hết', '', !!d.mo?.some((x) => x.cu)],
    nhomDau && ['nhom', nhomDau.ten, Store, so(nhomDau.tien), `${so(nhomDau.sl)} phần · bánh ${so(d.ban.nhom[1]?.tien)}`, ''],
    ['mon', 'Món bán chạy', Flame, bc.theo_mon?.[0]?.ten || 'Chưa bán', bc.theo_mon?.[0] ? `Đã bán ${so(bc.theo_mon[0].sl)}` : 'Chưa có món nào', 'chu'],
    ['nv', 'Theo nhân viên', Users, bc.theo_nv?.[0]?.ten || 'Chưa bán', bc.theo_nv?.[0] ? `Bán nhiều nhất · ${so(bc.theo_nv[0].tien)}` : 'Chưa có hoá đơn', 'chu'],
    ['hang', 'Hàng xuất huỷ', PackageX, `${so(slHang)} cái`, slHang ? `${so(bc.huy_hang.length)} loại` : 'Không huỷ món nào', slHang ? 'do' : ''],
    ['ca', 'Ca lệch tiền', Scale, bc.chenh_ca?.length ? `${tongChenh > 0 ? '+' : ''}${so(tongChenh)}` : '0', bc.chenh_ca?.length ? `${so(bc.chenh_ca.length)} ca lệch` : 'Không ca nào lệch', bc.chenh_ca?.length ? 'do' : ''],
  ].filter(Boolean) : [];
  const [tenTrang, Ct] = TRANG[trang] || [];

  return (
    <>
      <main className={`bq ${dienThoai ? 'dt' : ''}`}>
        <div className="bq-dau">
          <header>
            <div className="bq-logo"><span>S</span><b>Tổng quan</b></div>
            {nutTai}
            {onMo && <button type="button" className="bq-ic" aria-label="Thông báo" onClick={() => onMo('tb')}><Bell size={24} />{soTb > 0 && <i>{soTb > 99 ? '99+' : soTb}</i>}</button>}
          </header>
          <div className="bq-loc">
            <label><select value={tatCa ? '*' : ''} onChange={(e) => setTatCa(e.target.value === '*')} aria-label="Cửa hàng"><option value="">{chiNhanh}</option><option value="*">Tất cả cửa hàng</option></select><ChevronDown size={16} /></label>
            <span>{nhanNgay}</span>
          </div>
          <ThanhKy k={k} setK={setK} />
          {bao}
          <div className={`bq-nd ${mo}`} aria-busy={cu}>
            <div className={`bq-chinh ${laGD ? '' : 'mot'}`}>
              <button type="button" onClick={() => setTrang('doanh_thu')} disabled={!bc}>
                <small>{bc ? so(bc.so_hd) : '…'} hoá đơn <ChevronRight size={16} /></small>
                <p><b>{bc ? dtSo : '…'}</b> {bc && dtDv}</p>
                <em>{bc ? soVoiTruoc(bc) : ' '}</em>
              </button>
              {laGD && <div>
                <small>Lãi gộp <button type="button" className="bq-mat" aria-label={hienLai ? 'Ẩn lãi gộp' : 'Hiện lãi gộp'} onClick={() => setHienLai((v) => !v)}>{hienLai ? <Eye size={20} /> : <EyeOff size={20} />}</button></small>
                <button type="button" className="bq-lai" onClick={() => setTrang('lai')} disabled={!bc}><p><b>{!bc ? '…' : hienLai ? laiSo : '*** ***'}</b> {bc && hienLai && laiDv}</p>
                  <em>{bc?.chua_co_gia_von ? `${so(bc.chua_co_gia_von)} món chưa có giá vốn` : 'Xem chi tiết'}</em></button>
              </div>}
              <p className="tra"><Undo2 size={16} /> {bc ? so(bc.tra_hang?.so) : '…'} đơn trả hàng - <b>{bc ? so(bc.tra_hang?.tra_khach) : '…'}</b></p>
            </div>
          </div>
        </div>
        <div className={`bq-nd ${mo}`}>
          <div className="bq-luoi">
            {oDs.map(([m, ten, Ic, v, phu, mau, phuDo]) => (
              <button key={m} type="button" onClick={() => setTrang(m)}>
                <small><Ic size={18} /> <span>{ten}</span><ChevronRight size={16} /></small><b className={mau}>{v}</b><em className={phuDo ? 'do' : ''}>{phu}</em>
              </button>
            ))}
            {!bc && !loi && !loiNgay && Array.from({ length: 6 }, (_, i) => <i key={i} className="bq-cho" />)}
          </div>
        </div>
      </main>
      {Ct && (
        <div className="bq-man" onClick={dongTrang}>
          <div className="bq-trang" role="dialog" aria-modal="true" aria-label={tenTrang} onClick={(e) => e.stopPropagation()}>
            <div className="bq-trang-dau">
              <header><button type="button" className="bq-ic" aria-label="Quay lại" onClick={dongTrang}><ChevronLeft size={26} /></button><b>{tenTrang}<small>{store || 'Tất cả cửa hàng'} · {nhanNgay}</small></b>{nutTai}</header>
              <ThanhKy k={k} setK={setK} />
            </div>
            <div className="bq-than">{bao}<div className={`bq-nd ${mo}`} aria-busy={cu}>{d && <Ct d={d} store={store} khoaGoc={khoa} ab={ab} lan={lan} cuCha={cu} />}{!d && !loi && !loiNgay && <Rong>Đang tải…</Rong>}</div></div>
          </div>
        </div>
      )}
    </>
  );
}
