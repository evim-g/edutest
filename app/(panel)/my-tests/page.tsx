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
  if (!d) return <p>Yuklanmoqda…</p>;
  if (!d.ok) return <p className="card">Admin tasdiqlashi kutilmoqda.</p>;
  return (<>
    <h1 className="mb-4 text-2xl font-bold">Mening testlarim</h1>
    {error && <p className="text-red-700">{error}</p>}
    {d.notes.map((n) => <div key={n.id} className="card mb-2 border-amber-500">Bloklandi: {n.message}
      <button className="btn mx-3" onClick={() => resolve(n.attempt_id, true)}>Ruxsat berish</button>
      <button onClick={() => resolve(n.attempt_id, false)}>Rad etish</button></div>)}
    <Link href="/my-tests/new" className="btn my-3 inline-block">Yangi test</Link>
    {d.tests.map((t) => <Link key={t.id} href={`/my-tests/${t.id}`} className="card mb-2 block">{t.title} ({t.published ? "taqdim etilgan" : "qoralama"})</Link>)}
  </>);
}
