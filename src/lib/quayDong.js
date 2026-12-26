import { useEffect, useSyncExternalStore } from 'react';
import { supabase } from './supabaseClient';

// Chi nhánh đang đóng cửa (migration 202612261020). Database là nơi quyết định và chặn thật;
// ở đây chỉ để ẩn khỏi các ô chọn. Mở lại trong database là app tự hiện lại, không cần cập nhật.
const KHOA = 'sumi-quay-dang-dong';
const chuan = (s) => String(s || '').trim().toLowerCase(); // chấm công ghi "Quốc lộ 13", bán hàng ghi "Quốc Lộ 13"
const doc = () => { try { const d = JSON.parse(localStorage.getItem(KHOA) || '[]'); return Array.isArray(d) ? d : []; } catch { return []; } };
let ds = doc(); // nhớ trên máy để mở app lúc mất mạng vẫn ẩn đúng
let lucHoi = 0;
const nghe = new Set();

async function hoi() {
  if (Date.now() - lucHoi < 60000) return;
  lucHoi = Date.now();
  try {
    const { data, error } = await supabase.rpc('pos_quay_dang_dong');
    if (error || !Array.isArray(data)) return; // chưa chạy SQL / mất mạng: giữ như cũ
    if (JSON.stringify(data) === JSON.stringify(ds)) return;
    ds = data;
    try { localStorage.setItem(KHOA, JSON.stringify(ds)); } catch { /* trình duyệt chặn bộ nhớ */ }
    nghe.forEach((f) => f());
  } catch { /* mất mạng: giữ như cũ */ }
}

export const quayDangDong = (ten) => ds.some((d) => chuan(d) === chuan(ten));
export const boQuayDong = (danhSach) => danhSach.filter((t) => !quayDangDong(t));

const dangKy = (f) => { nghe.add(f); return () => nghe.delete(f); };
// Gọi ở màn có ô chọn chi nhánh: hỏi database lúc mở màn / quay lại app, có đổi thì vẽ lại.
export function useQuayDong() {
  const d = useSyncExternalStore(dangKy, () => ds);
  useEffect(() => {
    hoi();
    const f = () => { if (document.visibilityState === 'visible') hoi(); };
    document.addEventListener('visibilitychange', f);
    return () => document.removeEventListener('visibilitychange', f);
  }, []);
  return d;
}
