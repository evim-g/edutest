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
  if (!d) return <p>Yuklanmoqda…</p>;
  const { me, medals, stats } = d;
  const info = [["Ism", me.first_name], ["Familiya", me.last_name], ["Login", me.login], ["Maktab", me.school], ["Fan", me.subject], ["Sinf", me.grade && `${me.grade}-${me.letter}`]];
  return (<>
    <h1 className="mb-4 text-2xl font-bold">Profil</h1>
    <div className="card mb-3">{info.filter((x) => x[1]).map(([k, v]) => <p key={k}><b>{k}:</b> {v}</p>)}</div>
    <div className="card mb-3"><h2 className="font-bold">Test statistikasi</h2>
      <p>Yechilgan testlar: {stats?.tests ?? 0}. Urinishlar: {stats?.attempts ?? 0}. Umumiy ball: {stats?.points ?? 0}.</p></div>
    {me.role === "student" && <div className="card"><h2 className="font-bold">Medallar</h2>
      {!medals.length && <p>Hozircha medal yo‘q.</p>}
      {medals.map((m: any) => <p key={m.season_id}>{["🥇", "🥈", "🥉"][m.place - 1]} {m.place}-o‘rin, {new Date(m.seasons.ended_at).toLocaleDateString("ru-RU", { month: "2-digit", year: "numeric" })}</p>)}
    </div>}
  </>);
}
