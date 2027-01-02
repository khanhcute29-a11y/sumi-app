import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { ArrowLeftRight, Check, ChevronLeft, ChevronRight, CircleCheck, LayoutGrid, Minus, Pencil, Plus, ReceiptText, RefreshCw, Search, Settings, ShoppingBag, StickyNote, Trash2, X } from 'lucide-react';
import { supabase } from '../../../lib/supabaseClient';
import { goi, chuLoi, laLoiMang, maMoi } from './posThat';
import { ChonQuay, HopT } from './QuayThat';
import { danhDauBan } from '../../../lib/capNhatApp';
import { baoLau, chuaTra, conMon, donHomTruoc, giaMon, laMangDi, sttDon, tomTatDon } from './donBanLogic';
import './don-ban.css';

// BÁN THEO BÀN — Võ Kí Mì Gia trong Vĩnh Phú 41 (02/01/2027). Mọi máy ở quầy thấy chung 1 danh sách đơn.
// Ghi món, chuyển bàn, huỷ món… ở đây; tính tiền thì đưa món qua khung thanh toán có sẵn của Bán tại quầy.
const so = (n) => Math.round(Number(n) || 0).toLocaleString('en-US');
const gio = (t) => new Date(t).toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit' });
const GHI_CHU_NHANH = ['Sợi dai', 'Sợi mềm', 'Khô', 'Nước riêng', 'Ít mì', 'Nhiều mì', 'Không hành', 'Không giá', 'Không tiêu', 'Ít béo'];
const LY_DO_MON = ['Khách đổi món', 'Ghi nhầm món', 'Hết món', 'Khách chờ lâu'];
const LY_DO_DON = ['Khách bỏ về', 'Ghi nhầm bàn', 'Khách đổi ý'];
const loiGui = (e) => (laLoiMang(e) ? 'Mất mạng — chưa lưu được. Có mạng thì bấm lại.' : chuLoi(e));

// Đọc đơn đang mở + danh sách bàn. Realtime chỉ để biết "có thay đổi" rồi đọc lại; mạng chập chờn mất tín hiệu thì 15 giây tự đọc lại.
export function useDonBan(chiNhanh, bat) {
  const [dl, setDl] = useState({ ban: [], don: [], xong: false, loi: '' });
  const luot = useRef(0);
  const nap = useCallback(async () => {
    if (!bat) return;
    const l = ++luot.current;
    const [b, d] = await Promise.all([
      supabase.from('pos_ban_an').select('*').eq('store_location', chiNhanh).eq('an', false).order('thu_tu').order('ten'),
      supabase.from('pos_don_ban').select('*, mon:pos_don_mon(*)').eq('store_location', chiNhanh).eq('trang_thai', 'mo').order('created_at', { ascending: false }),
    ]).catch((e) => [{ error: e }, { error: e }]);
    if (l !== luot.current) return;
    const loi = b.error || d.error;
    if (loi) { setDl((x) => ({ ...x, loi: laLoiMang(loi) ? 'Mất mạng — danh sách có thể chưa mới nhất' : 'Chưa tải được đơn bàn, đang thử lại' })); return; }
    const xep = (x, y) => new Date(x.created_at) - new Date(y.created_at) || String(x.id).localeCompare(String(y.id));
    setDl({ ban: b.data || [], don: (d.data || []).map((x) => ({ ...x, mon: [...(x.mon || [])].sort(xep) })), xong: true, loi: '' });
  }, [chiNhanh, bat]);
  // Vừa lưu xong: hiện ngay kết quả database trả về, khỏi chờ đọc lại.
  const nhanDon = useCallback((d) => {
    luot.current += 1;
    setDl((x) => {
      const con = x.don.filter((y) => y.id !== d.id);
      return { ...x, don: d.trang_thai === 'mo' ? [d, ...con].sort((p, q) => String(q.created_at).localeCompare(String(p.created_at))) : con };
    });
  }, []);
  useEffect(() => {
    if (!bat) return undefined;
    setDl({ ban: [], don: [], xong: false, loi: '' });
    nap();
    let hen = null;
    const sau = () => { clearTimeout(hen); hen = setTimeout(nap, 250); };
    const kenh = supabase.channel(`don-ban-quay-v1-${maMoi().slice(0, 8)}`)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'pos_don_ban' }, sau)
      .subscribe();
    const t = setInterval(() => { if (!document.hidden) nap(); }, 15000);
    const hien = () => { if (!document.hidden) nap(); };
    document.addEventListener('visibilitychange', hien); window.addEventListener('online', hien);
    return () => {
      luot.current += 1; clearTimeout(hen); clearInterval(t); supabase.removeChannel(kenh);
      document.removeEventListener('visibilitychange', hien); window.removeEventListener('online', hien);
    };
  }, [nap, bat]);
  return { ...dl, nap, nhanDon };
}

function NutLyDo({ ds, chon, onChon }) {
  return <div className="db-goi-y">{ds.map((l) => <button key={l} type="button" className={chon === l ? 'on' : ''} onClick={() => onChon(l)}>{l}</button>)}</div>;
}

function SoLuong({ sl, toiThieu = 1, toiDa = 200, onDoi, ten }) {
  return (
    <span className="db-sl">
      <button type="button" aria-label={`Bớt ${ten}`} disabled={sl <= toiThieu} onClick={() => onDoi(sl - 1)}><Minus size={18} /></button>
      <b>{sl}</b>
      <button type="button" aria-label={`Thêm ${ten}`} disabled={sl >= toiDa} onClick={() => onDoi(sl + 1)}><Plus size={18} /></button>
    </span>
  );
}

function HopGhiChu({ tieuDe, dau, onLuu, onDong }) {
  const [chu, setChu] = useState(dau || '');
  const ds = chu.split(',').map((x) => x.trim()).filter(Boolean);
  const bat = (g) => setChu((ds.includes(g) ? ds.filter((x) => x !== g) : [...ds, g]).join(', '));
  return (
    <HopT tieuDe={tieuDe} onDong={onDong} chan={<><button type="button" className="bhq-nut phu" onClick={onDong}>Bỏ qua</button><button type="button" className="bhq-nut chinh" onClick={() => onLuu(chu.trim())}>Xong</button></>}>
      <div className="db-goi-y">{GHI_CHU_NHANH.map((g) => <button key={g} type="button" className={ds.includes(g) ? 'on' : ''} onClick={() => bat(g)}>{g}</button>)}</div>
      <label className="bhq-nhan">Ghi chú khác<input className="bhq-o" value={chu} maxLength={200} onChange={(e) => setChu(e.target.value)} placeholder="VD: ít bánh, thêm ớt" /></label>
    </HopT>
  );
}

// ── Chọn món: chạm món để thêm; cùng 1 món khác ghi chú thì tách thành phần riêng ──
function ChonMon({ tieuDe, mangDi, donMoi, matHang, onGui, onLui }) {
  const [q, setQ] = useState('');
  const nhomDs = useMemo(() => [...new Set(matHang.map((m) => m.danhMuc))], [matHang]);
  const [nhom, setNhom] = useState('');
  const [nhap, setNhap] = useState([]); // [{ id, pid, sl, ghi_chu }]
  const [khach, setKhach] = useState('');
  const [ghi, setGhi] = useState(null);
  const [dang, setDang] = useState(false);
  const [loi, setLoi] = useState('');
  const [hoiRoi, setHoiRoi] = useState(false);
  const nhomHien = nhom || nhomDs[0] || '';
  const khongDau = (s) => String(s).normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/gi, 'd').toLowerCase();
  const t = khongDau(q.trim());
  const ds = t ? matHang.filter((m) => khongDau(`${m.ten} ${m.ma}`).includes(t)) : nhomHien === '*' ? matHang : matHang.filter((m) => m.danhMuc === nhomHien);
  const theoPid = new Map(matHang.map((m) => [m.pid, m]));
  const coMon = nhap.length > 0;
  useEffect(() => { danhDauBan('chon-mon', coMon); return () => danhDauBan('chon-mon', false); }, [coMon]); // có bản app mới thì đợi gửi món xong
  const soPhan = nhap.reduce((a, x) => a + x.sl, 0);
  const tien = nhap.reduce((a, x) => a + x.sl * (theoPid.get(x.pid)?.gia || 0), 0);
  const them = (m) => {
    setHoiRoi(false);
    setNhap((cu) => {
      const i = cu.findIndex((x) => x.pid === m.pid && !x.ghi_chu);
      return i >= 0 ? cu.map((x, j) => (j === i ? { ...x, sl: Math.min(x.sl + 1, 200) } : x)) : [...cu, { id: maMoi(), pid: m.pid, sl: 1, ghi_chu: '' }];
    });
  };
  const doi = (id, sl) => setNhap((cu) => (sl < 1 ? cu.filter((x) => x.id !== id) : cu.map((x) => (x.id === id ? { ...x, sl } : x))));
  const gui = async () => {
    if (!nhap.length || dang) return;
    setDang(true); setLoi('');
    try { await onGui({ mon: nhap.map((x) => ({ id: x.id, product_id: x.pid, sl: x.sl, ghi_chu: x.ghi_chu || null })), khach: khach.trim() || null }); } catch (e) { setLoi(loiGui(e)); setDang(false); }
  };
  const lui = () => { if (nhap.length && !hoiRoi) { setHoiRoi(true); return; } onLui(); };
  return (
    <div className="db-trang">
      <header className="db-dau"><button type="button" aria-label="Quay lại" disabled={dang} onClick={lui}><ChevronLeft size={26} /></button><h1>{tieuDe}<small>Chọn món</small></h1></header>
      {hoiRoi && <div className="db-nhac do" role="alert">Chưa gửi {soPhan} phần vừa chọn.<button type="button" onClick={onLui}>Bỏ, không gửi</button><button type="button" onClick={() => setHoiRoi(false)}>Ở lại</button></div>}
      <div className="db-loc">
        {mangDi && donMoi && <label className="db-tim"><ShoppingBag size={18} /><input value={khach} maxLength={80} onChange={(e) => setKhach(e.target.value)} placeholder="Tên / số điện thoại khách (không bắt buộc)" aria-label="Khách mang đi" /></label>}
        <label className="db-tim"><Search size={18} /><input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Tìm món" aria-label="Tìm món" />{q && <button type="button" aria-label="Xoá chữ tìm" onClick={() => setQ('')}><X size={18} /></button>}</label>
        {!t && <div className="db-nhom">{[...nhomDs, '*'].map((n) => <button key={n} type="button" className={n === nhomHien ? 'on' : ''} onClick={() => setNhom(n)}>{n === '*' ? 'Tất cả' : n}</button>)}</div>}
      </div>
      <div className="db-cuon">
        {ds.map((m) => {
          const cua = nhap.filter((x) => x.pid === m.pid);
          return (
            <div key={m.ma} className={`db-mon-chon ${cua.length ? 'on' : ''}`}>
              <button type="button" className="ten" onClick={() => them(m)}><span>{m.ten}</span><b>{so(m.gia)}</b><i><Plus size={20} /></i></button>
              {cua.map((x) => (
                <div key={x.id} className="phan">
                  <button type="button" className={`gc ${x.ghi_chu ? 'co' : ''}`} onClick={() => setGhi(x)}><Pencil size={15} /><span>{x.ghi_chu || 'Ghi chú'}</span></button>
                  <SoLuong sl={x.sl} toiThieu={0} ten={m.ten} onDoi={(sl) => doi(x.id, sl)} />
                </div>
              ))}
            </div>
          );
        })}
        {!ds.length && <p className="db-trong">Không tìm thấy món nào</p>}
      </div>
      <footer className="db-chan">
        {loi && <p className="kv-loi" role="alert">{loi}</p>}
        <button type="button" className="db-nut chinh" disabled={!nhap.length || dang} onClick={gui}>{dang ? 'Đang gửi…' : nhap.length ? `Gửi món · ${soPhan} phần · ${so(tien)}` : 'Chạm vào món để chọn'}</button>
      </footer>
      {ghi && <HopGhiChu tieuDe={`Ghi chú · ${theoPid.get(ghi.pid)?.ten || ''}`} dau={ghi.ghi_chu} onDong={() => setGhi(null)}
        onLuu={(g) => { setNhap((cu) => cu.map((x) => (x.id === ghi.id ? { ...x, ghi_chu: g } : x))); setGhi(null); }} />}
    </div>
  );
}

// ── Chi tiết 1 đơn ──
function ChiTietDon({ d, ten, theoId, banDs, dons, nhan, nhanDon, nap, onLui, onThemMon, onTinhTien, onMoDon, bayGio }) {
  const [hop, setHop] = useState(null);
  const [dang, setDang] = useState(false);
  const [loi, setLoi] = useState('');
  const tt = tomTatDon(d, theoId);
  const cu = donHomTruoc(d, bayGio);
  const lam = async (viec, sau) => {
    if (dang) return;
    setDang(true); setLoi('');
    try { const r = await viec(); nhanDon(r); setHop(null); sau?.(r); } catch (e) { setLoi(loiGui(e)); if (!laLoiMang(e)) nap(); }
    setDang(false);
  };
  const moHop = (h) => { setLoi(''); setHop(h); };
  const mon = hop?.mon ? d.mon.find((m) => m.id === hop.mon) : null;
  const hienHop = { dang, loi };
  return (
    <div className="db-trang">
      <header className="db-dau"><button type="button" aria-label="Quay lại" onClick={onLui}><ChevronLeft size={26} /></button>
        <h1>{ten}<small>{d.ma} · {gio(d.created_at)} · {baoLau(d.created_at, bayGio)}{d.mo_boi_ten ? ` · ${d.mo_boi_ten}` : ''}</small></h1>
        <button type="button" className="chu" onClick={() => moHop({ loai: 'chuyen' })}><ArrowLeftRight size={18} />Chuyển / gộp</button></header>
      <div className="db-cuon">
        <button type="button" className={`db-ghi-don ${d.ghi_chu || d.khach ? 'co' : ''}`} onClick={() => moHop({ loai: 'ghi_don' })}><StickyNote size={17} /><span>{[d.khach, d.ghi_chu].filter(Boolean).join(' · ') || 'Thêm tên khách / ghi chú cho đơn'}</span><ChevronRight size={18} /></button>
        {cu && <div className="db-nhac do" role="alert"><span>Đơn này còn từ hôm trước. {tt.daTraHet ? 'Đã trả đủ tiền, bấm Trả bàn.' : 'Thu tiền hoặc huỷ đơn'} rồi mới ghi khách mới.</span></div>}
        {tt.chuaRa > 0 && <div className="db-nhac"><span>Còn <b>{tt.chuaRa}</b> phần chưa ra</span><button type="button" disabled={dang} onClick={() => lam(() => goi('pos_don_ra_mon', { p_don: d.id, p_mon: d.mon.filter((m) => conMon(m) > 0 && !m.da_ra).map((m) => m.id), p_ra: true }))}>Ra hết rồi</button></div>}
        {loi && !hop && <p className="kv-loi" role="alert">{loi}</p>}
        <ul className="db-ds-mon">
          {d.mon.map((m) => {
            const con = conMon(m); const cho = chuaTra(m);
            return (
              <li key={m.id} className={`${con ? '' : 'huy'} ${m.da_ra ? 'ra' : ''}`}>
                <button type="button" className="tick" disabled={!con || dang} aria-pressed={m.da_ra} aria-label={m.da_ra ? `${m.ten} đã ra` : `Đánh dấu ${m.ten} đã ra`}
                  onClick={() => lam(() => goi('pos_don_ra_mon', { p_don: d.id, p_mon: [m.id], p_ra: !m.da_ra }))}><i>{m.da_ra && <Check size={18} strokeWidth={3} />}</i></button>
                <button type="button" className="than" disabled={!con} onClick={() => moHop({ loai: 'mon', mon: m.id })}>
                  <span className="t"><b>{con || m.sl}</b> × {m.ten}</span>
                  <span className="g">{so(giaMon(m, theoId) * (con || m.sl))}</span>
                  {m.ghi_chu && <em>📝 {m.ghi_chu}</em>}
                  <small>{gio(m.created_at)} {m.them_boi_ten || ''}{con > 0 && m.da_tra > 0 ? <i className="la"> · {cho ? `đã trả tiền ${m.da_tra}/${con}` : 'đã trả tiền'}</i> : null}</small>
                  {(m.huy || []).map((h) => <small key={h.id} className="do">Huỷ {h.sl} · {h.ly_do} · {h.ten} {gio(h.luc)}</small>)}
                </button>
              </li>
            );
          })}
        </ul>
      </div>
      <footer className="db-chan">
        <div className="tong"><span>{tt.phan} phần{tt.traMotPhan ? ` · đã trả ${so(tt.tong - tt.conThu)}` : ''}</span><b>{tt.daTraHet ? 'Đã trả đủ ' : tt.traMotPhan ? 'Còn ' : ''}{so(tt.daTraHet ? tt.tong : tt.conThu)}</b></div>
        <div className={`hang ${tt.phanChuaTra > 1 ? 'bon' : ''}`}>
          {!tt.daTraHet && <button type="button" className="db-nut huy" onClick={() => moHop({ loai: 'huy_don' })}><Trash2 size={18} />Huỷ đơn</button>}
          {!cu && <button type="button" className="db-nut vien" onClick={onThemMon}><Plus size={19} />Thêm món</button>}
          {tt.phanChuaTra > 1 && <button type="button" className="db-nut vien" onClick={() => moHop({ loai: 'tach' })}>Tách bill</button>}
          {tt.phanChuaTra > 0
            ? <button type="button" className="db-nut chinh" onClick={() => { const l = onTinhTien(d, Object.fromEntries(d.mon.filter((m) => chuaTra(m)).map((m) => [m.id, chuaTra(m)]))); if (l) setLoi(l); }}><ReceiptText size={19} />Thanh toán</button>
            : <button type="button" className="db-nut la" disabled={dang} onClick={() => lam(() => goi('pos_don_dong', { p_don: d.id }), () => { nhan(laMangDi(d) ? 'Đã giao khách' : `${ten} đã trống`); onLui(); })}><CircleCheck size={19} />{laMangDi(d) ? 'Đã giao khách' : 'Trả bàn'}</button>}
        </div>
      </footer>

      {hop?.loai === 'mon' && mon && <HopMon key={mon.id} m={mon} {...hienHop} onDong={() => setHop(null)}
        onGhiChu={() => moHop({ loai: 'ghi_mon', mon: mon.id })} onRa={() => lam(() => goi('pos_don_ra_mon', { p_don: d.id, p_mon: [mon.id], p_ra: !mon.da_ra }))}
        onHuy={(sl, ly, khoa) => lam(() => goi('pos_don_huy_mon', { p_don: d.id, p_mon: mon.id, p_sl: sl, p_ly_do: ly, p_khoa: khoa }), () => nhan(`Đã huỷ ${sl} ${mon.ten}`))} />}
      {hop?.loai === 'ghi_mon' && mon && <HopGhiChu tieuDe={`Ghi chú · ${mon.ten}`} dau={mon.ghi_chu} onDong={() => setHop(null)}
        onLuu={(g) => lam(() => goi('pos_don_ghi_chu', { p_don: d.id, p_mon: mon.id, p_ghi_chu: g }))} />}
      {hop?.loai === 'ghi_don' && <HopGhiDon d={d} {...hienHop} onDong={() => setHop(null)} onLuu={(k, g) => lam(() => goi('pos_don_ghi_chu', { p_don: d.id, p_mon: null, p_ghi_chu: g, p_khach: k }))} />}
      {hop?.loai === 'chuyen' && <HopChuyen d={d} ten={ten} banDs={banDs} dons={dons} {...hienHop} onDong={() => setHop(null)}
        onChon={(ban, gop) => lam(() => goi('pos_don_chuyen', { p_don: d.id, p_ban: ban?.id || null, p_gop: gop }), (r) => {
          nhan(gop ? `Đã gộp vào ${ban.ten}` : `Đã chuyển sang ${ban?.ten || 'mang đi'}`);
          if (r.id !== d.id) { nap(); onMoDon(r.id); }
        })} />}
      {hop?.loai === 'tach' && <HopTach d={d} theoId={theoId} onDong={() => setHop(null)} onTiep={(chon) => { const l = onTinhTien(d, chon); setHop(null); if (l) setLoi(l); }} />}
      {hop?.loai === 'huy_don' && <HopHuyDon ten={ten} tt={tt} {...hienHop} onDong={() => setHop(null)}
        onHuy={(ly) => lam(() => goi('pos_don_huy', { p_don: d.id, p_ly_do: ly }), () => { nhan(`Đã huỷ đơn ${ten}`); onLui(); })} />}
    </div>
  );
}

function HopMon({ m, dang, loi, onDong, onGhiChu, onRa, onHuy }) {
  const toiDa = chuaTra(m);
  const [huy, setHuy] = useState(false);
  const [sl, setSl] = useState(1);
  const [ly, setLy] = useState('');
  const khoa = useRef(maMoi());
  return (
    <HopT tieuDe={m.ten} onDong={dang ? undefined : onDong}
      chan={huy ? <><button type="button" className="bhq-nut phu" disabled={dang} onClick={() => setHuy(false)}>Không huỷ</button><button type="button" className="bhq-nut chinh do" disabled={dang || ly.trim().length < 2} onClick={() => onHuy(Math.min(sl, toiDa), ly.trim(), khoa.current)}>{dang ? 'Đang huỷ…' : `Huỷ ${Math.min(sl, toiDa)} phần`}</button></> : null}>
      {!huy ? (
        <div className="db-chon">
          <button type="button" disabled={dang} onClick={onRa}><Check size={20} />{m.da_ra ? 'Chưa ra món (bỏ dấu)' : 'Đã ra món'}</button>
          <button type="button" disabled={dang} onClick={onGhiChu}><Pencil size={20} />{m.ghi_chu ? 'Sửa ghi chú' : 'Thêm ghi chú'}</button>
          {toiDa > 0 ? <button type="button" className="do" onClick={() => setHuy(true)}><Trash2 size={20} />Huỷ món</button> : <p className="bhq-ghi">Món này đã trả tiền. Muốn huỷ thì huỷ hoá đơn trước.</p>}
        </div>
      ) : (
        <>
          {toiDa > 1 && <div className="db-hang-sl"><span>Huỷ mấy phần?</span><SoLuong sl={Math.min(sl, toiDa)} toiDa={toiDa} ten="phần huỷ" onDoi={setSl} /></div>}
          <p className="bhq-ghi">Lý do huỷ (bắt buộc, có lưu tên bạn):</p>
          <NutLyDo ds={LY_DO_MON} chon={ly} onChon={setLy} />
          <input className="bhq-o" value={ly} maxLength={200} onChange={(e) => setLy(e.target.value)} placeholder="Lý do khác" aria-label="Lý do huỷ món" />
        </>
      )}
      {loi && <p className="kv-loi" role="alert">{loi}</p>}
    </HopT>
  );
}

function HopGhiDon({ d, dang, loi, onDong, onLuu }) {
  const [khach, setKhach] = useState(d.khach || '');
  const [g, setG] = useState(d.ghi_chu || '');
  return (
    <HopT tieuDe="Khách và ghi chú đơn" onDong={dang ? undefined : onDong} chan={<><button type="button" className="bhq-nut phu" disabled={dang} onClick={onDong}>Bỏ qua</button><button type="button" className="bhq-nut chinh" disabled={dang} onClick={() => onLuu(khach.trim(), g.trim())}>{dang ? 'Đang lưu…' : 'Lưu'}</button></>}>
      <label className="bhq-nhan">Tên / số điện thoại khách<input className="bhq-o" value={khach} maxLength={80} onChange={(e) => setKhach(e.target.value)} placeholder="Không bắt buộc" /></label>
      <label className="bhq-nhan">Ghi chú đơn<input className="bhq-o" value={g} maxLength={200} onChange={(e) => setG(e.target.value)} placeholder="VD: ra món cùng lúc" /></label>
      {loi && <p className="kv-loi" role="alert">{loi}</p>}
    </HopT>
  );
}

function HopChuyen({ d, ten, banDs, dons, dang, loi, onDong, onChon }) {
  const [gop, setGop] = useState(null);
  if (gop) {
    return (
      <HopT tieuDe={`Gộp ${ten} vào ${gop.ten}?`} onDong={dang ? undefined : onDong} chan={<><button type="button" className="bhq-nut phu" disabled={dang} onClick={() => setGop(null)}>Chọn lại</button><button type="button" className="bhq-nut chinh" disabled={dang} onClick={() => onChon(gop, true)}>{dang ? 'Đang gộp…' : 'Gộp 2 đơn'}</button></>}>
        <p className="bhq-ghi">{gop.ten} đang có khách. Gộp xong, mọi món của <b>{ten}</b> nằm chung đơn <b>{gop.ten}</b> và không tách lại được.</p>
        {loi && <p className="kv-loi" role="alert">{loi}</p>}
      </HopT>
    );
  }
  return (
    <HopT tieuDe={`Chuyển ${ten} sang…`} onDong={dang ? undefined : onDong}>
      <div className="db-luoi nho">
        {banDs.filter((b) => b.id !== d.ban_id).map((b) => {
          const co = dons.some((x) => x.ban_id === b.id);
          return <button key={b.id} type="button" disabled={dang} className={`db-ban ${co ? 'co' : ''}`} onClick={() => (co ? setGop(b) : onChon(b, false))}><b>{b.ten}</b><span>{co ? 'Gộp vào đây' : 'Bàn trống'}</span></button>;
        })}
        {!laMangDi(d) && <button type="button" disabled={dang} className="db-ban" onClick={() => onChon(null, false)}><b>Mang đi</b><span>Khách lấy về</span></button>}
      </div>
      {loi && <p className="kv-loi" role="alert">{loi}</p>}
    </HopT>
  );
}

function HopTach({ d, theoId, onDong, onTiep }) {
  const [chon, setChon] = useState({});
  const ds = d.mon.filter((m) => chuaTra(m) > 0);
  const tien = ds.reduce((a, m) => a + (chon[m.id] || 0) * giaMon(m, theoId), 0);
  const gui = Object.fromEntries(Object.entries(chon).filter(([, n]) => n > 0));
  return (
    <HopT tieuDe="Tách bill — chọn món trả lần này" onDong={onDong} chan={<><button type="button" className="bhq-nut phu" onClick={onDong}>Bỏ qua</button><button type="button" className="bhq-nut chinh" disabled={!Object.keys(gui).length} onClick={() => onTiep(gui)}>Tính tiền {tien ? so(tien) : ''}</button></>}>
      {ds.map((m) => (
        <div key={m.id} className="db-hang-sl"><span>{m.ten}{m.ghi_chu ? <em> · {m.ghi_chu}</em> : null}<small>{so(giaMon(m, theoId))} · còn {chuaTra(m)} phần</small></span>
          <SoLuong sl={chon[m.id] || 0} toiThieu={0} toiDa={chuaTra(m)} ten={m.ten} onDoi={(n) => setChon((x) => ({ ...x, [m.id]: n }))} /></div>
      ))}
    </HopT>
  );
}

function HopHuyDon({ ten, tt, dang, loi, onDong, onHuy }) {
  const [ly, setLy] = useState('');
  return (
    <HopT tieuDe={`Huỷ đơn ${ten}?`} onDong={dang ? undefined : onDong} chan={<><button type="button" className="bhq-nut phu" disabled={dang} onClick={onDong}>Không huỷ</button><button type="button" className="bhq-nut chinh do" disabled={dang || ly.trim().length < 2} onClick={() => onHuy(ly.trim())}>{dang ? 'Đang huỷ…' : 'Huỷ đơn'}</button></>}>
      <p className="bhq-ghi">{tt.phanChuaTra ? `Huỷ ${tt.phanChuaTra} phần chưa trả tiền (${so(tt.conThu)}) và trả bàn.` : 'Đóng đơn này.'} Máy lưu tên bạn và lý do.</p>
      <NutLyDo ds={LY_DO_DON} chon={ly} onChon={setLy} />
      <input className="bhq-o" value={ly} maxLength={200} onChange={(e) => setLy(e.target.value)} placeholder="Lý do khác" aria-label="Lý do huỷ đơn" />
      {loi && <p className="kv-loi" role="alert">{loi}</p>}
    </HopT>
  );
}

function HopSuaBan({ banDs, dons, chiNhanh, onDong, nap }) {
  const [ten, setTen] = useState('');
  const [sua, setSua] = useState(null); // { id, ten }
  const [dang, setDang] = useState(false);
  const [loi, setLoi] = useState('');
  const luu = async (id, t, an = false) => {
    setDang(true); setLoi('');
    try { await goi('pos_luu_ban_an', { p_store: chiNhanh, p_id: id, p_ten: t, p_an: an }); await nap(); setSua(null); if (!id) setTen(''); } catch (e) { setLoi(loiGui(e)); }
    setDang(false);
  };
  return (
    <HopT tieuDe="Danh sách bàn" onDong={dang ? undefined : onDong}>
      <div className="db-them-ban"><input className="bhq-o" value={ten} maxLength={30} onChange={(e) => setTen(e.target.value)} placeholder={`VD: Bàn ${banDs.length + 1}`} aria-label="Tên bàn mới" /><button type="button" className="bhq-nut chinh" disabled={dang || !ten.trim()} onClick={() => luu(null, ten)}>Thêm bàn</button></div>
      {loi && <p className="kv-loi" role="alert">{loi}</p>}
      {banDs.map((b) => (sua?.id === b.id ? (
        <div key={b.id} className="db-them-ban"><input className="bhq-o" autoFocus value={sua.ten} maxLength={30} onChange={(e) => setSua({ ...sua, ten: e.target.value })} aria-label={`Tên mới của ${b.ten}`} /><button type="button" className="bhq-nut chinh" disabled={dang || !sua.ten.trim()} onClick={() => luu(b.id, sua.ten)}>Lưu</button></div>
      ) : (
        <div key={b.id} className="db-hang-sl"><span>{b.ten}</span><span className="db-hai"><button type="button" className="bhq-nut phu" disabled={dang} onClick={() => setSua({ id: b.id, ten: b.ten })}>Đổi tên</button>
          <button type="button" className="bhq-nut phu" disabled={dang || dons.some((d) => d.ban_id === b.id)} onClick={() => luu(b.id, b.ten, true)}>Cất bàn</button></span></div>
      )))}
    </HopT>
  );
}

// Quầy bán theo bàn: có người mở ca rồi thì người khác vào bán chung luôn, khỏi nhận ca.
export function VaoCaChung({ chiNhanh, dsQuay, onDoiChiNhanh, caMo, nguoi, onVao, onVeApp, onDong }) {
  return (
    <HopT tieuDe={`Vào bán · ${chiNhanh}`} onDong={onDong} chan={<><button type="button" className="bhq-nut phu" onClick={onVeApp}>Về app Sumi</button><button type="button" className="bhq-nut chinh" onClick={onVao}>Vào bán chung</button></>}>
      <ChonQuay chiNhanh={chiNhanh} dsQuay={dsQuay} onDoi={onDoiChiNhanh} />
      <p className="bhq-ghi">Chào {nguoi}. {caMo.opened_by_name || 'Đồng nghiệp'} đã mở ca lúc {gio(caMo.opened_at)}. Cả quầy bán chung ca và két này, bạn thu tiền thì hoá đơn ghi tên bạn.</p>
    </HopT>
  );
}

export default function DonBan({ chiNhanh, matHang, dienThoai, quanLy, nhan, donMo, setDonMo, onTinhTien, bayGio }) {
  const { ban, don, xong, loi, nap, nhanDon } = useDonBan(chiNhanh, true);
  const [tab, setTab] = useState('ban');
  const [loc, setLoc] = useState('tat_ca');
  const [chon, setChon] = useState(null); // đang chọn món: { donId?, banId?, mangDi? }
  const [taoMo, setTaoMo] = useState(false);
  const [suaBan, setSuaBan] = useState(false);
  const thuc = useMemo(() => matHang.map((m) => (m.pid ? m : { ...m, pid: String(m.id).split(':')[0] })), [matHang]);
  const theoId = useMemo(() => new Map(thuc.map((m) => [m.pid, m])), [thuc]);
  const tenBan = (id) => ban.find((b) => b.id === id)?.ten || 'Bàn';
  const tenDon = (d) => (laMangDi(d) ? `Mang đi ${sttDon(d)}` : tenBan(d.ban_id));
  const dMo = don.find((d) => d.id === donMo) || null;
  useEffect(() => { if (donMo && xong && !loi && !dMo && !chon) setDonMo(null); }, [donMo, xong, loi, dMo, chon, setDonMo]); // máy khác đã đóng đơn này
  const maDonMoi = useRef(null);
  const moChon = (c) => { maDonMoi.current = maMoi(); setTaoMo(false); setChon(c); };
  const banDangChon = chon?.banId ? ban.find((b) => b.id === chon.banId) : null;
  const guiMon = async ({ mon, khach }) => {
    const d = await goi('pos_don_gui', { p: { id: chon.donId || maDonMoi.current, store: chiNhanh, ban_id: chon.banId || null, khach, mon } });
    nhanDon(d); setDonMo(d.id); setChon(null);
    nhan(`Đã gửi ${mon.reduce((a, x) => a + x.sl, 0)} phần · ${laMangDi(d) ? `Mang đi ${sttDon(d)}` : tenBan(d.ban_id)}`);
  };
  const taiBan = don.filter((d) => !laMangDi(d)); const mangDi = don.filter(laMangDi);
  const dsDon = loc === 'tai_ban' ? taiBan : loc === 'mang_di' ? mangDi : don;
  const banTrong = ban.filter((b) => !taiBan.some((d) => d.ban_id === b.id)).length;

  const danhSach = (
    <div className="db-trang db-chinh">
      <div className="db-tabs" role="tablist">
        <button type="button" role="tab" aria-selected={tab === 'ban'} className={tab === 'ban' ? 'on' : ''} onClick={() => setTab('ban')}><LayoutGrid size={19} />Bàn</button>
        <button type="button" role="tab" aria-selected={tab === 'don'} className={tab === 'don' ? 'on' : ''} onClick={() => setTab('don')}><ReceiptText size={19} />Đơn{don.length ? <i>{don.length}</i> : null}</button>
        <button type="button" className="ic" aria-label="Tải lại" onClick={nap}><RefreshCw size={19} /></button>
        {quanLy && <button type="button" className="ic" aria-label="Sửa danh sách bàn" onClick={() => setSuaBan(true)}><Settings size={19} /></button>}
      </div>
      {loi && <div className="db-nhac do" role="status">{loi}</div>}
      {tab === 'ban' ? (
        <div className="db-cuon">
          <div className="db-tom"><span>Đơn đang mở: <b>{don.length}</b></span><span>Bàn trống: <b>{banTrong}/{ban.length}</b></span></div>
          <div className="db-luoi">
            {ban.map((b) => {
              const d = taiBan.find((x) => x.ban_id === b.id);
              const tt = d && tomTatDon(d, theoId);
              return (
                <button key={b.id} type="button" className={`db-ban ${d ? 'co' : ''} ${tt?.daTraHet ? 'da-tra' : ''} ${d && donHomTruoc(d, bayGio) ? 'cu' : ''}`} onClick={() => (d ? setDonMo(d.id) : moChon({ banId: b.id }))}>
                  <b>{b.ten}</b>
                  {d ? <><span>{tt.daTraHet ? 'Đã trả tiền' : so(tt.conThu)}</span><small>{donHomTruoc(d, bayGio) ? 'Đơn hôm trước' : baoLau(d.created_at, bayGio)}{tt.chuaRa ? ` · chờ ${tt.chuaRa} phần` : ''}</small>{d.ghi_chu && <em>📝 {d.ghi_chu}</em>}</> : <span>Bàn trống</span>}
                </button>
              );
            })}
          </div>
          {!ban.length && <p className="db-trong">{xong ? 'Chưa có bàn nào' : 'Đang tải…'}</p>}
        </div>
      ) : (
        <div className="db-cuon">
          <div className="db-nhom">{[['tat_ca', 'Tất cả', don.length], ['tai_ban', 'Tại bàn', taiBan.length], ['mang_di', 'Mang đi', mangDi.length]].map(([k, l, n]) => <button key={k} type="button" className={loc === k ? 'on' : ''} onClick={() => setLoc(k)}>{l}{n ? <i>{n}</i> : null}</button>)}</div>
          {dsDon.map((d) => {
            const tt = tomTatDon(d, theoId);
            return (
              <button key={d.id} type="button" className={`db-the ${laMangDi(d) ? 'mang-di' : ''} ${d.id === donMo ? 'on' : ''}`} onClick={() => setDonMo(d.id)}>
                <span className="loai">{laMangDi(d) ? 'MANG ĐI' : 'TẠI BÀN'}</span><span className="luc">{donHomTruoc(d, bayGio) ? 'Đơn hôm trước' : baoLau(d.created_at, bayGio)}</span>
                <b className="ten">{tenDon(d)}</b><b className="tien">{so(tt.daTraHet ? tt.tong : tt.conThu)}</b>
                <span className="mon">{d.mon.filter((m) => conMon(m) > 0).map((m) => <span key={m.id} className={m.da_ra ? 'ra' : ''}>{m.da_ra ? '✓ ' : ''}{conMon(m)} × {m.ten}{m.ghi_chu ? <em> ({m.ghi_chu})</em> : null}</span>)}</span>
                {(d.khach || d.ghi_chu) && <em className="gc">📝 {[d.khach, d.ghi_chu].filter(Boolean).join(' · ')}</em>}
                {(tt.daTraHet || tt.traMotPhan) && <span className="tt">{tt.daTraHet ? 'Đã trả tiền' : `Đã trả ${so(tt.tong - tt.conThu)}`}</span>}
              </button>
            );
          })}
          {!dsDon.length && <p className="db-trong">{xong ? 'Chưa có đơn nào đang mở' : 'Đang tải…'}</p>}
        </div>
      )}
      <button type="button" className="db-tao" onClick={() => setTaoMo(true)}><Plus size={22} />Tạo đơn</button>
    </div>
  );
  const ben = chon ? (
    <ChonMon key={maDonMoi.current} tieuDe={chon.donId ? (dMo ? tenDon(dMo) : '') : banDangChon ? banDangChon.ten : 'Mang đi'} mangDi={!chon.banId} donMoi={!chon.donId} matHang={thuc} onGui={guiMon} onLui={() => setChon(null)} />
  ) : dMo ? (
    <ChiTietDon key={dMo.id} d={dMo} ten={tenDon(dMo)} theoId={theoId} banDs={ban} dons={don} nhan={nhan} nhanDon={nhanDon} nap={nap} bayGio={bayGio} onMoDon={setDonMo}
      onLui={() => setDonMo(null)} onThemMon={() => moChon({ donId: dMo.id, banId: dMo.ban_id })} onTinhTien={(d, c) => onTinhTien(d, c, tenDon(d), theoId)} />
  ) : null;
  return (
    <div className={`db ${dienThoai ? 'dt' : 'pc'}`}>
      {(!dienThoai || !ben) && danhSach}
      {ben || (!dienThoai && <div className="db-trang db-cho"><LayoutGrid size={44} /><p>Chọn bàn để ghi món hoặc xem đơn</p></div>)}
      {taoMo && (
        <HopT tieuDe="Tạo đơn mới" onDong={() => setTaoMo(false)}>
          <button type="button" className="db-nut mang-di" onClick={() => moChon({ mangDi: true })}><ShoppingBag size={20} />Khách mang đi</button>
          <p className="bhq-ghi">Hoặc chọn bàn trống:</p>
          <div className="db-luoi nho">{ban.filter((b) => !taiBan.some((d) => d.ban_id === b.id)).map((b) => <button key={b.id} type="button" className="db-ban" onClick={() => moChon({ banId: b.id })}><b>{b.ten}</b><span>Bàn trống</span></button>)}</div>
        </HopT>
      )}
      {suaBan && <HopSuaBan banDs={ban} dons={taiBan} chiNhanh={chiNhanh} nap={nap} onDong={() => setSuaBan(false)} />}
    </div>
  );
}
