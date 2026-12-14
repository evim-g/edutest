import * as XLSX from "xlsx";

export type SurveyQuestion = { id?: string; body: string; kind: string; options: { id?: string; body: string }[] };
export type SurveyRow = { class: string | null; answers: Record<string, string[]> | null };
export const TEACHERS = "O‘qituvchilar";

// "Ha", "ha " va "HA" bir xil; turli apostroflar ham birlashadi
const norm = (s: string) => s.normalize("NFKC").toLowerCase().replace(/[\u2018\u2019\u02bb\u02bc`´]/g, "'").replace(/\s+/g, " ").trim();

const classKey = (c: string): [number, number, string] => {
  if (c === TEACHERS) return [1, 0, c];
  const m = c.match(/^(\d+)-?(.*)$/);
  return m ? [0, Number(m[1]), m[2]] : [0, 999, c];
};
const byClass = (a: string, b: string) => {
  const x = classKey(a), y = classKey(b);
  return x[0] - y[0] || x[1] - y[1] || x[2].localeCompare(y[2]);
};

export function buildSurveyWorkbook(questions: SurveyQuestion[], rows: SurveyRow[]) {
  const cls = (r: SurveyRow) => (r.class || TEACHERS).trim();
  const classes = [...new Set(rows.map(cls))].sort(byClass);

  // Sinf bo'yicha qatnashganlar (tugatganlar)
  const perClass = new Map<string, number>();
  for (const r of rows) perClass.set(cls(r), (perClass.get(cls(r)) ?? 0) + 1);

  const total: (string | number)[][] = [["№", "Savol", "Javob varianti", "Tanlangan soni", "Foiz (%)", "Savolga javob berganlar"]];
  const open: (string | number)[][] = [["№", "Savol", "Javob matni", "Necha marta yozilgan"]];
  const cross: (string | number)[][] = [["№", "Savol", "Javob varianti", ...classes, "Jami"]];

  questions.forEach((q, qi) => {
    const n = qi + 1;
    const ans = rows.map((r) => ({ c: cls(r), a: (q.id && r.answers?.[q.id]) || [] }));
    if (q.kind === "open") {
      const groups = new Map<string, { text: string; count: number }>();
      let answered = 0;
      for (const { a } of ans) {
        const text = (a[0] ?? "").trim();
        if (!text) continue;
        answered++;
        const g = groups.get(norm(text));
        if (g) g.count++; else groups.set(norm(text), { text, count: 1 });
      }
      total.push([n, q.body, "(yozma javob — «Ochiq javoblar» varag‘ida)", answered, "", answered]);
      const list = [...groups.values()].sort((x, y) => y.count - x.count);
      if (!list.length) open.push([n, q.body, "(javob yo‘q)", 0]);
      list.forEach((g, i) => open.push([n, i === 0 ? q.body : "", g.text, g.count]));
      return;
    }
    const answered = ans.filter(({ a }) => a.length > 0).length;
    q.options.forEach((o, oi) => {
      const count = ans.filter(({ a }) => o.id && a.includes(o.id)).length;
      total.push([oi === 0 ? n : "", oi === 0 ? q.body : "", o.body, count, answered ? Math.round((count / answered) * 1000) / 10 : 0, oi === 0 ? answered : ""]);
      const byC = classes.map((c) => ans.filter((x) => x.c === c && o.id && x.a.includes(o.id)).length);
      cross.push([oi === 0 ? n : "", oi === 0 ? q.body : "", o.body, ...byC, count]);
    });
  });

  const classSheet: (string | number)[][] = [["Sinf", "Qatnashgan o‘quvchilar soni"], ...classes.map((c) => [c, perClass.get(c) ?? 0]), ["Jami", rows.length]];

  const wb = XLSX.utils.book_new();
  const add = (name: string, data: (string | number)[][], widths: number[]) => {
    const ws = XLSX.utils.aoa_to_sheet(data);
    ws["!cols"] = widths.map((wch) => ({ wch }));
    XLSX.utils.book_append_sheet(wb, ws, name);
  };
  add("Umumiy", total, [5, 50, 40, 16, 10, 22]);
  add("Ochiq javoblar", open, [5, 50, 50, 20]);
  add("Sinflar", classSheet, [20, 28]);
  add("Sinf × savol", cross, [5, 50, 40, ...classes.map(() => 10), 8]);
  return wb;
}
