// Barcha vaqtlar Toshkent vaqtida (Asia/Tashkent, UTC+5, yozgi vaqtsiz).
// Bazada timestamptz (UTC) saqlanadi; brauzerning vaqt mintaqasi hisobga olinmaydi.
export const TZ = "Asia/Tashkent";
const OFFSET_MS = 5 * 3600 * 1000;

// <input type="datetime-local"> qiymati (Toshkent vaqti) -> ISO, masalan "2026-12-15T09:00:00+05:00"
export const fromInput = (s: string): string | null => (s ? `${s.length === 16 ? s + ":00" : s}+05:00` : null);

// ISO (UTC) -> <input type="datetime-local"> qiymati (Toshkent vaqti)
export const toInput = (iso?: string | null): string =>
  iso ? new Date(new Date(iso).getTime() + OFFSET_MS).toISOString().slice(0, 16) : "";

// Ko'rsatish uchun: 15.12.2026, 09:00
export const fmt = (iso: string | number | Date): string =>
  new Date(iso).toLocaleString("ru-RU", { timeZone: TZ, day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit" });

export function countdown(ms: number): string {
  const m = Math.max(0, Math.ceil(ms / 60000));
  const d = Math.floor(m / 1440), h = Math.floor((m % 1440) / 60);
  return [d && `${d} kun`, h && `${h} soat`, `${m % 60} daqiqa`].filter(Boolean).join(" ");
}
