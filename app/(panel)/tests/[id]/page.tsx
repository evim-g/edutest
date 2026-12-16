"use client";
import Link from "next/link";
import { useParams } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { supabase } from "../../../../lib/auth";

const doc = () => document as any;
const goFull = () => {
  const el = document.documentElement as any;
  try { (el.requestFullscreen || el.webkitRequestFullscreen)?.call(el)?.catch(() => {}); } catch {}
};
const exitFull = () => {
  if (doc().fullscreenElement || doc().webkitFullscreenElement) (doc().exitFullscreen || doc().webkitExitFullscreen).call(document);
};

export default function Exam() {
  const testId = String(useParams().id);
  const [test, setTest] = useState<any>();
  const [attempt, setAttempt] = useState("");
  const [state, setState] = useState<any>();
  const [qs, setQs] = useState<any[]>([]);
  const [answers, setAnswers] = useState<Record<string, string[]>>({});
  const [left, setLeft] = useState(0);
  const [warn, setWarn] = useState(false);
  const [msg, setMsg] = useState("");
  const paused = useRef(false);
  const saver = useRef<ReturnType<typeof setTimeout>>(undefined);
  const strict = test?.type === "nazorat"; // to'liq ekran va bloklash faqat nazorat ishida
  const active = state?.status === "active";

  useEffect(() => { supabase.from("tests").select("title,type").eq("id", testId).single().then(({ data }) => setTest(data)); }, [testId]);

  async function load(id: string) {
    const { data: s } = await supabase.rpc("attempt_state", { p_attempt: id });
    if (!s) return;
    if (s.status === "active") {
      const { data } = await supabase.rpc("get_questions", { p_attempt: id });
      setQs(data ?? []); setAnswers(s.answers); setLeft(s.left); paused.current = false; setWarn(false);
    } else exitFull();
    setState(s);
  }

  async function start() {
    if (strict) goFull(); // faqat tugma bosilganda ishlaydi
    const { data, error } = await supabase.rpc("start_attempt", { p_test: testId });
    if (error) { exitFull(); return setMsg(error.message); }
    await supabase.rpc("open_attempt", { p_attempt: data });
    setAttempt(data); load(data);
  }

  async function submit() {
    clearTimeout(saver.current);
    paused.current = true;
    const { error } = await supabase.rpc("save_answers", { p_attempt: attempt, p_answers: answers, p_finish: true });
    if (error) { paused.current = false; return setMsg("Yuborilmadi, qayta urinib ko‘ring."); }
    load(attempt);
  }

  // Taymer
  useEffect(() => {
    if (!active) return;
    const end = Date.now() + left * 1000;
    const i = setInterval(() => setLeft(Math.max(0, Math.round((end - Date.now()) / 1000))), 1000);
    return () => clearInterval(i);
  }, [active, qs]); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => { if (active && left === 0) submit(); }, [left]); // eslint-disable-line react-hooks/exhaustive-deps

  // Anti-cheat: bitta chiqishdagi bir nechta hodisa bir marta sanaladi
  useEffect(() => {
    if (!active || !strict) return;
    const leave = async () => {
      if (paused.current) return;
      paused.current = true; setWarn(true);
      await supabase.rpc("report_violation", { p_attempt: attempt });
      const { data } = await supabase.rpc("attempt_state", { p_attempt: attempt });
      if (data) { setState(data); if (data.status !== "active") exitFull(); }
    };
    const full = () => { if (!doc().fullscreenElement && !doc().webkitFullscreenElement) leave(); };
    const hidden = () => { if (document.hidden) leave(); };
    const events: [EventTarget, string, () => void][] = [[document, "fullscreenchange", full], [document, "webkitfullscreenchange", full],
      [document, "visibilitychange", hidden], [window, "blur", leave]];
    events.forEach(([t, e, f]) => t.addEventListener(e, f));
    return () => events.forEach(([t, e, f]) => t.removeEventListener(e, f));
  }, [active, strict, attempt]);

  // Bloklanganda o'qituvchi qarori kutiladi
  useEffect(() => {
    if (state?.status !== "blocked") return;
    const i = setInterval(() => load(attempt), 5000);
    return () => clearInterval(i);
  }, [state?.status, attempt]); // eslint-disable-line react-hooks/exhaustive-deps

  function choose(id: string, value: string[]) {
    const next = { ...answers, [id]: value };
    setAnswers(next);
    clearTimeout(saver.current);
    saver.current = setTimeout(() => { supabase.rpc("save_answers", { p_attempt: attempt, p_answers: next }).then(); }, 400);
  }

  if (!test) return <p className="muted">Yuklanmoqda…</p>;
  if (!state) return <div className="card"><h1 className="mb-3 text-xl font-bold">{test.title}</h1>
    {strict && <p className="mb-3">Test to‘liq ekranda o‘tadi. 3 martadan ko‘p chiqilsa, urinish bloklanadi.</p>}
    <button className="btn" onClick={start}>Boshlash</button>{msg && <p className="text-red-700">{msg}</p>}</div>;
  if (state.status === "blocked") return <p className="card">Urinishingiz bloklandi. O‘qituvchi qarorini kuting, sahifa o‘zi yangilanadi.</p>;
  if (state.status === "finished") return test.type === "mashq"
    ? <div className="card">Urinish yakunlandi. <Link href="/my-results" className="underline">Natijani ko‘rish</Link> · <Link href="/tests" className="underline">Testlarga qaytish</Link></div>
    : <div className="card">Test yakunlandi. Natija tugash vaqtidan keyin ochiladi. <Link href="/tests" className="underline">Testlarga qaytish</Link></div>;

  return (
    <div className={strict ? "fixed inset-0 z-50 h-dvh overflow-y-auto bg-slate-50 p-4" : ""}>
      <div className="mx-auto max-w-2xl">
        <header className="sticky top-0 z-10 mb-4 flex items-center justify-between rounded-xl border border-slate-200 bg-white px-4 py-3 font-semibold shadow-sm">
          <span>{test.title}{test.type === "mashq" && state.attempt_no ? ` · ${state.attempt_no}-urinish` : ""}</span><span className="badge badge-indigo text-base tabular-nums">{Math.floor(left / 60)}:{String(left % 60).padStart(2, "0")}</span>
        </header>
        {qs.map((q, i) => <fieldset key={q.id} className="card mb-3">
          <p className="mb-2 whitespace-pre-line">{i + 1}. {q.body}</p>
          {q.kind === "open" ? <input className="input" aria-label="Javob" value={answers[q.id]?.[0] ?? ""} onChange={(e) => choose(q.id, [e.target.value])} />
            : q.options?.map((o: any) => {
              const sel = answers[q.id] ?? [], many = q.kind === "multi";
              return <label key={o.id} className="flex cursor-pointer items-center rounded-lg px-2 py-2 hover:bg-slate-50">
                <input className="mr-2" type={many ? "checkbox" : "radio"} name={q.id} checked={sel.includes(o.id)}
                  onChange={() => choose(q.id, !many ? [o.id] : sel.includes(o.id) ? sel.filter((x) => x !== o.id) : [...sel, o.id])} />
                {o.body}</label>;
            })}
        </fieldset>)}
        {msg && <p className="text-red-700">{msg}</p>}
        <button className="btn" onClick={submit}>Yakunlash</button>
      </div>
      {warn && <div className="fixed inset-0 z-50 grid place-content-center gap-3 bg-white p-6 text-center">
        <p className="text-xl font-bold">Ogohlantirish {Math.min(state.violations, 3)} / 3</p>
        <p>Siz test oynasidan chiqdingiz.</p>
        <button className="btn" onClick={() => { goFull(); setWarn(false); setTimeout(() => (paused.current = false), 800); }}>Testga qaytish</button>
      </div>}
    </div>
  );
}
