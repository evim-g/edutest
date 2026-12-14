"use client";
import Link from "next/link";
import { useEffect, useState } from "react";
import { supabase } from "../../../lib/auth";

export default function MyTests() {
  const [d, setD] = useState<{ ok: boolean; tests: any[]; notes: any[] }>();
  const [error, setError] = useState("");
  const load = async () => {
    const { data: { user } } = await supabase.auth.getUser();
    const [p, t, n] = await Promise.all([
      supabase.from("profiles").select("is_approved").eq("id", user!.id).single(),
      supabase.from("tests").select("id,title,published").eq("owner", user!.id),
      supabase.from("notifications").select("*").eq("resolved", false),
    ]);
    setD({ ok: !!p.data?.is_approved, tests: t.data ?? [], notes: n.data ?? [] });
  };
  useEffect(() => { load(); const i = setInterval(load, 15000); return () => clearInterval(i); }, []);
  const resolve = async (id: string, allow: boolean) => {
    const { error } = await supabase.rpc("resolve_block", { p_attempt: id, p_allow: allow });
    setError(error?.message ?? ""); load();
  };
  if (!d) return <p className="muted">Yuklanmoqda…</p>;
  if (!d.ok) return <p className="card text-amber-800">Admin tasdiqlashi kutilmoqda.</p>;
  return (<>
    {error && <p className="mb-3 rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">{error}</p>}
    {d.notes.map((n) => <div key={n.id} className="mb-3 flex flex-wrap items-center gap-3 rounded-xl border border-amber-200 bg-amber-50 p-4 text-amber-900">
      <span className="mr-auto">Bloklandi: {n.message}</span>
      <button className="btn" onClick={() => resolve(n.attempt_id, true)}>Ruxsat berish</button>
      <button className="btn-ghost" onClick={() => resolve(n.attempt_id, false)}>Rad etish</button></div>)}
    <div className="mb-4 flex items-center justify-between"><p className="muted">Testlaringiz: {d.tests.length} ta</p><Link href="/my-tests/new" className="btn">+ Yangi test</Link></div>
    <div className="grid gap-3 md:grid-cols-2 xl:grid-cols-3">
      {d.tests.map((t) => <Link key={t.id} href={`/my-tests/${t.id}`} className="card transition hover:border-indigo-300 hover:shadow">
        <b className="block text-slate-900">{t.title}</b>
        <span className={`badge mt-2 ${t.published ? "badge-green" : ""}`}>{t.published ? "Taqdim etilgan" : "Qoralama"}</span></Link>)}
    </div>
    {!d.tests.length && <p className="card muted">Hali test yaratilmagan.</p>}
  </>);
}
