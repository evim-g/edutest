// Matndan test yaratish. Namuna:
// 1. Poytaxt qaysi?
// A) Samarqand
// *B) Toshkent (2)
//
// 2. Mustaqillik kuni qachon?
// Qabul: 1-sentabr (1); 1 sentyabr (0.5)
export type Option = { body: string; points: number };
export type Question = { body: string; kind: "single" | "multi" | "open" | "survey"; options: Option[]; score_mode: "max" | "sum" };

// "Javob (1.5)" yoki "Javob (1,5)" -> matn va ball
function split(s: string): { body: string; points?: number } {
  const m = s.trim().match(/^(.*?)\s*\((\d+(?:[.,]\d+)?)\)$/);
  return m ? { body: m[1], points: Number(m[2].replace(",", ".")) } : { body: s.trim() };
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
    // [Hisoblash: eng balandi] yoki [Hisoblash: qo'shiladi]
    let mode: Question["score_mode"] | undefined;
    const options: (Option & { letter: string })[] = [];
    let accept: string[] = [];
    for (const line of lines) {
      const h = line.match(/^\[hisoblash:\s*(.+?)\]$/i);
      if (h) { mode = /qo.?sh|sum/i.test(h[1]) ? "sum" : "max"; continue; }
      const o = line.match(/^(\*)?\s*([A-Z])\)\s*(.+)$/i);
      if (line.toLowerCase().startsWith("qabul:")) accept = line.slice(6).split(";").filter((x) => x.trim());
      else if (o) {
        const { body, points } = split(o[3]);
        options.push({ letter: o[2].toUpperCase(), body, points: points ?? (o[1] ? 1 : 0) });
      } else body += "\n" + line;
    }

    // Variantsiz "Qabul" -> ochiq savol
    if (!options.length && accept.length) {
      return { body, score_mode: mode ?? "max", kind: "open", options: accept.map(split).map((a) => ({ body: a.body, points: a.points ?? 1 })) };
    }
    // Variantli "Qabul: A (1.5)" -> harf bo'yicha ball
    for (const a of accept.map(split)) {
      const found = options.find((o) => o.letter === a.body.toUpperCase());
      if (found) found.points = a.points ?? 1;
    }
    const correct = options.filter((o) => o.points > 0).length;
    return {
      body,
      score_mode: mode ?? (correct > 1 ? "sum" : "max"),
      kind: correct > 1 ? "multi" : correct === 1 ? "single" : "survey",
      options: options.map(({ body, points }) => ({ body, points })),
    };
  });
}
