// Có bản app mới: máy nào đang bán dở (giỏ có hàng, đang chọn món, đang thanh toán, đang đếm két) thì CHỜ xong
// mới tải lại trang, để không mất việc đang làm. Máy không bận thì tải lại ngay như trước.
const dangBan = new Set();
let hen = null;

export function danhDauBan(viec, co) { if (co) dangBan.add(viec); else dangBan.delete(viec); }

export function taiLaiKhiRanh(taiLai = () => window.location.reload()) {
  if (hen) return;
  if (!dangBan.size) { taiLai(); return; }
  hen = setInterval(() => { if (!dangBan.size) { clearInterval(hen); hen = null; taiLai(); } }, 3000);
}
