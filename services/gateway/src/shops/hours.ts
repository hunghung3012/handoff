/**
 * Chuẩn hoá giờ mở cửa Google Maps (qua Serper: object "Thứ Hai" → "07:00–17:30", thứ tự lộn xộn, có thể tiếng Anh)
 * thành dữ liệu app vẽ thẳng: đang mở không, giờ hôm nay, 7 ngày Thứ 2 → Chủ nhật. Tính theo giờ Việt Nam (UTC+7,
 * không đổi giờ mùa hè) nên không lệch thứ theo múi giờ máy khách.
 */

export interface DayHours {
  /** "Thứ 2" … "Thứ 7", "Chủ nhật". */
  day: string;
  /** Nguyên văn Google ("07:00–17:30", "Mở cửa cả ngày", "Đóng cửa"); null = Google không có ngày này. */
  hours: string | null;
  isToday: boolean;
}

export interface NormalizedHours {
  /** true / false theo giờ VN; null = không có dữ liệu hoặc không đọc được giờ. */
  openNow: boolean | null;
  todayHours: string | null;
  /** Đúng 7 phần tử, Thứ 2 → Chủ nhật; null = tiệm không có giờ mở cửa. */
  weeklyHours: DayHours[] | null;
}

const DAY_LABELS = ['Thứ 2', 'Thứ 3', 'Thứ 4', 'Thứ 5', 'Thứ 6', 'Thứ 7', 'Chủ nhật'];

/** Tên thứ (vi / en, có dấu hoặc số) → 0 = Thứ 2 … 6 = Chủ nhật. */
const DAY_ALIASES: Record<string, number> = {
  'thứ hai': 0, 'thứ 2': 0, 'monday': 0, 'mon': 0,
  'thứ ba': 1, 'thứ 3': 1, 'tuesday': 1, 'tue': 1,
  'thứ tư': 2, 'thứ 4': 2, 'wednesday': 2, 'wed': 2,
  'thứ năm': 3, 'thứ 5': 3, 'thursday': 3, 'thu': 3,
  'thứ sáu': 4, 'thứ 6': 4, 'friday': 4, 'fri': 4,
  'thứ bảy': 5, 'thứ 7': 5, 'saturday': 5, 'sat': 5,
  'chủ nhật': 6, 'cn': 6, 'sunday': 6, 'sun': 6,
};

const ALL_DAY = /^(mở cửa cả ngày|mở cả ngày|open 24 hours|24\/7)$/i;
const CLOSED = /^(đóng cửa|đóng|closed)$/i;

/** "07:00–17:30, 13:00–17:00" → [[420, 1050], …] phút trong ngày; đóng qua nửa đêm thì end > 1440. null = không đọc được. */
function parseRanges(s: string): [number, number][] | null {
  const parts = s.split(/[,;]/).map((x) => x.trim()).filter(Boolean);
  const out: [number, number][] = [];
  for (const p of parts) {
    const m = /^(\d{1,2})[:.h](\d{2})\s*[–—-]\s*(\d{1,2})[:.h](\d{2})$/.exec(p);
    if (!m) return null;
    const a = Number(m[1]) * 60 + Number(m[2]);
    let b = Number(m[3]) * 60 + Number(m[4]);
    if (a > 1440 || b > 1440) return null;
    if (b <= a) b += 1440; // vd. 18:00–02:00
    out.push([a, b]);
  }
  return out.length ? out : null;
}

/** true/false: đang trong giờ mở của ngày; null: không đọc được. [minute] tính từ 00:00 của ngày đó (có thể > 1440). */
function openAt(hours: string | null | undefined, minute: number): boolean | null {
  if (hours == null) return null;
  const h = hours.trim();
  if (ALL_DAY.test(h)) return true;
  if (CLOSED.test(h)) return false;
  const ranges = parseRanges(h);
  if (!ranges) return null;
  return ranges.some(([a, b]) => minute >= a && minute < b);
}

export function normalizeHours(raw: Record<string, string> | null | undefined, now: Date = new Date()): NormalizedHours {
  const byDay: (string | null)[] = Array(7).fill(null);
  for (const [k, v] of Object.entries(raw ?? {})) {
    const i = DAY_ALIASES[k.trim().toLowerCase()];
    if (i !== undefined && typeof v === 'string' && v.trim()) byDay[i] = v.trim();
  }
  if (byDay.every((x) => x === null)) return { openNow: null, todayHours: null, weeklyHours: null };

  // Giờ VN: UTC+7. getUTCDay: 0 = Chủ nhật → đổi về 0 = Thứ 2.
  const vn = new Date(now.getTime() + 7 * 3_600_000);
  const today = (vn.getUTCDay() + 6) % 7;
  const minute = vn.getUTCHours() * 60 + vn.getUTCMinutes();
  const yesterday = (today + 6) % 7;

  let openNow = openAt(byDay[today], minute);
  // Ca qua nửa đêm của hôm qua (vd. 18:00–02:00) còn kéo sang sáng nay.
  const spill = byDay[yesterday] && !ALL_DAY.test(byDay[yesterday]!) ? parseRanges(byDay[yesterday]!) : null;
  if (openNow !== true && spill?.some(([, b]) => b > 1440 && minute + 1440 < b)) openNow = true;

  return {
    openNow,
    todayHours: byDay[today] ?? null,
    weeklyHours: DAY_LABELS.map((day, i) => ({ day, hours: byDay[i] ?? null, isToday: i === today })),
  };
}
