"use client";
import { useParams, useRouter } from "next/navigation";
import { Fragment, useEffect, useMemo, useState } from "react";
import * as XLSX from "xlsx";
import { supabase } from "../../../../lib/auth";
import { LEVELS, LEVEL_NAMES, Level, parseTest, Question } from "../../../../lib/parser";
import { serializeTest } from "../../../../lib/serializer";
import { fromInput, toInput } from "../../../../lib/time";
import { buildSurveyWorkbook, TEACHERS } from "../../../../lib/surveyExport";

type Settings = {
  starts: string; ends: string; duration: string; classes: string[]; all: boolean; teachers: boolean;
  n: Record<Level, string>; pts: Record<Level, string>;
};
const EMPTY: Settings = { starts: "", ends: "", duration: "40", classes: [], all: false, teachers: false,
  n: { B: "", Q: "", M: "" }, pts: { B: "", Q: "", M: "" } };
const num = (s: string) => { const v = Number(String(s).replace(",", ".")); return Number.isFinite(v) && v > 0 ? v : 0; };
const round2 = (x: number) => Math.round(x * 100) / 100;
const classSort = (a: string, b: string) => { const f = (c: string) => c.match(/^(\d+)-?(.*)$/); const x = f(a), y = f(b);
  return x && y ? Number(x[1]) - Number(y[1]) || x[2].localeCompare(y[2]) : a.localeCompare(b); };

const SAMPLE = `1. O‘zbekiston Respublikasining davlat tili qaysi? [B]
A) Rus tili
*B) O‘zbek tili
C) Ingliz tili
D) Fransuz tili

2. x = 5, y = 3 bo'lganda x * 2 + y ifoda nimaga teng? [Q]
A) 10
*B) 13
C) 16
D) 8

3. O‘zbekiston Mustaqillik kuni qachon nishonlanadi? [B]
Qabul: 1-sentabr; 1 sentabr; 1-sentyabr; 1 sentyabr

4. Nega Yer Quyosh atrofida aylanadi? Asoslab bering. [M]
Qabul: tortishish kuchi; gravitatsiya

5. Qaysi sayyora Quyosh tizimida eng katta? [Q]
A) Mars
B) Yupiter
C) Saturn
Qabul: B

— So‘rovnomada daraja belgisi ([B], [Q], [M]) va to‘g‘ri javob (*) kerak emas:
1. Dars o‘tish uslubi sizga qanchalik ma'qul keldi?
A) Juda ma'qul keldi
B) Yaxshi
C) O‘zgartirish kerak
2. Qanday taklifingiz bor?`;

export default function Editor() {
  const id = String(useParams().id), isNew = id === "new";
  const router = useRouter();
  const [title, setTitle] = useState("");
  const [type, setType] = useState("nazorat");
  const [qs, setQs] = useState<Question[]>([]);
  const [text, setText] = useState("");
  const [test, setTest] = useState<any>();
  const [rows, setRows] = useState<any[]>([]);
  const [survey, setSurvey] = useState<any[]>([]);
  const [msg, setMsg] = useState("");
  const [modal, setModal] = useState(false);
  const [st, setSt] = useState<Settings>(EMPTY);
  const [allClasses, setAllClasses] = useState<string[]>([]);
  const [busy, setBusy] = useState(false);

  const isSurvey = type === "sorov";
  const locked = rows.length > 0; // urinishlar boshlangan: savollar va ball sozlamalari qulflanadi
  const setS = (p: Partial<Settings>) => setSt((s) => ({ ...s, ...p }));

  async function reload() {
    const { data: t } = await supabase.from("tests").select("*").eq("id", id).single();
    if (!t) return setMsg("Test topilmadi.");
    setTest(t); setTitle(t.title); setType(t.type);
    setSt({
      starts: toInput(t.starts_at), ends: toInput(t.ends_at), duration: String(t.duration_min ?? 40),
      classes: t.classes ?? [], all: t.all_classes, teachers: t.allow_teachers,
      n: { B: t.n_b ? String(t.n_b) : "", Q: t.n_q ? String(t.n_q) : "", M: t.n_m ? String(t.n_m) : "" },
      pts: { B: t.pts_b ? String(t.pts_b) : "", Q: t.pts_q ? String(t.pts_q) : "", M: t.pts_m ? String(t.pts_m) : "" },
    });
    const { data } = await supabase.from("questions").select("*, options(*)").eq("test_id", id).order("ord").order("ord", { referencedTable: "options" });
    let converted = 0;
    setQs((data ?? []).map((q: any): Question => {
      const options = (q.options ?? []).map((o: any) => ({ id: o.id, body: o.body, points: Number(o.points) }));
      if (q.kind === "open") return { id: q.id, body: q.body, kind: "open", level: q.level, options };
      // Eski turlar (ko'p javobli, so'rovnoma-savol) bir javobliga o'tkaziladi: eng baland ballli variant to'g'ri deb qoladi
      if (q.kind === "multi") converted++;
      const top = Math.max(0, ...options.map((o: any) => o.points));
      let used = false;
      return { id: q.id, body: q.body, kind: "single", level: q.level,
        options: options.map((o: any) => { const ok = !used && top > 0 && o.points === top; if (ok) used = true; return { ...o, points: ok ? 1 : 0 }; }) };
    }));
    if (converted) setMsg(`${converted} ta eski ko‘p javobli savol bir javobliga o‘tkazildi. Iltimos, to‘g‘ri javobni va darajani tekshiring.`);
    const r = await supabase.rpc("test_results", { p_test: id });
    setRows(r.data ?? []);
    if (t.type === "sorov") setSurvey((await supabase.rpc("survey_data", { p_test: id })).data ?? []);
  }

  useEffect(() => {
    supabase.rpc("available_classes").then(({ data }) => setAllClasses(((data ?? []) as any[]).map((c) => c.class)));
    if (!isNew) reload();
  }, [id]); // eslint-disable-line react-hooks/exhaustive-deps

  const edit = (i: number, p: Partial<Question>) => setQs(qs.map((q, j) => (j === i ? { ...q, ...p } : q)));

  // Sinflar ro'yxati: bazadagi sinflar + testda saqlangan, lekin ro'yxatda yo'q (eski) sinflar
  const classList = useMemo(() => [...new Set([...allClasses, ...st.classes])].sort(classSort), [allClasses, st.classes]);
  const bank = useMemo(() => ({ B: qs.filter((q) => q.level === "B").length, Q: qs.filter((q) => q.level === "Q").length, M: qs.filter((q) => q.level === "M").length }), [qs]);
  const perVariant = LEVELS.reduce((s, l) => s + Math.floor(num(st.n[l])), 0);
  const maxScore = round2(LEVELS.reduce((s, l) => s + Math.floor(num(st.n[l])) * num(st.pts[l]), 0));

  function changeKind(i: number, kind: Question["kind"]) {
    edit(i, { kind, options: kind === "open" ? (isSurvey ? [] : [{ body: "", points: 1 }]) : [{ body: "", points: isSurvey ? 0 : 1 }, { body: "", points: 0 }] });
  }
  const setCorrect = (i: number, k: number) => edit(i, { options: qs[i].options.map((o, j) => ({ ...o, points: j === k ? 1 : 0 })) });

  function checkQuestions(): string {
    for (let i = 0; i < qs.length; i++) {
      const q = qs[i], n = i + 1;
      if (!q.body.trim()) return `${n}-savol matni bo‘sh.`;
      if (!isSurvey && !q.level) return `${n}-savolga daraja (B, Q yoki M) belgilang.`;
      if (q.options.some((o) => !o.body.trim())) return `${n}-savolda bo‘sh variant bor.`;
      if (q.kind === "single") {
        if (q.options.length < 2) return `${n}-savolda kamida 2 ta variant bo‘lsin.`;
        if (!isSurvey && q.options.filter((o) => o.points > 0).length !== 1) return `${n}-savolda aynan bitta to‘g‘ri javob (*) belgilang.`;
      } else if (!isSurvey && !q.options.length) return `${n}-ochiq savolga kamida bitta qabul qilinadigan javob yozing (Qabul: ...).`;
    }
    return "";
  }

  function checkPublish(publishing: boolean): string {
    if (!st.starts || !st.ends) return "Boshlanish va tugash vaqtini kiriting.";
    if (st.ends <= st.starts) return "Tugash vaqti boshlanishdan keyin bo‘lsin.";
    if (publishing && !locked && new Date(fromInput(st.ends)!).getTime() <= Date.now()) return "Tugash vaqti o‘tib ketgan.";
    if (!(num(st.duration) >= 1)) return "Davomiylikni kiriting.";
    if (!st.all && !st.teachers && !st.classes.length) return "Kimlar yechishini tanlang (sinflar yoki o‘qituvchilar).";
    if (!isSurvey && !locked) {
      if (perVariant < 1) return "«Bir variantda» bo‘limida savollar sonini kiriting.";
      for (const l of LEVELS) {
        const n = Math.floor(num(st.n[l]));
        if (n > bank[l]) return `${LEVEL_NAMES[l]}: variantda ${n} ta so‘ralgan, bankda atigi ${bank[l]} ta.`;
        if (n > 0 && num(st.pts[l]) <= 0) return `${LEVEL_NAMES[l]} uchun ball kiriting.`;
      }
    }
    return "";
  }

  async function persist(publish: boolean) {
    if (!title.trim()) return setMsg("Test nomini kiriting.");
    if (!locked) {
      if (!qs.length) return setMsg("Kamida bitta savol kiriting.");
      const e = checkQuestions(); if (e) return setMsg(e);
    }
    if (publish || test?.published) { const e = checkPublish(publish); if (e) return setMsg(e); }
    setBusy(true);
    const settings = {
      starts_at: fromInput(st.starts), ends_at: fromInput(st.ends), duration_min: st.duration ? Math.floor(num(st.duration)) : null,
      classes: st.classes, all_classes: st.all, allow_teachers: st.teachers,
      n_b: Math.floor(num(st.n.B)), n_q: Math.floor(num(st.n.Q)), n_m: Math.floor(num(st.n.M)),
      pts_b: num(st.pts.B), pts_q: num(st.pts.Q), pts_m: num(st.pts.M),
    };
    const { data, error } = await supabase.rpc("save_test_full", {
      p_id: isNew ? null : id, p_title: title, p_type: type, p_questions: locked ? [] : qs, p_settings: settings, p_publish: publish,
    });
    setBusy(false);
    if (error) return setMsg(error.message);
    setMsg(publish ? "Test taqdim etildi." : "Saqlandi.");
    setModal(false);
    if (isNew) router.replace(`/my-tests/${data}`); else reload();
  }

  function addFromText() {
    const p = parseTest(text);
    if (!p.length) return setMsg("Savol “1.” kabi raqam bilan boshlansin.");
    setQs([...qs, ...p]); setText("");
    const noLevel = isSurvey ? 0 : p.filter((q) => !q.level).length;
    setMsg(noLevel ? `${p.length} ta savol qo‘shildi. ${noLevel} tasida daraja belgilanmagan: savol oxiriga [B], [Q] yoki [M] yozing yoki pastda tanlang.` : `${p.length} ta savol qo‘shildi.`);
  }

  async function exportXlsxByClass() {
    const fresh = await supabase.rpc("test_results", { p_test: id });
    const all: any[] = fresh.data ?? rows;
    if (!all.length) return setMsg("Yuklab olish uchun natija yo‘q.");
    setRows(all);
    const wb = XLSX.utils.book_new();
    const toRow = (r: any, idx: number) => ({ "№": idx + 1, "F.I.SH": r.full_name, "Sinf": r.class ?? TEACHERS,
      "Urinish": r.attempt_no, "Ball": r.score ?? "jarayonda", "Maks. ball": r.max_score ?? "", "Foiz": r.percent ?? "" });
    XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(all.map(toRow)), "Barchasi");
    const groups = new Map<string, any[]>();
    for (const r of all) { const k = (r.class || TEACHERS).trim(); groups.set(k, [...(groups.get(k) ?? []), r]); }
    for (const [name, list] of groups) XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(list.map(toRow)), name.replace(/[\\/?*[\]:]/g, "_").slice(0, 31) || "Natijalar");
    XLSX.writeFile(wb, `${(title || "natijalar").replace(/[\\/?*[\]:"]/g, "_")}_sinflar_kesimida.xlsx`);
  }

  async function exportSurvey() {
    const fresh = await supabase.rpc("survey_data", { p_test: id });
    const data: any[] = fresh.data ?? [];
    setSurvey(data);
    if (!data.length) return setMsg("Hozircha tugatgan qatnashchi yo‘q.");
    const wb = buildSurveyWorkbook(qs, data);
    XLSX.writeFile(wb, `${(title || "sorovnoma").replace(/[\\/?*[\]:"]/g, "_")}_sorovnoma.xlsx`);
  }

  const surveyByClass = useMemo(() => {
    const m = new Map<string, number>();
    for (const r of survey) { const k = r.class || TEACHERS; m.set(k, (m.get(k) ?? 0) + 1); }
    return [...m.entries()].sort((a, b) => (a[0] === TEACHERS ? 1 : b[0] === TEACHERS ? -1 : classSort(a[0], b[0])));
  }, [survey]);

  return (<>
    <div className="mb-4 flex items-center justify-between gap-3">
      <h2 className="text-xl">Test muharriri</h2>
      <button type="button" className="btn-ghost" onClick={() => setModal(true)}>⚙ Test sozlamalari</button>
    </div>

    <div className="card mb-3">
      <input className="input" placeholder="Test nomi" value={title} onChange={(e) => setTitle(e.target.value)} />
      <select className="input" value={type} disabled={locked} onChange={(e) => setType(e.target.value)}>
        <option value="nazorat">Nazorat ishi</option><option value="mashq">Mashg‘ulot testi</option><option value="sorov">So‘rovnoma</option>
      </select>
      {isSurvey && <p className="mb-3 rounded-lg border border-amber-200 bg-amber-50 p-3 text-sm text-amber-900">So‘rovnomada ball, baho va daraja yo‘q. Faqat savollar va javob variantlari (yoki yozma javob maydoni) bo‘ladi.</p>}
      {locked && <p className="mb-3 rounded-lg border border-amber-200 bg-amber-50 p-3 text-sm text-amber-900">Bu testni o‘quvchilar boshlagan: savollar va ball sozlamalari qulflangan. Faqat nom, tugash vaqti (kechiktirish), davomiylik va sinflarni o‘zgartirish mumkin.</p>}
      <fieldset disabled={locked}>
        <textarea className="input" rows={30} value={text} onChange={(e) => setText(e.target.value)} placeholder={SAMPLE} />
        <div className="flex flex-wrap gap-2">
          <button type="button" className="btn" onClick={addFromText}>Matndan qo‘shish</button>
          <button type="button" className="btn" onClick={() => { if (!qs.length) return setMsg("Matnga o‘tkazish uchun savol yo‘q."); setText(serializeTest(qs)); setMsg("Savollar matn maydoniga chiqarildi."); }}>Savollarni matnga chiqarish</button>
        </div>
      </fieldset>
    </div>

    <fieldset disabled={locked}>
      {qs.map((q, i) => <div key={i} className="card mb-3">
        <textarea className="input" aria-label="Savol" value={q.body} onChange={(e) => edit(i, { body: e.target.value })} />
        <div className="flex flex-wrap gap-2">
          <select className="input !w-auto" aria-label="Savol turi" value={q.kind} onChange={(e) => changeKind(i, e.target.value as Question["kind"])}>
            <option value="single">Bitta to‘g‘ri javobli</option><option value="open">Ochiq (yozma javobli)</option>
          </select>
          {!isSurvey && <select className="input !w-auto" aria-label="Daraja" value={q.level ?? ""} onChange={(e) => edit(i, { level: (e.target.value || null) as Level | null })}>
            <option value="">Daraja tanlang</option>
            {LEVELS.map((l) => <option key={l} value={l}>{l} — {LEVEL_NAMES[l]}</option>)}
          </select>}
        </div>
        {q.kind === "open" && !isSurvey && <p className="mb-1 text-sm text-slate-600">Qabul qilinadigan javoblar (o‘quvchi shulardan biriga mos yozsa, to‘g‘ri hisoblanadi):</p>}
        {q.kind === "open" && isSurvey && <p className="mb-1 text-sm text-slate-600">O‘quvchi yozma javob yozadi.</p>}
        {q.options.map((o, k) => {
          const set = (p: object) => edit(i, { options: q.options.map((x, j) => (j === k ? { ...x, ...p } : x)) });
          return <div key={k} className="flex items-center gap-2">
            {q.kind === "single" && !isSurvey && <input type="radio" aria-label="To‘g‘ri javob" name={`c${i}`} checked={o.points > 0} onChange={() => setCorrect(i, k)} />}
            <input className="input" aria-label={q.kind === "open" ? "Qabul qilinadigan javob" : "Variant"} value={o.body} onChange={(e) => set({ body: e.target.value })} />
            <button type="button" aria-label="O‘chirish" onClick={() => edit(i, { options: q.options.filter((_, j) => j !== k) })}>✕</button>
          </div>;
        })}
        {(q.kind === "single" || !isSurvey) && <button type="button" className="btn-ghost mr-2" onClick={() => edit(i, { options: [...q.options, { body: "", points: q.kind === "open" ? 1 : 0 }] })}>{q.kind === "open" ? "Javob qo‘shish" : "Variant qo‘shish"}</button>}
        <button type="button" className="text-sm font-medium text-red-600 hover:underline" onClick={() => setQs(qs.filter((_, j) => j !== i))}>Savolni o‘chirish</button>
      </div>)}
      <button type="button" className="btn-ghost mr-2" onClick={() => setQs([...qs, { body: "", kind: "single", level: null, options: [{ body: "", points: isSurvey ? 0 : 1 }, { body: "", points: 0 }] }])}>Qo‘lda savol qo‘shish</button>
    </fieldset>
    <button className="btn" disabled={busy} onClick={() => persist(false)}>Saqlash</button>
    {msg && <p role="status" className="card my-3">{msg}</p>}

    {test && <div className="card my-4 overflow-x-auto">
      <div className="mb-2 flex items-center justify-between gap-2">
        <h2 className="font-bold">Natijalar</h2>
        {isSurvey
          ? !!survey.length && <button type="button" className="btn" onClick={exportSurvey}>Excel (.xlsx) yuklash</button>
          : !!rows.length && <button type="button" className="btn" onClick={exportXlsxByClass}>Excel (.xlsx) yuklash</button>}
      </div>
      {isSurvey ? (!survey.length ? <p>Hozircha tugatgan qatnashchi yo‘q.</p> : <table className="w-full text-left"><tbody>
        <tr className="border-b font-bold"><td className="p-2">Sinf</td><td>Qatnashgan</td></tr>
        {surveyByClass.map(([c, n]) => <tr key={c} className="border-b"><td className="p-2">{c}</td><td>{n}</td></tr>)}
        <tr className="font-bold"><td className="p-2">Jami</td><td>{survey.length}</td></tr>
      </tbody></table>)
        : !rows.length ? <p>Hozircha natija yo‘q.</p> : <table className="w-full text-left"><tbody>
          {rows.map((r, i) => <Fragment key={i}>
            {r.class !== rows[i - 1]?.class && <tr><th colSpan={3} className="bg-slate-100 p-2">{r.class ?? TEACHERS}</th></tr>}
            <tr className="border-b"><td className="p-2">{r.full_name}</td><td>{r.attempt_no}-urinish</td><td>{r.score ?? "jarayonda"}{r.max_score != null && r.score != null && ` / ${r.max_score}`}{r.percent != null && ` (${r.percent}%)`}</td></tr>
          </Fragment>)}
        </tbody></table>}
    </div>}

    {modal && <div className="fixed inset-0 z-50 grid place-items-start overflow-y-auto bg-slate-900/50 p-4 backdrop-blur-sm" role="dialog" aria-modal="true" aria-label="Test sozlamalari">
      <div className="card mx-auto my-4 w-full max-w-xl !rounded-2xl shadow-xl">
        <div className="mb-3 flex items-center justify-between"><h2 className="text-xl">Test sozlamalari</h2>
          <button type="button" aria-label="Yopish" onClick={() => setModal(false)}>✕</button></div>

        <p className="mb-2 text-sm text-slate-600">Vaqt Toshkent vaqti (UTC+5) bo‘yicha kiritiladi.</p>
        <div className="grid gap-x-3 sm:grid-cols-2">
          <label>Boshlanish vaqti<input type="datetime-local" className="input" value={st.starts} disabled={locked} onChange={(e) => setS({ starts: e.target.value })} /></label>
          <label>Tugash vaqti<input type="datetime-local" className="input" value={st.ends} onChange={(e) => setS({ ends: e.target.value })} /></label>
        </div>
        <label>Davomiyligi (daqiqa)<input type="number" min="1" className="input" value={st.duration} onChange={(e) => setS({ duration: e.target.value })} /></label>

        {!isSurvey && <>
          <h3 className="mb-1 font-bold">Bir variantda:</h3>
          <div className="grid gap-x-3 sm:grid-cols-3">
            {LEVELS.map((l) => <label key={l}>{LEVEL_NAMES[l]}
              <input type="number" min="0" step="1" className="input" disabled={locked} value={st.n[l]} placeholder="0" onChange={(e) => setS({ n: { ...st.n, [l]: e.target.value } })} />
              <span className={`-mt-2 mb-2 block text-xs ${Math.floor(num(st.n[l])) > bank[l] ? "text-red-700" : "text-slate-500"}`}>bankda {bank[l]} ta</span></label>)}
          </div>
          <h3 className="mb-1 font-bold">Bitta savol balli:</h3>
          <div className="grid gap-x-3 sm:grid-cols-3">
            {LEVELS.map((l) => <label key={l}>{LEVEL_NAMES[l]}
              <input type="number" min="0" step="0.01" className="input" disabled={locked} value={st.pts[l]} placeholder="0" onChange={(e) => setS({ pts: { ...st.pts, [l]: e.target.value } })} /></label>)}
          </div>
          <p className="mb-4 rounded-lg border border-indigo-100 bg-indigo-50 p-3 font-semibold text-indigo-900">Maksimal ball: {maxScore} <span className="font-normal text-slate-600">(bir variantda {perVariant} ta savol)</span></p>
        </>}
        {isSurvey && <p className="mb-4 rounded bg-blue-50 p-3 text-sm">So‘rovnomada hamma o‘quvchiga barcha savollar beriladi; ball va daraja ishlatilmaydi.</p>}

        <h3 className="mb-1 font-bold">Kimlar yechadi</h3>
        <label className="mr-4"><input type="checkbox" checked={st.all} onChange={(e) => setS({ all: e.target.checked })} /> Barcha sinflar</label>
        <label><input type="checkbox" checked={st.teachers} onChange={(e) => setS({ teachers: e.target.checked })} /> O‘qituvchilar ham</label>
        {!st.all && <div className="my-2 flex flex-wrap gap-2">
          {!classList.length && <span className="text-sm text-slate-500">Bazada hali o‘quvchi sinflari yo‘q.</span>}
          {classList.map((c) => <label key={c} className="rounded border border-slate-300 px-2 py-1">
            <input type="checkbox" checked={st.classes.includes(c)} onChange={(e) => setS({ classes: e.target.checked ? [...st.classes, c] : st.classes.filter((x) => x !== c) })} /> {c}</label>)}
        </div>}

        <div className="mt-4 flex flex-wrap gap-2">
          <button type="button" className="btn" disabled={busy} onClick={() => persist(false)}>Saqlash</button>
          <button type="button" className="btn !bg-emerald-600 hover:!bg-emerald-700" disabled={busy} onClick={() => persist(true)}>{test?.published ? "Saqlash va qayta taqdim etish" : "Taqdim etish"}</button>
          <button type="button" className="btn-ghost !px-4 !py-2" onClick={() => setModal(false)}>Yopish</button>
        </div>
        {msg && <p role="status" className="mt-3 rounded bg-slate-100 p-2 text-sm">{msg}</p>}
      </div>
    </div>}
  </>);
}
