"use client";
import { useEffect, useState } from "react";
import { supabase } from "../../../lib/auth";

export default function Profile() {
  const [d, setD] = useState<any>();
  useEffect(() => {
    (async () => {
      const { data: { user } } = await supabase.auth.getUser();
      const [p, m, s] = await Promise.all([
        supabase.from("profiles").select("*").eq("id", user!.id).single(),
        supabase.from("medals").select("place, season_id, seasons(ended_at)").eq("user_id", user!.id).order("season_id", { ascending: false }),
        supabase.rpc("my_stats"),
      ]);
      setD({ me: p.data, medals: m.data ?? [], stats: s.data });
    })();
  }, []);
  if (!d) return <p className="muted">Yuklanmoqda…</p>;
  const { me, medals, stats } = d;
  const info = [["Ism", me.first_name], ["Familiya", me.last_name], ["Login", me.login], ["Maktab", me.school], ["Fan", me.subject], ["Sinf", me.grade && `${me.grade}-${me.letter}`]];
  const ini = `${me.first_name?.[0] ?? ""}${me.last_name?.[0] ?? ""}`.toUpperCase();
  const stat = [["Yechilgan testlar", stats?.tests ?? 0], ["Urinishlar", stats?.attempts ?? 0], ["Umumiy ball", stats?.points ?? 0]];
  return (<>
    <section className="card mb-4 flex flex-wrap items-center gap-5">
      <span className="grid h-16 w-16 place-items-center rounded-full bg-indigo-600 text-xl font-semibold text-white">{ini}</span>
      <div className="min-w-0 flex-1"><h2 className="text-xl">{me.first_name} {me.last_name}</h2><p className="muted">{me.login}</p></div>
      <dl className="grid w-full gap-x-6 gap-y-3 sm:grid-cols-2 lg:grid-cols-3">
        {info.filter((x) => x[1]).map(([k, v]) => <div key={k}><dt className="muted">{k}</dt><dd className="font-medium text-slate-900">{v}</dd></div>)}
      </dl>
    </section>
    <div className="mb-4 grid gap-4 sm:grid-cols-3">
      {stat.map(([l, v]) => <div key={l} className="card"><p className="muted">{l}</p><b className="text-2xl text-slate-900">{v}</b></div>)}
    </div>
    {me.role === "student" && <section className="card"><h2 className="mb-2">Medallar</h2>
      {!medals.length && <p className="muted">Hozircha medal yo‘q.</p>}
      {medals.map((m: any) => <p key={m.season_id} className="py-1">{["🥇", "🥈", "🥉"][m.place - 1]} {m.place}-o‘rin, {new Date(m.seasons.ended_at).toLocaleDateString("ru-RU", { month: "2-digit", year: "numeric" })}</p>)}
    </section>}
  </>);
}
