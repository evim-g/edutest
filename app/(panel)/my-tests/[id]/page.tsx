"use client";
import { useParams, useRouter } from "next/navigation";
import { Fragment, useEffect, useState } from "react";
import * as XLSX from "xlsx";
import { supabase } from "../../../../lib/auth";
import { parseTest, Question } from "../../../../lib/parser";
import { serializeTest } from "../../../../lib/serializer";

export default function Editor() {
  const id = String(useParams().id), isNew = id === "new";
  const router = useRouter();
  const [title, setTitle] = useState("");
  const [type, setType] = useState("nazorat");
  const [qs, setQs] = useState<Question[]>([]);
  const [text, setText] = useState("");
  const [test, setTest] = useState<any>();
  const [rows, setRows] = useState<any[]>([]);
  const [msg, setMsg] = useState("");
  const SAMPLE_TEST_PLACEHOLDER = `1. O‘zbekiston Respublikasining davlat tili qaysi?
    A) Rus tili
    *B) O‘zbek tili (2)
    C) Ingliz tili
    D) Fransuz tili

    2. Quyidagi jadvalni tahlil qiling:
    x = 5, y = 3 bo'lganda x * 2 + y ifoda nimaga teng?
    A) 10
    *B) 13
    C) 16
    D) 8

    3. Quyidagilardan qaysilari dasturlash tillari hisoblanadi?
    *A) Python (1.5)
    B) HTML
    *C) C++ (2,5)
    D) CSS
    [Hisoblash: qo'shiladi]

    4. Quyidagi qurilmalardan qaysilari xotira qurilmasi hisoblanadi?
    *A) SSD (3)
    *B) HDD (2)
    C) Klaviatura
    D) Sichqoncha
    [Hisoblash: eng balandi]

    5. O‘zbekiston Mustaqillik kuni qachon nishonlanadi?
    Qabul: 1-sentabr (2); 1 sentabr (2); 1-sentyabr (1,5); 1 sentyabr

    6. Harf orqali ball berish usuli:
    Qaysi sayyora Quyosh tizimida eng katta?
    A) Mars
    B) Yupiter
    C) Saturn
    D) Venera
    Qabul: B (3); C (1)

    7. Dars o‘tish uslubi sizga qanchalik ma'qul keldi?
    A) Juda ma'qul keldi
    B) Yaxshi
    C) Qoniqarli
    D) O‘zgartirish kerak`;
  useEffect(() => {
    if (isNew) return;
    (async () => {
      const { data: t } = await supabase.from("tests").select("*").eq("id", id).single();
      if (!t) return setMsg("Test topilmadi.");
      setTest(t); setTitle(t.title); setType(t.type);
      const { data } = await supabase.from("questions").select("*, options(*)").eq("test_id", id).order("ord").order("ord", { referencedTable: "options" });
      setQs((data ?? []) as Question[]);
      const r = await supabase.rpc("test_results", { p_test: id });
      setRows(r.data ?? []);
    })();
  }, [id, isNew]);

  const edit = (i: number, p: Partial<Question>) => setQs(qs.map((q, j) => (j === i ? { ...q, ...p } : q)));

  async function exportXlsxByClass() {
    // Sahifa ochilgandan keyin yuborilgan natijalar ham kirishi uchun qayta yuklaymiz
    const fresh = await supabase.rpc("test_results", { p_test: id });
    const all: any[] = fresh.data ?? rows;
    if (!all.length) return setMsg("Yuklab olish uchun natija yo‘q.");
    setRows(all);
    const wb = XLSX.utils.book_new();
    const groups = new Map<string, any[]>();
    const toRow = (r: any, idx: number) => ({ "№": idx + 1, "F.I.SH": r.full_name, "Sinf": r.class ?? "O‘qituvchilar",
      "Urinish": r.attempt_no, "Ball": r.score ?? "jarayonda", "Maks. ball": r.max_score ?? "", "Foiz": r.percent ?? "" });
    XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(all.map(toRow)), "Barchasi");

    for (const r of all) {
      const key = (r.class || "O‘qituvchilar").trim();
      const list = groups.get(key) ?? [];
      list.push(r);
      groups.set(key, list);
    }

    for (const [className, list] of groups.entries()) {
      const sheetRows = list.map((r, idx) => ({
        "№": idx + 1,
        "F.I.SH": r.full_name,
        "Sinf": r.class ?? "O‘qituvchilar",
        "Urinish": r.attempt_no,
        "Ball": r.score ?? "jarayonda", "Maks. ball": r.max_score ?? "", "Foiz": r.percent ?? "",
      }));
      const ws = XLSX.utils.json_to_sheet(sheetRows);
      const safeName = className.replace(/[\\/?*[\]:]/g, "_").slice(0, 31) || "Natijalar";
      XLSX.utils.book_append_sheet(wb, ws, safeName);
    }

    const fileBase = (title || test?.title || "natijalar").replace(/[\\/?*[\]:"]/g, "_");
    XLSX.writeFile(wb, `${fileBase}_sinflar_kesimida.xlsx`);
  }

  async function save() {
    const bad = qs.findIndex((q) => !q.body.trim() || q.options.some((o) => !o.body.trim()) ||
      q.options.length < (q.kind === "open" ? 1 : 2) || (q.kind !== "survey" && !q.options.some((o) => o.points > 0)));
    if (!title.trim() || !qs.length || bad >= 0) return setMsg(bad >= 0 ? `${bad + 1}-savolni tekshiring.` : "Nom va savol kiriting.");
    const { data, error } = await supabase.rpc("save_test", { p_id: isNew ? null : id, p_title: title, p_type: type, p_questions: qs });
    if (error) return setMsg(error.message);
    setMsg("Saqlandi.");
    if (isNew) router.replace(`/my-tests/${data}`);
  }

  async function publish(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const starts = new Date(String(f.get("starts"))), ends = new Date(String(f.get("ends")));
    const classes = String(f.get("classes")).toUpperCase().split(",").map((c) => c.trim()).filter(Boolean);
    const all = f.has("all"), teachers = f.has("teachers");
    if (ends <= starts) return setMsg("Tugash vaqti boshlanishdan keyin bo‘lsin.");
    if (!all && !teachers && !classes.length) return setMsg("Kimlar yechishini tanlang.");
    const pv = Math.floor(Number(f.get("per_variant")));
    if (!qs.length || !(pv >= 1 && pv <= qs.length)) return setMsg(`Bir variantdagi savollar soni 1 dan ${qs.length} gacha bo‘lsin.`);
    const { error } = await supabase.from("tests").update({ starts_at: starts.toISOString(), ends_at: ends.toISOString(),
      per_variant: pv >= qs.length ? null : pv, duration_min: Number(f.get("duration")), classes, all_classes: all, allow_teachers: teachers, published: true }).eq("id", id);
    setMsg(error?.message ?? "Test taqdim etildi.");
  }

  const local = (s?: string) => s ? new Date(Date.parse(s) - new Date().getTimezoneOffset() * 60000).toISOString().slice(0, 16) : "";

  return (<>
    <h1 className="mb-4 text-2xl font-bold">Test muharriri</h1>
    <div className="card mb-3">
      <input className="input" placeholder="Test nomi" value={title} onChange={(e) => setTitle(e.target.value)} />
      <select className="input" value={type} onChange={(e) => setType(e.target.value)}>
        <option value="nazorat">Nazorat ishi</option><option value="mashq">Mashg‘ulot testi</option><option value="sorov">So‘rovnoma</option>
      </select>
      <textarea className="input" rows={45} value={text} onChange={(e) => setText(e.target.value)}
        placeholder={SAMPLE_TEST_PLACEHOLDER} />
      <div className="flex flex-wrap gap-2">
        <button className="btn" onClick={() => { const p = parseTest(text); if (!p.length) return setMsg("Savol “1.” kabi raqam bilan boshlansin."); setQs([...qs, ...p]); setText(""); }}>Matndan qo‘shish</button>
        <button type="button" className="btn" onClick={() => { if (!qs.length) return setMsg("Matnga o‘tkazish uchun savol yo‘q."); setText(serializeTest(qs)); setMsg("Savollar matn maydoniga chiqarildi."); }}>Savollarni matnga chiqarish</button>
      </div>
    </div>
    {qs.map((q, i) => <div key={i} className="card mb-3">
      <textarea className="input" aria-label="Savol" value={q.body} onChange={(e) => edit(i, { body: e.target.value })} />
      <select className="input" value={q.kind} onChange={(e) => edit(i, { kind: e.target.value as Question["kind"] })}>
        <option value="single">Bir javobli</option><option value="multi">Ko‘p javobli</option><option value="open">Ochiq</option><option value="survey">So‘rovnoma</option>
      </select>
      <select className="input" value={q.score_mode} onChange={(e) => edit(i, { score_mode: e.target.value as "max" | "sum" })}>
        <option value="max">Eng baland ball</option><option value="sum">Ballar qo‘shiladi</option>
      </select>
      {q.options.map((o, k) => {
        const set = (p: object) => edit(i, { options: q.options.map((x, j) => (j === k ? { ...x, ...p } : x)) });
        return <div key={k} className="flex gap-2">
          <input className="input" aria-label="Variant" value={o.body} onChange={(e) => set({ body: e.target.value })} />
          <input className="input !w-24" aria-label="Ball" type="number" step="0.01" min="0" value={o.points} onChange={(e) => set({ points: Number(e.target.value) })} />
          <button aria-label="Variantni o‘chirish" onClick={() => edit(i, { options: q.options.filter((_, j) => j !== k) })}>✕</button>
        </div>;
      })}
      <button className="mr-4 underline" onClick={() => edit(i, { options: [...q.options, { body: "", points: 0 }] })}>Variant qo‘shish</button>
      <button className="text-red-700" onClick={() => setQs(qs.filter((_, j) => j !== i))}>Savolni o‘chirish</button>
    </div>)}
    <button className="mr-3 underline" onClick={() => setQs([...qs, { body: "", kind: "single", score_mode: "max", options: [{ body: "", points: 1 }, { body: "", points: 0 }] }])}>Qo‘lda savol qo‘shish</button>
    <button className="btn" onClick={save}>Saqlash</button>
    {msg && <p role="status" className="card my-3">{msg}</p>}
    {test && <>
      <form onSubmit={publish} className="card my-4">
        <h2 className="mb-2 font-bold">Taqdim etish</h2>
        <label>Boshlanish<input name="starts" type="datetime-local" required className="input" defaultValue={local(test.starts_at)} /></label>
        <label>Tugash<input name="ends" type="datetime-local" required className="input" defaultValue={local(test.ends_at)} /></label>
        <label>Davomiyligi (daqiqa)<input name="duration" type="number" min="1" required className="input" defaultValue={test.duration_min ?? 40} /></label>
        <label>Bir variantdagi savollar soni (jami: {qs.length})<input name="per_variant" type="number" min="1" max={qs.length} required className="input" key={qs.length} defaultValue={Math.min(test.per_variant ?? qs.length, qs.length)} /></label>
        <label>Sinflar (masalan: 8-A, 8-B)<input name="classes" className="input" defaultValue={test.classes.join(", ")} /></label>
        <label className="mr-4"><input name="all" type="checkbox" defaultChecked={test.all_classes} /> Barcha sinflar</label>
        <label className="mr-4"><input name="teachers" type="checkbox" defaultChecked={test.allow_teachers} /> O‘qituvchilar ham</label>
        <button className="btn">Taqdim etish</button>
      </form>
      <div className="card overflow-x-auto">
        <div className="mb-2 flex items-center justify-between gap-2">
          <h2 className="font-bold">Natijalar</h2>
          {!!rows.length && <button type="button" className="btn" onClick={exportXlsxByClass}>Excel (.xlsx) yuklash</button>}
        </div>
        {!rows.length ? <p>Hozircha natija yo‘q.</p> : <table className="w-full text-left"><tbody>
          {rows.map((r, i) => <Fragment key={i}>
            {r.class !== rows[i - 1]?.class && <tr><th colSpan={3} className="bg-slate-100 p-2">{r.class ?? "O‘qituvchilar"}</th></tr>}
            <tr className="border-b"><td className="p-2">{r.full_name}</td><td>{r.attempt_no}-urinish</td><td>{r.score ?? "jarayonda"}{r.percent != null && ` (${r.percent}%)`}</td></tr>
          </Fragment>)}
        </tbody></table>}
      </div>
    </>}
  </>);
}