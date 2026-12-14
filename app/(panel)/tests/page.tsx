"use client";
import Link from "next/link";
import { useEffect, useState } from "react";
import { supabase } from "../../../lib/auth";

export default function Tests() {
  const [list, setList] = useState<any[]>();
  const [view, setView] = useState<{ id: string; key: any[]; rows: any[] }>();
  useEffect(() => { supabase.rpc("available_tests").then(({ data }) => setList(data ?? [])); }, []);
  async function show(id: string) {
    const [k, r] = await Promise.all([supabase.rpc("test_key", { p_test: id }), supabase.rpc("test_results", { p_test: id })]);
    setView({ id, key: k.data ?? [], rows: r.data ?? [] });
  }
  if (!list) return <p>Yuklanmoqda…</p>;
  return (<>
    <h1 className="mb-4 text-2xl font-bold">Testlar</h1>
    {!list.length && <p className="card">Siz uchun hozircha test yo‘q.</p>}
    {list.map((t) => <div key={t.id} className="card mb-3">
      <b>{t.title}</b>
      <p>Tugash: {new Date(t.ends_at).toLocaleString("ru-RU")}. Urinishlar: {t.used} / {t.max_used}, qoldi: {t.max_used - t.used}</p>
      {!t.is_open ? <button className="btn" onClick={() => show(t.id)}>Natija va to‘g‘ri javoblarni ko‘rish</button>
        : t.pending || t.used < t.max_used ? <Link className="btn inline-block" href={`/tests/${t.id}`}>{t.pending ? "Davom etish" : "Boshlash"}</Link>
        : <p>Topshirilgan. Natija tugash vaqtidan keyin ochiladi.</p>}
      {view?.id === t.id && <div className="mt-3">
        {view!.rows.map((r, i) => <p key={i}>{r.class ?? ""} {r.full_name}: {r.score} ball{r.percent != null && ` (${r.percent}%)`} ({r.attempt_no}-urinish)</p>)}
        {view!.key.map((q, i) => <div key={q.id} className="mt-2"><p>{i + 1}. {q.body}</p>
          {q.options?.filter((o: any) => o.points > 0).map((o: any, k: number) => <p key={k} className="text-green-700">✓ {o.body} ({o.points})</p>)}</div>)}
      </div>}
    </div>)}
  </>);
}
