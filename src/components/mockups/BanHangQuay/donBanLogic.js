// Bán theo bàn (Võ Kí Mì Gia trong Vĩnh Phú 41) — phần tính toán, không gọi mạng.
// Dòng món từ database: { id, product_id, ten, gia, sl, huy_sl, da_tra, ghi_chu, da_ra, huy: [{sl, ly_do, ten, luc}] }.

export const conMon = (m) => Math.max(m.sl - (m.huy_sl || 0), 0);              // còn sau khi huỷ
export const chuaTra = (m) => Math.max(m.sl - (m.huy_sl || 0) - (m.da_tra || 0), 0);
export const laMangDi = (d) => !d.ban_id;
export const sttDon = (d) => String(d.ma || '').split('-')[1] || '';

// Giá hiện tại theo thực đơn (đổi giá thì tính giá mới, giống lúc thanh toán); món không còn trong thực đơn → giá lúc ghi.
export const giaMon = (m, theoId) => theoId?.get(m.product_id)?.gia ?? Number(m.gia || 0);

export function tomTatDon(d, theoId) {
  let tong = 0; let conThu = 0; let phan = 0; let phanChuaTra = 0; let chuaRa = 0;
  for (const m of d.mon || []) {
    const g = giaMon(m, theoId); const c = conMon(m); const t = chuaTra(m);
    tong += g * c; conThu += g * t; phan += c; phanChuaTra += t;
    if (c > 0 && !m.da_ra) chuaRa += c;
  }
  return { tong, conThu, phan, phanChuaTra, chuaRa, daTraHet: phan > 0 && phanChuaTra === 0, traMotPhan: phanChuaTra > 0 && phanChuaTra < phan };
}

// Gom món được chọn thành dòng giỏ hàng (mỗi sản phẩm 1 dòng, ghép ghi chú) để đưa qua khung thanh toán có sẵn.
// chon: { [id món]: số phần }. Trả { dong, thieu } — thieu = tên món không còn trong thực đơn.
export function gomDong(mon, chon, theoId) {
  const dong = new Map(); const thieu = [];
  for (const m of mon) {
    const sl = Math.min(Number(chon[m.id]) || 0, chuaTra(m));
    if (!sl) continue;
    const h = theoId.get(m.product_id);
    if (!h) { thieu.push(m.ten); continue; }
    const cu = dong.get(h.ma);
    if (cu) { cu.sl += sl; if (m.ghi_chu && !cu.ghiChu.includes(m.ghi_chu)) cu.ghiChu = [cu.ghiChu, m.ghi_chu].filter(Boolean).join(', '); } else {
      dong.set(h.ma, { id: h.id, ma: h.ma, ten: h.ten, size: h.size, gia: h.gia, giaVon: h.giaVon, sl, giam: 0, giamKieu: 'vnd', ghiChu: m.ghi_chu || '', danhMuc: h.danhMuc, anh: h.anh });
    }
  }
  return { dong: [...dong.values()], thieu };
}

export function baoLau(t, bayGio = Date.now()) {
  const p = Math.floor((bayGio - new Date(t).getTime()) / 60000);
  if (p < 1) return 'vừa xong';
  if (p < 60) return `${p} phút`;
  if (p < 1440) return `${Math.floor(p / 60)} giờ${p % 60 ? ` ${p % 60}p` : ''}`;
  return `${Math.floor(p / 1440)} ngày`;
}
