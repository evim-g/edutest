// Matndan test yaratish. Namuna:
// 1. Poytaxt qaysi? [B]
// A) Samarqand
// *B) Toshkent
//
// 2. Mustaqillik kuni qachon? [Q]
// Qabul: 1-sentabr; 1 sentabr
//
// Daraja belgisi savol matnining oxirida: [B] Bilish, [Q] Qo'llash, [M] Mulohaza.
// So'rovnomada daraja kerak emas (bo'lsa ham e'tiborga olinmaydi).
export type Level = "B" | "Q" | "M";
export const LEVELS: Level[] = ["B", "Q", "M"];
export const LEVEL_NAMES: Record<Level, string> = { B: "Bilish", Q: "Qo‘llash", M: "Mulohaza" };

export type Option = { id?: string; body: string; points: number };
// Faqat ikki tur: bitta to'g'ri javobli (single) va ochiq (open)
export type Question = { id?: string; body: string; kind: "single" | "open"; level: Level | null; options: Option[] };

// Daraja belgisi: lotin yoki kirill harflar
const LEVEL_MAP: Record<string, Level> = { B: "B", "Б": "B", Q: "Q", "Қ": "Q", "К": "Q", M: "M", "М": "M" };
const LEVEL_RE = /\s*\[\s*([A-Za-zБбҚқКкМм])\s*\]\s*$/;

// "Javob (1.5)" -> eski yozuvdagi ball qismi olib tashlanadi (ball endi darajadan olinadi)
function clean(s: string): string {
  return s.trim().replace(/\s*\(\d+(?:[.,]\d+)?\)$/, "").trim();
}

export function parseTest(text: string): Question[] {
  const blocks: { body: string; lines: string[] }[] = [];
  for (const raw of text.split("\n")) {
    const line = raw.trim();
    if (!line) continue;
    const q = line.match(/^\d+[.)]\s+(.*)$/);
    if (q) blocks.push({ body: q[1], lines: [] });
    else blocks.at(-1)?.lines.push(line);
  }

  return blocks.map(({ body, lines }): Question => {
    const options: { letter: string; body: string; correct: boolean }[] = [];
    let accept: string[] = [];
    for (const line of lines) {
      if (/^\[hisoblash:/i.test(line)) continue; // eski format: e'tiborsiz
      const o = line.match(/^(\*)?\s*([A-Z])\)\s*(.+)$/i);
      if (line.toLowerCase().startsWith("qabul:")) accept = line.slice(6).split(";").map(clean).filter(Boolean);
      else if (o) options.push({ letter: o[2].toUpperCase(), body: clean(o[3]), correct: !!o[1] });
      else body += "\n" + line;
    }

    // Daraja belgisi: savol matnining oxirgi qatorida
    let level: Level | null = null;
    const bl = body.split("\n");
    for (let i = bl.length - 1; i >= 0; i--) {
      const m = bl[i].match(LEVEL_RE);
      const lv = m && LEVEL_MAP[m[1].toUpperCase()];
      if (lv) { level = lv; bl[i] = bl[i].replace(LEVEL_RE, ""); break; }
    }
    body = bl.join("\n").trim();

    // Variantsiz savol -> ochiq. "Qabul:" — qabul qilinadigan javoblar
    if (!options.length) {
      return { body, kind: "open", level, options: accept.map((a) => ({ body: a, points: 1 })) };
    }
    // Variantli "Qabul: B" -> to'g'ri javob harfi
    for (const a of accept) {
      const found = options.find((o) => o.letter === a.toUpperCase());
      if (found) found.correct = true;
    }
    return { body, kind: "single", level, options: options.map((o) => ({ body: o.body, points: o.correct ? 1 : 0 })) };
  });
}
