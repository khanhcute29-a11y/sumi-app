import React, { useState } from 'react';
import { supabase } from '../../lib/supabaseClient';

// Nút bật / tắt quyền "Bán tại quầy" của 1 nhân viên — bấm là lưu ngay, không cần nút Lưu hồ sơ.
// Chỉ hiện với Giám đốc chính; database cũng tự kiểm lại (RPC pos_bat_ban_hang, migration 202612261000).
export default function NutBanHang({ hoSo, dangBat, onDoi }) {
  const [dangLuu, setDangLuu] = useState(false);
  const [tin, setTin] = useState(null); // { loi: boolean, chu: string }

  const doi = async () => {
    const bat = !dangBat;
    setDangLuu(true);
    setTin(null);
    try {
      const { data, error } = await supabase.rpc('pos_bat_ban_hang', { p_profile: hoSo.id, p_bat: bat });
      if (error) throw error;
      onDoi(hoSo.id, bat);
      setTin({
        loi: false,
        chu: bat
          ? 'Đã bật. Nhân viên tắt hẳn app rồi mở lại là bán được.'
          : `Đã tắt. Không vào ca mới và không ra hoá đơn mới được nữa.${data?.ca_dang_mo ? ` Đang mở ca ${data.ca_dang_mo} ở ${data.quay} — nhắc nhân viên kết ca, đếm két.` : ''}`,
      });
    } catch (e) {
      const chuaCo = e?.code === 'PGRST202' || e?.code === '42883';
      const matMang = /fetch|network|load failed/i.test(e?.message || '');
      setTin({ loi: true, chu: chuaCo ? 'Chưa bật được: cần chạy SQL của tính năng này trước.' : matMang ? 'Mất mạng — kiểm tra mạng rồi bấm lại.' : (e?.message || 'Chưa lưu được, bấm lại nhé.') });
    } finally {
      setDangLuu(false);
    }
  };

  return (
    <div style={{ background: 'var(--surface-card, #fff)', border: '1px solid var(--border-default)', borderRadius: 12, padding: '8px 12px' }}>
      <button
        type="button" role="switch" aria-checked={dangBat} disabled={dangLuu} onClick={doi}
        style={{
          display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 12, width: '100%', minHeight: 44,
          border: 0, background: 'none', padding: 0, textAlign: 'left', cursor: dangLuu ? 'default' : 'pointer', opacity: dangLuu ? 0.6 : 1,
        }}
      >
        <span>
          <span style={{ display: 'block', fontWeight: 800, fontSize: 15, color: 'var(--text-primary)' }}>🛒 Bán hàng tại quầy</span>
          <span style={{ display: 'block', fontSize: 12.5, color: dangBat ? '#087f5b' : 'var(--text-muted)', fontWeight: 700 }}>
            {dangLuu ? 'Đang lưu...' : dangBat ? 'Đang bật — được vào ca và bán' : 'Đang tắt — không bán được'}
          </span>
        </span>
        <span aria-hidden="true" style={{ flex: 'none', width: 52, height: 30, borderRadius: 15, padding: 3, boxSizing: 'border-box', background: dangBat ? '#2b8a3e' : '#c9bcae', transition: 'background .15s' }}>
          <span style={{ display: 'block', width: 24, height: 24, borderRadius: 12, background: '#fff', boxShadow: '0 1px 3px rgba(44,29,17,.3)', transform: dangBat ? 'translateX(22px)' : 'none', transition: 'transform .15s' }} />
        </span>
      </button>
      {tin && <div role="status" style={{ fontSize: 13, fontWeight: 700, marginTop: 4, color: tin.loi ? '#e03131' : '#087f5b' }}>{tin.chu}</div>}
    </div>
  );
}
