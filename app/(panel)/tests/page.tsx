"use client";
import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { supabase } from "../../../lib/auth";
import { countdown, fmt } from "../../../lib/time";

export default function Tests() {
  const [list, setList] = useState<any[]>();
  const [off, setOff] = useState(0); // server vaqti - qurilma vaqti (ms): qurilma soati noto'g'ri bo'lsa ham to'g'ri ishlaydi
  const [now, setNow] = useState(Date.now());
  const [view, setView] = useState<{ id: string; key: any[]; rows: any[] }>();
  const synced = useRef(0);

  const load = async () => {
    const { data } = await supabase.rpc("available_tests");
    const rows: any[] = data ?? [];
    if (rows[0]) setOff(new Date(rows[0].server_now).getTime() - Date.now());
    synced.current = Date.now();
    setList(rows);
  };
  useEffect(() => {
    load();
    const tick = setInterval(() => setNow(Date.now()), 1000);
    const poll = setInterval(load, 30000);
    return () => { clearInterval(tick); clearInterval(poll); };
  }, []);

  const srv = now + off;
  const upcoming = (t: any) => srv < new Date(t.starts_at).getTime();
  const open = (t: any) => !upcoming(t) && srv <= new Date(t.ends_at).getTime();

  // Boshlanish/tugash vaqti kelganda ro'yxat avtomatik yangilanadi (sahifani qayta yuklash shart emas)
  useEffect(() => {
    if (!list || Date.now() - synced.current < 3000) return;
    if (list.some((t) => upcoming(t) !== t.upcoming || open(t) !== t.is_open)) load();
  }, [now]); // eslint-disable-line react-hooks/exhaustive-deps

  async function show(id: string) {
    const [k, r] = await Promise.all([supabase.rpc("test_key", { p_test: id }), supabase.rpc("test_results", { p_test: id })]);
    setView({ id, key: k.data ?? [], rows: r.data ?? [] });
  }

  if (!list) return <p className="muted">Yuklanmoqda…</p>;
  return (<>
    {!list.length && <p className="card">Siz uchun hozircha test yo‘q.</p>}
    {list.map((t) => <div key={t.id} className="card mb-3">
      <b className="text-slate-900">{t.title}</b><span className="badge ml-2">{t.type === "sorov" ? "So‘rovnoma" : t.type === "mashq" ? "Mashq" : "Nazorat"}</span>
      {upcoming(t) ? <>
        <p>Boshlanadi: {fmt(t.starts_at)} (Toshkent vaqti). Tugaydi: {fmt(t.ends_at)}</p>
        <p className="my-2 rounded-lg bg-amber-50 px-3 py-2 text-sm text-amber-800">Boshlanishiga {countdown(new Date(t.starts_at).getTime() - srv)} qoldi. Vaqti kelganda tugma o‘zi yoqiladi.</p>
        <button className="btn" disabled>Boshlash</button>
      </> : <>
        <p>Tugash: {fmt(t.ends_at)}.{t.type === "mashq" ? ` Urinishlar: ${t.used} ta` : t.type !== "sorov" && ` Urinishlar: ${t.used} / ${t.max_used}, qoldi: ${t.max_used - t.used}`}</p>
        {!open(t) ? (t.type === "sorov" ? <p>So‘rovnoma yakunlandi.</p> : <button className="btn" onClick={() => show(t.id)}>Natija va to‘g‘ri javoblarni ko‘rish</button>)
          : t.pending || t.max_used == null || t.used < t.max_used ? <>
            <Link className="btn inline-block" href={`/tests/${t.id}`}>{t.pending ? "Davom etish" : t.type === "mashq" && t.used > 0 ? `${t.used + 1}-urinishni boshlash` : "Boshlash"}</Link>
            {t.type === "mashq" && t.used > 0 && <Link className="btn-ghost ml-2" href="/my-results">Natijalarim</Link>}
          </>
          : <p>Topshirilgan.{t.type !== "sorov" && " Natija tugash vaqtidan keyin ochiladi."}</p>}
      </>}
      {view?.id === t.id && <div className="mt-4 border-t border-slate-200 pt-3 text-sm">
        {view!.rows.map((r, i) => <p key={i}>{r.class ?? ""} {r.full_name}: {r.score} ball{r.percent != null && ` (${r.percent}%)`} ({r.attempt_no}-urinish)</p>)}
        {view!.key.map((q, i) => <div key={q.id} className="mt-2"><p>{i + 1}. {q.body}{q.pts != null && <span className="text-slate-500"> — {q.pts} ball</span>}</p>
          {q.options?.filter((o: any) => o.points > 0).map((o: any, k: number) => <p key={k} className="text-green-700">✓ {o.body}{q.pts == null && ` (${o.points})`}</p>)}</div>)}
      </div>}
    </div>)}
  </>);
}
